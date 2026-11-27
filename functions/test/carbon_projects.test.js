// Testa a jornada de projetos de carbono sem Firebase real: Firestore e Storage simulados na memória.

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

const core = require("../carbon_projects_core");
const {createProjectHandlers} = require("../carbon_projects");

// ---------------------------------------------------------------- Firestore simulado
function makeDb() {
  const store = new Map(); // path -> data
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
    const base = opts && opts.merge && store.has(path) ? store.get(path) : {};
    const merged = {...base};
    Object.entries(data).forEach(([k, v]) => {
      merged[k] = (opts && opts.merge && v && typeof v === "object" && !Array.isArray(v) && base[k] && typeof base[k] === "object") ?
        {...base[k], ...v} : v;
    });
    store.set(path, clone(merged));
  }
  function cref(path, filters = [], lim = null) {
    return {
      path,
      doc: (id) => dref(`${path}/${id || `auto${++autoId}`}`),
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
    runTransaction: async (fn) => {
      const writes = [];
      const tx = {
        get: async (r) => r.get(),
        set: (r, data, opts) => writes.push(() => setDoc(r.path, data, opts)),
        delete: (r) => writes.push(() => store.delete(r.path)),
      };
      const out = await fn(tx);
      writes.forEach((w) => w());
      return out;
    },
  };
  return {db, store};
}

// ---------------------------------------------------------------- Storage simulado
function makeBucket(files) {
  return () => ({
    file: (path) => ({
      exists: async () => [files.has(path)],
      getMetadata: async () => [{size: files.get(path).length, contentType: "application/pdf"}],
      delete: async () => { files.delete(path); },
      createReadStream: () => {
        const {Readable} = require("stream");
        return Readable.from([Buffer.from(files.get(path))]);
      },
    }),
  });
}

const FieldValue = {serverTimestamp: () => "TS"};
let clock;
let ctx;

function setup() {
  const fake = makeDb();
  const files = new Map();
  clock = 1_800_000_000_000;
  const h = createProjectHandlers({db: fake.db, FieldValue, now: () => clock, bucket: makeBucket(files)});
  ctx = {...fake, files, h};
}

const as = (uid, data, admin) => ({auth: uid ? {uid, token: admin ? {admin: true} : {}} : null, data});

async function newProject(uid = "u1", over = {}) {
  const r = await ctx.h.createCarbonProject(as(uid, {
    name: "REDD+ Fazenda Boa Vista", role: "owner", kind: "redd", standard: "Verra VCS", location: "Pará", areaHa: 12000, ...over,
  }));
  return r.id;
}
const project = (id) => ctx.store.get(`carbon_projects/${id}`);

beforeEach(setup);

describe("regras puras", () => {
  test("cada tipo gera um checklist próprio", () => {
    const redd = core.buildItems("owner", "redd");
    const energy = core.buildItems("company", "energy");
    expect(redd.t_historico).toBeDefined();
    expect(energy.t_historico).toBeUndefined();
    expect(redd.t_terra).toBeDefined();
    expect(energy.t_terra).toBeUndefined();
    expect(energy.e_medicao).toBeDefined();
  });

  test("itens exclusivos da consultoria só aparecem para ela", () => {
    expect(core.buildItems("consultancy", "redd").t_procuracao).toBeDefined();
    expect(core.buildItems("owner", "redd").t_procuracao).toBeUndefined();
  });

  test("compra tem trilha própria e começa por oferta", () => {
    const items = core.buildItems("buyer", "buy");
    expect(core.stagesFor("buy")[0].id).toBe("oferta");
    expect(items.d_registro.critical).toBe(true);
    expect(items.t_titular).toBeUndefined();
  });

  test("todo item pertence a uma etapa que existe e tem id único", () => {
    ["redd", "arr", "agro", "energy", "waste", "transport", "industry", "buy"].forEach((k) => {
      const role = k === "buy" ? "buyer" : "consultancy";
      const items = Object.values(core.buildItems(role, k));
      const ids = new Set(items.map((i) => i.id));
      expect(ids.size).toBe(items.length);
      expect(items.length).toBeLessThanOrEqual(core.MAX_ITEMS);
      const stages = core.stagesFor(k).map((s) => s.id);
      items.forEach((i) => expect(stages).toContain(i.stage));
      // toda etapa tem ao menos um item crítico
      stages.forEach((s) => expect(items.some((i) => i.stage === s && i.critical)).toBe(true));
    });
  });

  test("plano: teste de 30 dias, depois bloqueia edição", () => {
    const t0 = 1_000_000;
    const plan = core.newPlan(t0);
    expect(core.planState(plan, t0).state).toBe("trial");
    expect(core.planState(plan, t0 + 29 * core.DAY_MS).writable).toBe(true);
    expect(core.planState(plan, t0 + 31 * core.DAY_MS).state).toBe("expired");
    const asked = {...plan, status: "requested", requestedMs: t0 + 31 * core.DAY_MS};
    expect(core.planState(asked, t0 + 33 * core.DAY_MS).writable).toBe(true);
    expect(core.planState(asked, t0 + 40 * core.DAY_MS).writable).toBe(false);
    const active = {status: "active", activeUntilMs: t0 + 100 * core.DAY_MS};
    expect(core.planState(active, t0 + 50 * core.DAY_MS).state).toBe("active");
    expect(core.planState(active, t0 + 101 * core.DAY_MS).state).toBe("expired");
  });
});

describe("criar projeto", () => {
  test("exige login", async () => {
    await expect(ctx.h.createCarbonProject(as(null, {}))).rejects.toThrow();
  });

  test("cria com checklist, etapa inicial, teste grátis e trilha", async () => {
    const id = await newProject();
    const p = project(id);
    expect(p.ownerId).toBe("u1");
    expect(p.stage).toBe("triagem");
    expect(p.plan.status).toBe("trial");
    expect(Object.keys(p.items).length).toBeGreaterThan(20);
    expect(p.itemCount).toBe(Object.keys(p.items).length);
    expect(p.doneCount).toBe(0);
    expect(p.chainSeq).toBe(1);
    expect(ctx.store.get(`carbon_projects/${id}/activity/000001`).type).toBe("project_created");
  });

  test("papel comprador força o tipo compra", async () => {
    const id = await newProject("u1", {role: "buyer", kind: "redd", name: "Compra Biofílica"});
    expect(project(id).kind).toBe("buy");
    expect(project(id).stage).toBe("oferta");
  });

  test("valida nome, papel e tipo", async () => {
    await expect(ctx.h.createCarbonProject(as("u1", {name: "ab", role: "owner", kind: "redd"}))).rejects.toThrow();
    await expect(ctx.h.createCarbonProject(as("u1", {name: "Projeto", role: "x", kind: "redd"}))).rejects.toThrow();
    await expect(ctx.h.createCarbonProject(as("u1", {name: "Projeto", role: "owner", kind: "x"}))).rejects.toThrow();
  });

  test("limite de projetos por conta", async () => {
    for (let i = 0; i < 30; i++) await newProject("u1", {name: `Projeto ${i}`});
    await expect(newProject("u1", {name: "Projeto 31"})).rejects.toMatchObject({code: "resource-exhausted"});
  });
});

describe("itens", () => {
  test("só o dono mexe no projeto", async () => {
    const id = await newProject();
    await expect(ctx.h.updateProjectItem(as("u2", {projectId: id, itemId: "t_titular", note: "x"})))
        .rejects.toMatchObject({code: "permission-denied"});
  });

  test("não marca como recebido sem arquivo", async () => {
    const id = await newProject();
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", status: "received"})))
        .rejects.toMatchObject({code: "failed-precondition"});
  });

  test("'não se aplica' e 'devolvido' exigem motivo", async () => {
    const id = await newProject();
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_regularidade", status: "na"})))
        .rejects.toThrow();
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", status: "rejected"})))
        .rejects.toThrow();
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_regularidade", status: "na", note: "Imóvel novo, sem ITR ainda"}));
    expect(project(id).items.t_regularidade.status).toBe("na");
    expect(project(id).doneCount).toBe(1);
  });

  test("item de informação aceita texto no lugar de arquivo", async () => {
    const id = await newProject();
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_metodologia", valueText: "Verra VM0015"}));
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_metodologia", status: "received"}));
    expect(project(id).items.t_metodologia.valueText).toBe("Verra VM0015");
    expect(project(id).items.t_metodologia.status).toBe("received");
  });

  test("item que o app confere pode ser confirmado pelos dados do app", async () => {
    const id = await newProject();
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_historico", status: "received", evidence: "app"}));
    expect(project(id).items.t_historico.status).toBe("received");
  });

  test("texto em item que não é de informação é recusado", async () => {
    const id = await newProject();
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", valueText: "x"}))).rejects.toThrow();
  });

  test("item inexistente", async () => {
    const id = await newProject();
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "nao_existe", note: "x"})))
        .rejects.toMatchObject({code: "not-found"});
  });
});

describe("pedido de documentos", () => {
  test("marca como solicitado e registra para quem", async () => {
    const id = await newProject();
    const r = await ctx.h.requestProjectDocuments(as("u1", {
      projectId: id, itemIds: ["t_titular", "t_terra", "inexistente"], to: "Maria (consultora)", channel: "whatsapp",
    }));
    expect(r.count).toBe(2);
    const it = project(id).items.t_terra;
    expect(it.status).toBe("requested");
    expect(it.requestedTo).toBe("Maria (consultora)");
    expect(it.requestedMs).toBe(clock);
  });

  test("recusa quando nada está pendente", async () => {
    const id = await newProject();
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_regularidade", status: "na", note: "n/a"}));
    await expect(ctx.h.requestProjectDocuments(as("u1", {projectId: id, itemIds: ["t_regularidade"], to: "x"})))
        .rejects.toMatchObject({code: "failed-precondition"});
  });
});

describe("documentos", () => {
  async function upload(id, itemId, name, content, uid = "u1") {
    const path = `carbon_project_docs/${uid}/${id}_${itemId}_${name}`;
    ctx.files.set(path, content);
    return ctx.h.registerProjectDocument(as(uid, {projectId: id, itemId, storagePath: path, fileName: name}));
  }

  test("calcula SHA-256 no servidor e marca o item como recebido", async () => {
    const id = await newProject();
    const r = await upload(id, "t_titular", "rg.pdf", "conteudo-rg");
    expect(r.sha256).toMatch(/^[0-9a-f]{64}$/);
    const it = project(id).items.t_titular;
    expect(it.status).toBe("received");
    expect(it.docCount).toBe(1);
    expect(it.sha256).toBe(r.sha256);
    expect(project(id).docTotal).toBe(1);
  });

  test("arquivo repetido é sinalizado, nova versão sobe o contador", async () => {
    const id = await newProject();
    const a = await upload(id, "t_titular", "rg.pdf", "mesmo");
    const b = await upload(id, "t_titular", "rg2.pdf", "mesmo");
    expect(b.duplicateOf).toBe(a.id);
    expect(project(id).items.t_titular.docCount).toBe(2);
  });

  test("não aceita arquivo de outra pasta nem de outro dono", async () => {
    const id = await newProject();
    ctx.files.set("carbon_project_docs/u2/x.pdf", "a");
    await expect(ctx.h.registerProjectDocument(as("u1", {projectId: id, itemId: "t_titular", storagePath: "carbon_project_docs/u2/x.pdf"})))
        .rejects.toMatchObject({code: "permission-denied"});
    await expect(ctx.h.registerProjectDocument(as("u1", {projectId: id, itemId: "t_titular", storagePath: `carbon_project_docs/u1/${id}_../x`})))
        .rejects.toThrow();
  });

  test("remover o único arquivo devolve o item a pendente", async () => {
    const id = await newProject();
    const r = await upload(id, "t_titular", "rg.pdf", "abc");
    await ctx.h.removeProjectDocument(as("u1", {projectId: id, docId: r.id}));
    const it = project(id).items.t_titular;
    expect(it.docCount).toBe(0);
    expect(it.status).toBe("pending");
    expect(project(id).docTotal).toBe(0);
    expect(ctx.files.size).toBe(0);
  });

  test("remover a versão nova mantém o item apontando para a anterior", async () => {
    const id = await newProject();
    await upload(id, "t_titular", "v1.pdf", "um");
    clock += 1000;
    const b = await upload(id, "t_titular", "v2.pdf", "dois");
    await ctx.h.removeProjectDocument(as("u1", {projectId: id, docId: b.id}));
    const it = project(id).items.t_titular;
    expect(it.docName).toBe("v1.pdf");
    expect(it.status).toBe("received");
  });
});

describe("etapas e portões de qualidade", () => {
  async function fillCritical(id, stageId) {
    const items = project(id).items;
    for (const i of Object.values(items).filter((x) => x.stage === stageId && x.critical)) {
      if (i.value) {
        await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: i.id, valueText: "x"}));
      } else {
        await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: i.id, status: "na", note: "teste"}));
        continue;
      }
      await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: i.id, status: "received"}));
    }
  }

  test("não avança com item crítico faltando e lista o que falta", async () => {
    const id = await newProject();
    const err = await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "estrutura"})).catch((e) => e);
    expect(err.code).toBe("failed-precondition");
    expect(err.details.missing.length).toBeGreaterThan(3);
    expect(project(id).stage).toBe("triagem");
  });

  test("avança uma etapa de cada vez quando os críticos estão prontos", async () => {
    const id = await newProject();
    await fillCritical(id, "triagem");
    await expect(ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "validacao"}))).rejects.toThrow();
    await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "estrutura"}));
    expect(project(id).stage).toBe("estrutura");
    expect(project(id).stageIndex).toBe(1);
  });

  test("reabrir etapa exige motivo", async () => {
    const id = await newProject();
    await fillCritical(id, "triagem");
    await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "estrutura"}));
    await expect(ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "triagem"}))).rejects.toThrow();
    await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "triagem", reason: "Mapa corrigido"}));
    expect(project(id).stage).toBe("triagem");
  });

  test("conclui o projeto só na última etapa e com críticos prontos", async () => {
    const id = await newProject("u1", {kind: "energy", name: "Solar Usina X"});
    await expect(ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "done"}))).rejects.toThrow();
    const stages = project(id).stages.map((s) => s.id);
    for (let i = 0; i < stages.length - 1; i++) {
      await fillCritical(id, stages[i]);
      await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: stages[i + 1]}));
    }
    await fillCritical(id, stages[stages.length - 1]);
    await ctx.h.advanceProjectStage(as("u1", {projectId: id, toStage: "done"}));
    expect(project(id).status).toBe("completed");
  });
});

describe("plano por projeto", () => {
  test("depois do teste só leitura; pedido dá 7 dias; admin ativa", async () => {
    const id = await newProject();
    clock += 31 * core.DAY_MS;
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", note: "x"})))
        .rejects.toThrow(/plan_expired/);
    await ctx.h.requestProjectPlan(as("u1", {projectId: id, contact: "11 99999-0000"}));
    expect(project(id).plan.status).toBe("requested");
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", note: "ok na carência"}));
    clock += 8 * core.DAY_MS;
    await expect(ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", note: "y"}))).rejects.toThrow();
    await expect(ctx.h.activateProjectPlan(as("u1", {projectId: id, months: 12}))).rejects.toMatchObject({code: "permission-denied"});
    const r = await ctx.h.activateProjectPlan(as("admin", {projectId: id, months: 12}, true));
    expect(r.activeUntilMs).toBeGreaterThan(clock);
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", note: "voltou"}));
    expect(project(id).items.t_titular.note).toBe("voltou");
  });

  test("upload também respeita o plano", async () => {
    const id = await newProject();
    clock += 31 * core.DAY_MS;
    const path = `carbon_project_docs/u1/${id}_t_titular_a.pdf`;
    ctx.files.set(path, "a");
    await expect(ctx.h.registerProjectDocument(as("u1", {projectId: id, itemId: "t_titular", storagePath: path})))
        .rejects.toThrow(/plan_expired/);
  });
});

describe("trilha e pasta de entrega", () => {
  test("a cadeia de hashes confere e detecta adulteração", async () => {
    const id = await newProject();
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_titular", note: "a"}));
    await ctx.h.updateProjectItem(as("u1", {projectId: id, itemId: "t_ideia", note: "b"}));
    const pack = await ctx.h.getProjectPackage(as("u1", {projectId: id}));
    expect(pack.trail.events).toBe(3);
    expect(pack.trail.chainOk).toBe(true);
    expect(pack.trail.head).toBe(project(id).chainHead);
    expect(pack.disclaimer).toMatch(/não valida/);

    const k = "carbon_projects/" + id + "/activity/000002";
    ctx.store.set(k, {...ctx.store.get(k), summary: "adulterado"});
    const bad = await ctx.h.getProjectPackage(as("u1", {projectId: id}));
    expect(bad.trail.chainOk).toBe(false);
  });

  test("a pasta de entrega lista itens e documentos", async () => {
    const id = await newProject();
    const path = `carbon_project_docs/u1/${id}_t_titular_rg.pdf`;
    ctx.files.set(path, "rg");
    await ctx.h.registerProjectDocument(as("u1", {projectId: id, itemId: "t_titular", storagePath: path, fileName: "rg.pdf"}));
    const pack = await ctx.h.getProjectPackage(as("u1", {projectId: id}));
    expect(pack.documents).toHaveLength(1);
    expect(pack.documents[0].sha256).toMatch(/^[0-9a-f]{64}$/);
    expect(pack.items.length).toBe(project(id).itemCount);
  });

  test("outro usuário não baixa a pasta", async () => {
    const id = await newProject();
    await expect(ctx.h.getProjectPackage(as("u2", {projectId: id}))).rejects.toMatchObject({code: "permission-denied"});
  });
});
