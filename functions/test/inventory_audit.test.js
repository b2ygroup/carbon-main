"use strict";

// Inventário com trilha de auditoria: gravação, cadeia de hash, documentos,
// pré-validação, dossiê e envio ao verificador. Nada aqui é auditoria: o teste
// garante que o dossiê é reprodutível e que qualquer adulteração é detectada.

const crypto = require("crypto");
const {Readable} = require("stream");
const {FakeDB, DOC_ID} = require("./fake_firestore");
const {createInventoryHandlers} = require("../inventory_audit");
const chain = require("../inventory_chain");

class TS {
  constructor(ms) {
    this.ms = ms;
  }
  toMillis() {
    return this.ms;
  }
  toDate() {
    return new Date(this.ms);
  }
  static fromDate(d) {
    return new TS(d.getTime());
  }
}

const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const code = async (p) => {
  try {
    await p;
    return "ok";
  } catch (e) {
    return e.code;
  }
};

const YEAR = new Date().getFullYear() - 1;

function fakeBucket(files) {
  return () => ({
    file: (path) => ({
      exists: async () => [files.has(path)],
      getMetadata: async () => [{size: files.has(path) ? files.get(path).length : 0, contentType: "application/pdf"}],
      createReadStream: () => Readable.from([files.get(path)]),
      delete: async () => {
        files.delete(path);
      },
    }),
  });
}

function setup() {
  let t = Date.UTC(2026, 9, 20, 12, 0, 0);
  const db = new FakeDB({now: () => (t += 1000), makeTimestamp: (ms) => new TS(ms)});
  const files = new Map();
  const FieldPath = {documentId: () => DOC_ID};
  const h = createInventoryHandlers({db, FieldValue: db.FieldValue, Timestamp: TS, FieldPath, bucket: fakeBucket(files)});
  db.seed("users/C1", {accountType: "PJ", fullName: "Indústria Teste", cnpj: "11222333000181", businessSector: "Embalagens"});
  return {db, h, files};
}

const base = (over = {}) => ({
  year: YEAR, scope: 2, category: "s2_localizacao", method: "calculado", verification: "declared",
  activityQty: 100000, activityUnit: "kWh", factor: 0.0385, factorSource: "MCTI 2024", tco2e: 3.85, ...over,
});

async function addDoc(h, files, uid, name, content, extra = {}) {
  const storagePath = `audit_docs/${uid}/${name}`;
  files.set(storagePath, Buffer.from(content));
  return h.registerAuditDocument(rq(uid, {storagePath, year: YEAR, docType: "fatura_energia", fileName: name, ...extra}));
}

async function trail(h, uid) {
  return h.getAuditTrail(rq(uid, {limit: 300}));
}

describe("lançamentos", () => {
  test("cria, atualiza e apaga com evento encadeado em cada passo", async () => {
    const {db, h} = setup();
    const {id} = await h.saveEmissionDeclaration(rq("C1", base()));
    expect(db.read(`emission_declarations/${id}`)).toMatchObject({companyId: "C1", tco2e: 3.85, category: "s2_localizacao"});
    await h.saveEmissionDeclaration(rq("C1", base({id, activityQty: 120000, tco2e: 4.62})));
    await h.deleteEmissionDeclaration(rq("C1", {id}));
    expect(db.read(`emission_declarations/${id}`)).toBeUndefined();
    const t = await trail(h, "C1");
    expect(t.events.map((e) => e.type).reverse()).toEqual(["declaration_created", "declaration_updated", "declaration_deleted"]);
    expect(t.integrity.ok).toBe(true);
    expect(t.integrity.count).toBe(3);
  });

  test("calcula tCO2e a partir de quantidade x fator quando o total não vem", async () => {
    const {db, h} = setup();
    const {id} = await h.saveEmissionDeclaration(rq("C1", base({tco2e: ""})));
    expect(db.read(`emission_declarations/${id}`).tco2e).toBeCloseTo(3.85, 6);
  });

  test("avisa quando o valor difere de quantidade x fator", async () => {
    const {h} = setup();
    const r = await h.saveEmissionDeclaration(rq("C1", base({tco2e: 9})));
    expect(r.recalculationWarning).toMatch(/difere do cálculo/);
  });

  test("rejeita login ausente, categoria fora do escopo, ano e valores inválidos", async () => {
    const {h} = setup();
    expect(await code(h.saveEmissionDeclaration(rq(null, base())))).toBe("unauthenticated");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({scope: 1}))))).toBe("invalid-argument");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({year: 1999}))))).toBe("invalid-argument");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({tco2e: 0, activityQty: null, factor: null}))))).toBe("invalid-argument");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({activityQty: -5}))))).toBe("invalid-argument");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({method: "chute"}))))).toBe("invalid-argument");
    expect(await code(h.saveEmissionDeclaration(rq("C1", base({verification: "third_party", verifier: ""}))))).toBe("invalid-argument");
  });

  test("uma empresa não altera nem apaga lançamento de outra", async () => {
    const {db, h} = setup();
    db.seed("users/C2", {accountType: "PJ"});
    const {id} = await h.saveEmissionDeclaration(rq("C1", base()));
    expect(await code(h.saveEmissionDeclaration(rq("C2", base({id}))))).toBe("not-found");
    expect(await code(h.deleteEmissionDeclaration(rq("C2", {id})))).toBe("not-found");
    expect(db.read(`emission_declarations/${id}`)).toBeDefined();
  });
});

describe("trilha de auditoria", () => {
  test("detecta evento adulterado, removido e cadeia truncada", async () => {
    const {db, h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base()));
    await h.saveEmissionDeclaration(rq("C1", base({category: "s2_escolha"})));
    await h.saveEmissionDeclaration(rq("C1", base({category: "s2_vapor"})));
    expect((await trail(h, "C1")).integrity.ok).toBe(true);

    const id2 = chain.eventId("C1", 2);
    const original = db.read(`audit_events/${id2}`);
    db.seed(`audit_events/${id2}`, {...original, dataJson: original.dataJson.replace("3.85", "0.01")});
    const adulterado = (await trail(h, "C1")).integrity;
    expect(adulterado.ok).toBe(false);
    expect(adulterado.brokenAt).toBe(2);

    db.seed(`audit_events/${id2}`, original);
    expect((await trail(h, "C1")).integrity.ok).toBe(true);

    db.docs.delete(`audit_events/${id2}`);
    expect((await trail(h, "C1")).integrity.ok).toBe(false);
  });

  test("cada empresa tem a sua própria cadeia, sem misturar eventos", async () => {
    const {db, h} = setup();
    db.seed("users/C2", {accountType: "PJ"});
    await h.saveEmissionDeclaration(rq("C1", base()));
    await h.saveEmissionDeclaration(rq("C2", base()));
    await h.saveEmissionDeclaration(rq("C2", base({category: "s2_escolha"})));
    expect((await trail(h, "C1")).integrity.count).toBe(1);
    expect((await trail(h, "C2")).integrity.count).toBe(2);
    expect((await trail(h, "C2")).integrity.ok).toBe(true);
  });
});

describe("documentos de evidência", () => {
  test("registra com SHA-256 do arquivo e liga ao lançamento", async () => {
    const {db, h, files} = setup();
    const {id} = await h.saveEmissionDeclaration(rq("C1", base()));
    const r = await addDoc(h, files, "C1", "fatura.pdf", "conteudo-da-fatura", {declarationId: id});
    expect(r.sha256).toBe(crypto.createHash("sha256").update("conteudo-da-fatura").digest("hex"));
    expect(db.read(`audit_documents/${r.id}`)).toMatchObject({companyId: "C1", declarationId: id, sha256: r.sha256});
    expect((await trail(h, "C1")).integrity.ok).toBe(true);
  });

  test("recusa caminho de outra empresa, arquivo inexistente e vazio", async () => {
    const {h, files} = setup();
    expect(await code(h.registerAuditDocument(rq("C1", {storagePath: "audit_docs/C2/x.pdf", year: YEAR})))).toBe("permission-denied");
    expect(await code(h.registerAuditDocument(rq("C1", {storagePath: "audit_docs/C1/../C2/x.pdf", year: YEAR})))).toBe("permission-denied");
    expect(await code(h.registerAuditDocument(rq("C1", {storagePath: "audit_docs/C1/nao-existe.pdf", year: YEAR})))).toBe("not-found");
    files.set("audit_docs/C1/vazio.pdf", Buffer.alloc(0));
    expect(await code(h.registerAuditDocument(rq("C1", {storagePath: "audit_docs/C1/vazio.pdf", year: YEAR})))).toBe("invalid-argument");
  });

  test("não duplica o mesmo arquivo e sinaliza conteúdo repetido", async () => {
    const {db, h, files} = setup();
    const a = await addDoc(h, files, "C1", "a.pdf", "igual");
    const again = await addDoc(h, files, "C1", "a.pdf", "igual");
    expect(again.id).toBe(a.id);
    const b = await addDoc(h, files, "C1", "b.pdf", "igual");
    expect(b.duplicateOf).toBe(a.id);
    expect([...db.docs.keys()].filter((k) => k.startsWith("audit_documents/")).length).toBe(2);
  });

  test("não liga documento a lançamento de outra empresa", async () => {
    const {db, h, files} = setup();
    db.seed("users/C2", {accountType: "PJ"});
    const {id} = await h.saveEmissionDeclaration(rq("C2", base()));
    expect(await code(addDoc(h, files, "C1", "x.pdf", "x", {declarationId: id}))).toBe("not-found");
  });

  test("remover apaga registro e arquivo e deixa evento", async () => {
    const {db, h, files} = setup();
    const r = await addDoc(h, files, "C1", "a.pdf", "abc");
    await h.removeAuditDocument(rq("C1", {documentId: r.id}));
    expect(db.read(`audit_documents/${r.id}`)).toBeUndefined();
    expect(files.has("audit_docs/C1/a.pdf")).toBe(false);
    const t = await trail(h, "C1");
    expect(t.events[0].type).toBe("document_removed");
    expect(t.integrity.ok).toBe(true);
    expect(await code(h.removeAuditDocument(rq("C2", {documentId: r.id})))).toBe("not-found");
  });

  test("apagar lançamento desvincula os documentos mas os mantém", async () => {
    const {db, h, files} = setup();
    const {id} = await h.saveEmissionDeclaration(rq("C1", base()));
    const r = await addDoc(h, files, "C1", "a.pdf", "abc", {declarationId: id});
    await h.deleteEmissionDeclaration(rq("C1", {id}));
    expect(db.read(`audit_documents/${r.id}`).declarationId).toBe("");
  });
});

describe("pré-validação, dossiê e envio ao verificador", () => {
  async function inventarioCompleto(h, files) {
    const s1 = await h.saveEmissionDeclaration(rq("C1", base({
      scope: 1, category: "s1_estacionaria", activityQty: 5000, activityUnit: "L", factor: 2.5, factorSource: "GHG Protocol Brasil", tco2e: 12.5,
    })));
    const s2 = await h.saveEmissionDeclaration(rq("C1", base()));
    const s3 = await h.saveEmissionDeclaration(rq("C1", base({
      scope: 3, category: "s3_residuos", method: "estimado", activityQty: null, factor: null, tco2e: 2,
    })));
    await addDoc(h, files, "C1", "diesel.pdf", "nf-diesel", {declarationId: s1.id, docType: "nota_fiscal"});
    await addDoc(h, files, "C1", "energia.pdf", "fatura", {declarationId: s2.id});
    return {s1, s2, s3};
  }

  test("sem lançamentos a validação acusa erro", async () => {
    const {h} = setup();
    const v = await h.runInventoryValidation(rq("C1", {year: YEAR}));
    expect(v.errors).toBe(1);
    expect(v.findings[0].code).toBe("E001");
  });

  test("lançamento calculado sem evidência é erro; estimado é só aviso", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base()));
    await h.saveEmissionDeclaration(rq("C1", base({scope: 3, category: "s3_residuos", method: "estimado", activityQty: null, factor: null, tco2e: 2})));
    const v = await h.runInventoryValidation(rq("C1", {year: YEAR}));
    const e005 = v.findings.filter((f) => f.code === "E005");
    expect(e005.map((f) => f.severity).sort()).toEqual(["error", "warning"]);
  });

  test("não envia com erro pendente; envia quando corrigido e guarda o hash do pacote", async () => {
    const {db, h, files} = setup();
    const pendente = await h.saveEmissionDeclaration(rq("C1", base()));
    expect(await code(h.submitInventoryForVerification(rq("C1", {year: YEAR})))).toBe("failed-precondition");
    await h.deleteEmissionDeclaration(rq("C1", {id: pendente.id}));

    await inventarioCompleto(h, files);
    const sent = await h.submitInventoryForVerification(rq("C1", {year: YEAR, note: "primeiro ciclo", preferredVerifier: "Organismo X"}));
    expect(sent.status).toBe("submitted_for_verification");
    const cycle = db.read(`inventory_cycles/C1_${YEAR}`);
    expect(cycle).toMatchObject({status: "submitted_for_verification", packageHash: sent.packageHash, preferredVerifier: "Organismo X"});
    expect(JSON.parse(cycle.manifestJson).year).toBe(YEAR);
  });

  test("dossiê é reprodutível: mesmo conteúdo, mesmo hash; mudou um número, hash muda", async () => {
    const {h, files} = setup();
    const {s2} = await inventarioCompleto(h, files);
    const a = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    const b = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    expect(a.packageHash).toBe(b.packageHash);
    expect(a.manifest.totals.total).toBeCloseTo(12.5 + 3.85 + 2, 6);
    expect(a.manifest.totals).toMatchObject({scope1: 12.5, scope2: 3.85, scope3: 2});
    expect(a.manifest.disclaimer).toMatch(/não audita, não verifica e não certifica/);
    await h.saveEmissionDeclaration(rq("C1", base({id: s2.id, activityQty: 200000, tco2e: 7.7})));
    const c = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    expect(c.packageHash).not.toBe(a.packageHash);
  });

  test("alterar qualquer coisa depois do envio reabre o ciclo como rascunho", async () => {
    const {db, h, files} = setup();
    const {s2} = await inventarioCompleto(h, files);
    await h.submitInventoryForVerification(rq("C1", {year: YEAR}));
    await h.saveEmissionDeclaration(rq("C1", base({id: s2.id, notes: "corrigido"})));
    expect(db.read(`inventory_cycles/C1_${YEAR}`).status).toBe("draft");
    const types = (await trail(h, "C1")).events.map((e) => e.type);
    expect(types).toContain("cycle_reopened");

    await h.submitInventoryForVerification(rq("C1", {year: YEAR}));
    await addDoc(h, files, "C1", "novo.pdf", "novo");
    expect(db.read(`inventory_cycles/C1_${YEAR}`).status).toBe("draft");
    expect((await trail(h, "C1")).integrity.ok).toBe(true);
  });

  test("a validação usa o ano anterior para apontar variação acima de 30%", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base({year: YEAR - 1})));
    await h.saveEmissionDeclaration(rq("C1", base({activityQty: 200000, tco2e: 7.7})));
    const v = await h.runInventoryValidation(rq("C1", {year: YEAR}));
    expect(v.findings.some((f) => f.code === "W005")).toBe(true);
  });

  test("dossiê de uma empresa nunca traz dado de outra", async () => {
    const {db, h} = setup();
    db.seed("users/C2", {accountType: "PJ", fullName: "Outra"});
    await h.saveEmissionDeclaration(rq("C2", base({tco2e: 999, activityQty: null, factor: null})));
    await h.saveEmissionDeclaration(rq("C1", base()));
    const d = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    expect(d.manifest.totals.total).toBeCloseTo(3.85, 6);
    expect(d.manifest.company.name).toBe("Indústria Teste");
  });
});
