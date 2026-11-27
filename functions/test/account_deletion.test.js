// Testa a exclusão de conta sem Firebase real: Firestore, Storage e Auth simulados na memória.

jest.mock("firebase-functions/v2/https", () => {
  class HttpsError extends Error {
    constructor(code, message, details) {
      super(message);
      this.code = code;
      this.details = details;
    }
  }
  return {onCall: (opts, fn) => fn, HttpsError};
}, {virtual: true});

const {createAccountDeletionHandlers, STORAGE_PREFIXES} = require("../account_deletion");

const DEL = {__del: true};
const FieldValue = {delete: () => DEL};

function makeDb() {
  const store = new Map();
  let autoId = 0;
  const clone = (v) => JSON.parse(JSON.stringify(v));
  const dref = (path) => ({
    path,
    id: path.split("/").pop(),
    collection: (name) => cref(`${path}/${name}`),
    get: async () => snapOf(path),
    set: async (data, opts) => setDoc(path, data, opts),
    delete: async () => { store.delete(path); },
  });
  const snapOf = (path) => ({
    exists: store.has(path),
    id: path.split("/").pop(),
    ref: dref(path),
    data: () => (store.has(path) ? clone(store.get(path)) : undefined),
  });
  function setDoc(path, data, opts) {
    const merged = opts && opts.merge && store.has(path) ? {...store.get(path)} : {};
    Object.entries(data).forEach(([k, v]) => {
      if (v && v.__del) delete merged[k];
      else merged[k] = v;
    });
    store.set(path, clone(merged));
  }
  function cref(path, filters = [], lim = null) {
    return {
      path,
      doc: (id) => dref(`${path}/${id || `auto${++autoId}`}`),
      add: async (data) => {
        const ref = dref(`${path}/auto${++autoId}`);
        setDoc(ref.path, data);
        return ref;
      },
      where: (f, op, v) => cref(path, [...filters, [f, op, v]], lim),
      limit: (n) => cref(path, filters, n),
      get: async () => {
        const prefix = path + "/";
        let docs = [...store.keys()]
            .filter((k) => k.startsWith(prefix) && !k.slice(prefix.length).includes("/"))
            .map((k) => snapOf(k))
            .filter((s) => filters.every(([f, , v]) => s.data()[f] === v));
        if (lim) docs = docs.slice(0, lim);
        return {docs, size: docs.length, empty: docs.length === 0};
      },
    };
  }
  const db = {
    collection: (name) => cref(name),
    recursiveDelete: async (ref) => {
      [...store.keys()].filter((k) => k === ref.path || k.startsWith(ref.path + "/")).forEach((k) => store.delete(k));
    },
  };
  return {db, store};
}

const NOW = 1_800_000_000_000;

function setup(extra = {}) {
  const {db, store} = makeDb();
  const deleted = [];
  const prefixes = [];
  const auth = {deleteUser: jest.fn(async (uid) => { deleted.push(uid); })};
  const bucket = {deleteFiles: jest.fn(async ({prefix}) => { prefixes.push(prefix); })};
  const h = createAccountDeletionHandlers({
    db, FieldValue, now: () => NOW, auth: () => auth, bucket: () => bucket,
    logger: {error: () => {}, warn: () => {}}, ...extra,
  });
  const req = (uid, data = {confirm: "EXCLUIR"}, token = {auth_time: NOW / 1000 - 30}) =>
    ({auth: uid ? {uid, token} : null, data});
  return {db, store, h, auth, bucket, deleted, prefixes, req};
}

async function expectCode(promise, code, reason) {
  let err;
  try {
    await promise;
  } catch (e) {
    err = e;
  }
  expect(err).toBeDefined();
  expect(err.code).toBe(code);
  if (reason) expect(err.details && err.details.reason).toBe(reason);
}

describe("deleteMyAccount: pedidos recusados", () => {
  test("sem login", async () => {
    const s = setup();
    await expectCode(s.h.deleteMyAccount(s.req(null)), "unauthenticated");
  });

  test("sem digitar EXCLUIR", async () => {
    const s = setup();
    await expectCode(s.h.deleteMyAccount(s.req("u1", {confirm: "sim"})), "invalid-argument");
  });

  test("login antigo pede senha de novo", async () => {
    const s = setup();
    const old = {auth_time: NOW / 1000 - 3600};
    await expectCode(s.h.deleteMyAccount(s.req("u1", {confirm: "EXCLUIR"}, old)), "failed-precondition", "reauth-required");
  });

  test("conta administrativa não é excluída pelo app", async () => {
    const s = setup();
    await expectCode(s.h.deleteMyAccount(s.req("u1", {confirm: "EXCLUIR"}, {auth_time: NOW / 1000, admin: true})), "failed-precondition");
  });

  test("saldo na carteira bloqueia e nada é apagado", async () => {
    const s = setup();
    await s.db.collection("users").doc("u1").set({email: "a@b.com"});
    await s.db.collection("wallets").doc("u1").set({balance: 12, locked_balance: 0});
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "failed-precondition");
    expect(s.store.has("users/u1")).toBe(true);
    expect(s.auth.deleteUser).not.toHaveBeenCalled();
  });

  test("moeda travada em venda também bloqueia", async () => {
    const s = setup();
    await s.db.collection("wallets").doc("u1").set({balance: 0, locked_balance: 3});
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "failed-precondition");
  });

  test("empresa com motorista ativo bloqueia", async () => {
    const s = setup();
    await s.db.collection("users").doc("u1").set({accountType: "PJ"});
    await s.db.collection("users").doc("drv1").set({companyId: "u1", driverActive: true});
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "failed-precondition");
  });

  test("empresa com motorista já desativado pode excluir", async () => {
    const s = setup();
    await s.db.collection("users").doc("u1").set({accountType: "PJ"});
    await s.db.collection("users").doc("drv1").set({companyId: "u1", driverActive: false});
    const r = await s.h.deleteMyAccount(s.req("u1"));
    expect(r.ok).toBe(true);
  });

  test("empresa com equipe ativa bloqueia", async () => {
    const s = setup();
    await s.db.collection("company_members").doc("u1_x").set({companyId: "u1", uid: "x", status: "active"});
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "failed-precondition");
  });

  test("compra entre usuários em andamento bloqueia", async () => {
    const s = setup();
    await s.db.collection("pending_p2p_purchases").doc("p1").set({sellerId: "u1", buyerId: "z", status: "pending"});
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "failed-precondition");
  });
});

describe("deleteMyAccount: exclusão", () => {
  async function seed(s) {
    const d = (c, id, data) => s.db.collection(c).doc(id).set(data);
    await d("users", "u1", {email: "a@b.com", fullName: "Ana"});
    await d("users", "u2", {email: "z@z.com", fullName: "Outra Pessoa"});
    await s.db.collection("users").doc("u1").collection("transactions").doc("t1").set({amount: 1});
    await d("wallets", "u1", {balance: 0, locked_balance: 0});
    await d("wallets", "u2", {balance: 5});
    await d("trips", "trip1", {userId: "u1", distance: 10});
    await d("trips", "trip2", {userId: "u2", distance: 20});
    await d("carbon_projects", "pr1", {ownerId: "u1", name: "Projeto"});
    await s.db.collection("carbon_projects").doc("pr1").collection("documents").doc("dc1").set({name: "licenca.pdf"});
    await s.db.collection("carbon_projects").doc("pr1").collection("activity").doc("ev1").set({type: "x"});
    await d("carbon_projects", "pr2", {ownerId: "u2", name: "De outro"});
    await d("vehicles", "ABC1234", {userId: "u1", plate: "ABC1234"});
    await d("purchases", "pu1", {userId: "u1", email: "a@b.com", fullName: "Ana", amount: 99, createdAtMs: 5});
    await d("pix_purchase_requests", "px1", {userId: "u1", userEmail: "a@b.com", amount: 50});
    await d("carbon_offsets", "co1", {userId: "u1", companyId: "u1", tons: 2, companyName: "Ana Ltda"});
    await d("retirement_certificates", "CERT1", {userId: "u1", serial: "S-1", buyerName: "Ana"});
    await d("purchases", "pu2", {userId: "u2", amount: 10});
  }

  test("apaga o que é da pessoa, guarda o que a lei exige sem identificação e mantém os outros", async () => {
    const s = setup();
    await seed(s);
    const r = await s.h.deleteMyAccount(s.req("u1"));
    expect(r.ok).toBe(true);

    // apagado
    ["users/u1", "users/u1/transactions/t1", "wallets/u1", "trips/trip1", "carbon_projects/pr1",
      "carbon_projects/pr1/documents/dc1", "carbon_projects/pr1/activity/ev1", "vehicles/ABC1234"]
        .forEach((p) => expect([p, s.store.has(p)]).toEqual([p, false]));

    // guardado, sem a pessoa
    const pu = s.store.get("purchases/pu1");
    expect(pu.amount).toBe(99);
    expect(pu.userId).toBe("deleted");
    expect(pu.email).toBeUndefined();
    expect(pu.fullName).toBeUndefined();
    expect(pu.accountDeleted).toBe(true);
    expect(s.store.get("pix_purchase_requests/px1")).toMatchObject({userId: "deleted", amount: 50});
    expect(s.store.get("pix_purchase_requests/px1").userEmail).toBeUndefined();
    const co = s.store.get("carbon_offsets/co1");
    expect(co).toMatchObject({userId: "deleted", companyId: "deleted", tons: 2});
    expect(co.companyName).toBeUndefined();
    const cert = s.store.get("retirement_certificates/CERT1");
    expect(cert).toMatchObject({userId: "deleted", serial: "S-1"});
    expect(cert.buyerName).toBeUndefined();

    // outras pessoas intactas
    ["users/u2", "wallets/u2", "trips/trip2", "carbon_projects/pr2", "purchases/pu2"]
        .forEach((p) => expect([p, s.store.has(p)]).toEqual([p, true]));
    expect(s.store.get("purchases/pu2").userId).toBe("u2");

    // arquivos e login
    STORAGE_PREFIXES.forEach((f) => expect(s.prefixes).toContain(`${f}/u1/`));
    expect(s.deleted).toEqual(["u1"]);
  });

  test("carimbo de exclusão não guarda o uid nem dado pessoal", async () => {
    const s = setup();
    await seed(s);
    await s.h.deleteMyAccount(s.req("u1"));
    const stamps = [...s.store.entries()].filter(([k]) => k.startsWith("account_deletions/"));
    expect(stamps.length).toBe(1);
    const text = JSON.stringify(stamps[0][1]);
    expect(text).not.toContain("u1\"");
    expect(text).not.toContain("a@b.com");
    expect(stamps[0][1].ref).toHaveLength(16);
  });

  test("pode ser repetida: login já removido não é erro", async () => {
    const s = setup();
    await seed(s);
    s.auth.deleteUser.mockRejectedValueOnce({code: "auth/user-not-found"});
    const r = await s.h.deleteMyAccount(s.req("u1"));
    expect(r.ok).toBe(true);
  });

  test("falha no meio devolve erro amigável e deixa tentar de novo", async () => {
    const s = setup();
    await seed(s);
    s.auth.deleteUser.mockRejectedValueOnce(new Error("boom"));
    await expectCode(s.h.deleteMyAccount(s.req("u1")), "internal");
    // o que já saiu continua fora; a segunda tentativa termina
    expect(s.store.has("users/u1")).toBe(false);
    const r = await s.h.deleteMyAccount(s.req("u1"));
    expect(r.ok).toBe(true);
    expect(s.deleted).toEqual(["u1"]);
  });
});
