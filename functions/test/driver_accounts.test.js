"use strict";

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {createMapsHandlers} = require("../maps_proxy");
const {calculateTripEmissions} = require("../emissions");

function fakeAuth() {
  const users = new Map();
  let n = 0;
  return {
    users,
    failDelete: false,
    createUser: jest.fn(async ({email, password, displayName}) => {
      if (!/^[^\s@]+@[^\s@]+$/.test(email)) throw Object.assign(new Error("bad"), {code: "auth/invalid-email"});
      if (password.length < 6) throw Object.assign(new Error("weak"), {code: "auth/invalid-password"});
      for (const u of users.values()) {
        if (u.email === email) throw Object.assign(new Error("exists"), {code: "auth/email-already-exists"});
      }
      const uid = `NEW${++n}`;
      users.set(uid, {uid, email, password, displayName});
      return {uid};
    }),
    updateUser: jest.fn(async (uid, patch) => {
      if (!users.has(uid)) throw Object.assign(new Error("nf"), {code: "auth/user-not-found"});
      Object.assign(users.get(uid), patch);
    }),
    deleteUser: jest.fn(async (uid) => {
      users.delete(uid);
    }),
  };
}

function setup() {
  const db = new FakeDB({now: () => Date.UTC(2026, 9, 21, 15, 0, 0)});
  const auth = fakeAuth();
  const log = {warn: jest.fn(), error: jest.fn(), info: jest.fn()};
  const h = createFleetHandlers({
    db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, auth: () => auth,
  });
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog", email: "gestor@translog.com"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João", email: "joao@x.com", phone: "11999990000"});
  db.seed("users/X1", {accountType: "PF", companyId: "C2", fullName: "De outra empresa"});
  db.seed("users/P1", {accountType: "PF", fullName: "Pessoa Física"});
  db.seed("vehicles/vF", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel", make: "Volvo", model: "FH"});
  db.seed("vehicles/vOther", {userId: "C2", companyId: "C2", licensePlate: "ZZZ9Z99", type: "heavyTruckDiesel"});
  return {db, auth, h, log};
}

const req = (uid, data) => ({auth: uid ? {uid} : null, data});
const code = async (p) => {
  try {
    await p;
    return null;
  } catch (e) {
    return e.code;
  }
};

describe("createDriver", () => {
  test("cria login, motorista e carteira, e devolve a senha gerada", async () => {
    const {db, auth, h} = setup();
    const out = await h.createDriver(req("C1", {name: "  Maria  da Silva ", email: " Maria@Frota.com ", driverType: "own", phone: "11 98888-7777"}));
    expect(out.ok).toBe(true);
    expect(out.passwordGenerated).toBe(true);
    expect(out.password).toMatch(/^[a-km-np-zA-HJ-NP-Z2-9]{10}$/);
    expect(out.email).toBe("maria@frota.com");
    expect(auth.users.get(out.driverId)).toMatchObject({email: "maria@frota.com", displayName: "Maria da Silva"});
    expect(db.read(`users/${out.driverId}`)).toMatchObject({
      uid: out.driverId, fullName: "Maria da Silva", companyId: "C1", accountType: "PF",
      driverType: "own", driverActive: true, phone: "11 98888-7777", segments: ["vehicle"],
    });
    expect(db.read(`wallets/${out.driverId}`)).toMatchObject({balance: 0, userId: out.driverId});
    expect(out.vehicleAssigned).toBe(false);
  });

  test("usa a senha informada pelo gestor e grava terceiro com a empresa dele", async () => {
    const {db, h} = setup();
    const out = await h.createDriver(req("C1", {
      name: "Marcos Terceiro", email: "marcos@x.com", driverType: "third_party",
      thirdPartyCompany: "TransX", password: "senha123",
    }));
    expect(out.password).toBe("senha123");
    expect(out.passwordGenerated).toBe(false);
    expect(db.read(`users/${out.driverId}`)).toMatchObject({driverType: "third_party", thirdPartyCompany: "TransX"});
  });

  test("atribui o veículo quando informado", async () => {
    const {db, h} = setup();
    const out = await h.createDriver(req("C1", {name: "Ana Souza", email: "ana@x.com", vehicleId: "vF"}));
    expect(out.vehicleAssigned).toBe(true);
    expect(db.read(`users/${out.driverId}`).assignedVehicleId).toBe("vF");
    expect(db.read("vehicles/vF").assignedDriverId).toBe(out.driverId);
  });

  test("e-mail repetido devolve already-exists com mensagem clara e não cria nada", async () => {
    const {db, auth, h} = setup();
    await h.createDriver(req("C1", {name: "Ana Souza", email: "ana@x.com"}));
    const before = [...db.docs.keys()].length;
    let err;
    try {
      await h.createDriver(req("C1", {name: "Outra Ana", email: "ANA@x.com"}));
    } catch (e) {
      err = e;
    }
    expect(err.code).toBe("already-exists");
    expect(err.message).toMatch(/já tem cadastro/);
    expect([...db.docs.keys()].length).toBe(before);
    expect(auth.users.size).toBe(1);
  });

  test("validações: nome, e-mail, senha, tipo e terceiro sem empresa", async () => {
    const {h} = setup();
    expect(await code(h.createDriver(req("C1", {name: "Jo", email: "a@b.com"})))).toBe("invalid-argument");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "sem-arroba"})))).toBe("invalid-argument");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com", password: "123"})))).toBe("invalid-argument");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com", driverType: "x"})))).toBe("invalid-argument");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com", driverType: "third_party"})))).toBe("invalid-argument");
  });

  test("só empresa cria; sem login recusa; veículo de outra empresa recusa antes de criar o login", async () => {
    const {auth, h} = setup();
    expect(await code(h.createDriver(req(null, {name: "João Silva", email: "a@b.com"})))).toBe("unauthenticated");
    expect(await code(h.createDriver(req("P1", {name: "João Silva", email: "a@b.com"})))).toBe("permission-denied");
    expect(await code(h.createDriver(req("D1", {name: "João Silva", email: "a@b.com"})))).toBe("permission-denied");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com", vehicleId: "vOther"})))).toBe("permission-denied");
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com", vehicleId: "naoExiste"})))).toBe("not-found");
    expect(auth.createUser).not.toHaveBeenCalled();
  });

  test("se gravar o motorista falhar, desfaz o login", async () => {
    const {db, auth, h} = setup();
    const orig = db.collection.bind(db);
    db.collection = (path) => {
      const ref = orig(path);
      if (path === "wallets") {
        return {...ref, doc: () => ({set: async () => { throw new Error("boom"); }})};
      }
      return ref;
    };
    expect(await code(h.createDriver(req("C1", {name: "João Silva", email: "a@b.com"})))).toBe("internal");
    expect(auth.deleteUser).toHaveBeenCalledTimes(1);
    expect(auth.users.size).toBe(0);
  });
});

describe("resetDriverPassword", () => {
  test("troca a senha de um motorista da empresa e devolve a nova", async () => {
    const {auth, h} = setup();
    auth.users.set("D1", {uid: "D1", email: "joao@x.com", password: "antiga1"});
    const out = await h.resetDriverPassword(req("C1", {driverId: "D1"}));
    expect(out.password).toMatch(/^[a-km-np-zA-HJ-NP-Z2-9]{10}$/);
    expect(out).toMatchObject({email: "joao@x.com", name: "João", phone: "11999990000"});
    expect(auth.users.get("D1").password).toBe(out.password);
  });

  test("recusa motorista de outra empresa, a própria empresa e visitante", async () => {
    const {h} = setup();
    expect(await code(h.resetDriverPassword(req("C1", {driverId: "X1"})))).toBe("permission-denied");
    expect(await code(h.resetDriverPassword(req("C1", {driverId: "C1"})))).toBe("permission-denied");
    expect(await code(h.resetDriverPassword(req("D1", {driverId: "D1"})))).toBe("permission-denied");
    expect(await code(h.resetDriverPassword(req(null, {driverId: "D1"})))).toBe("unauthenticated");
    expect(await code(h.resetDriverPassword(req("C1", {})))).toBe("invalid-argument");
  });
});

describe("maps_proxy", () => {
  const mk = (payload) => {
    const fetch = jest.fn(async () => ({json: async () => payload}));
    const h = createMapsHandlers({fetch, getKey: () => "K"});
    return {h, fetch};
  };

  test("getRouteDistance devolve km com uma casa", async () => {
    const {h, fetch} = mk({status: "OK", routes: [{legs: [{distance: {value: 92456}, duration: {text: "1 h 20 min"}, start_address: "A", end_address: "B"}]}]});
    const out = await h.getRouteDistance(req("U", {origin: "São Paulo, SP", destination: "Campinas, SP"}));
    expect(out).toMatchObject({ok: true, distanceKm: 92.5, durationText: "1 h 20 min"});
    expect(fetch.mock.calls[0][0]).toContain("origin=S%C3%A3o%20Paulo%2C%20SP");
  });

  test("cidade não encontrada vira reason not_found; outros erros viram unavailable", async () => {
    expect(await mk({status: "NOT_FOUND"}).h.getRouteDistance(req("U", {origin: "xx", destination: "yy"})))
        .toEqual({ok: false, reason: "not_found"});
    expect(await mk({status: "REQUEST_DENIED"}).h.getRouteDistance(req("U", {origin: "xx", destination: "yy"})))
        .toMatchObject({ok: false, reason: "unavailable", status: "REQUEST_DENIED"});
  });

  test("exige login e valida entradas", async () => {
    const {h} = mk({status: "OK"});
    expect(await code(h.getRouteDistance(req(null, {origin: "a b", destination: "c d"})))).toBe("unauthenticated");
    expect(await code(h.getRouteDistance(req("U", {origin: "", destination: "c d"})))).toBe("invalid-argument");
    expect(await code(h.reverseGeocodeCity(req("U", {lat: 999, lng: 0})))).toBe("invalid-argument");
  });

  test("reverseGeocodeCity prefere locality", async () => {
    const payload = {status: "OK", results: [{address_components: [
      {long_name: "Estado", types: ["administrative_area_level_1"]},
      {long_name: "Campinas", types: ["locality", "political"]},
    ]}]};
    expect(await mk(payload).h.reverseGeocodeCity(req("U", {lat: -22.9, lng: -47.06}))).toEqual({ok: true, city: "Campinas"});
  });
});
