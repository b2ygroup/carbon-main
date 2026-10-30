"use strict";

// Livro de séries aposentadas, registro estruturado com hash, selo na trilha de auditoria
// e verificação pública do certificado.

const {FakeDB} = require("./fake_firestore");
const chain = require("../inventory_chain");
const {createInventoryHandlers} = require("../inventory_audit");
const {
  createRetirementCore, parseSerials, normalizeRanges, countOf, makeVerificationCode,
} = require("../retirement_ledger");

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

const code = async (p) => {
  try {
    await p;
    return "ok";
  } catch (e) {
    return e.code;
  }
};

function setup() {
  const clock = {t: Date.UTC(2026, 9, 29, 12, 0, 0)};
  const now = () => clock.t;
  const db = new FakeDB({now, makeTimestamp: (ms) => new TS(ms)});
  const core = createRetirementCore({db, FieldValue: db.FieldValue, Timestamp: TS, now});
  const order = (id, companyId, tonnes, over = {}) => {
    const o = {
      companyId, tonnes, status: "paid", purpose: "Compensação 2025",
      contact: {name: `Contato ${companyId}`},
      quote: {standard: "Verra (VCS)", project: "Projeto Floresta Viva", vintage: "2022", supplier: "Carbon Free"},
      ...over,
    };
    db.seed(`certified_offset_orders/${id}`, o);
    return o;
  };
  const retire = (orderId, input, actorUid = "ADM") => {
    const o = db.read(`certified_offset_orders/${orderId}`);
    return db.runTransaction((tx) => core.commit(tx, {orderId, order: o, input, actorUid}));
  };
  return {db, clock, core, order, retire};
}

const base = (over = {}) => ({
  registry: "Verra Registry", serials: "A: 1-3", creditType: "removal", creditKind: "nature",
  country: "Brasil", correspondingAdjustment: "none", beneficiary: "Indústria Alfa S.A.", retirementUrl: "https://registry.verra.org/retirement/123",
  ...over,
});

describe("leitura dos números de série", () => {
  test("formato do Verra: lote-início-fim-resto", () => {
    const r = parseSerials("10883-410427329-410428328-VCS-VCU-1008-VER-BR-14-1920-01012019-31122019-0");
    expect(r).toEqual([{series: "VCS-VCU-1008-VER-BR-14-1920-01012019-31122019-0", from: 410427329, to: 410428328}]);
    expect(countOf(r)).toBe(1000);
  });

  test("série com dois pontos, unidade única, sem série e várias linhas", () => {
    expect(parseSerials("lote-a: 100-250")).toEqual([{series: "LOTE-A", from: 100, to: 250}]);
    expect(parseSerials("lote-a: 7")).toEqual([{series: "LOTE-A", from: 7, to: 7}]);
    expect(parseSerials("5-9")).toEqual([{series: "", from: 5, to: 9}]);
    expect(parseSerials("A: 1-3;\nB: 10-12\n\n")).toHaveLength(2);
  });

  test("formato desconhecido é recusado com mensagem clara", () => {
    expect(() => parseSerials("série qualquer")).toThrow(/Não reconheci/);
  });

  test("faixas repetidas ou sobrepostas na mesma aposentadoria são recusadas; séries diferentes convivem", () => {
    expect(() => normalizeRanges([{series: "A", from: 1, to: 10}, {series: "A", from: 10, to: 12}])).toThrow(/sobrep/);
    expect(() => normalizeRanges([{series: "A", from: 5, to: 4}])).toThrow(/inválida/);
    expect(normalizeRanges([{series: "B", from: 1, to: 10}, {series: "A", from: 1, to: 10}]).map((r) => r.series)).toEqual(["A", "B"]);
    expect(normalizeRanges([{series: "A", from: 1, to: 10}, {series: "A", from: 11, to: 12}])).toHaveLength(2);
  });
});

describe("aposentadoria no livro", () => {
  test("grava faixas, certificado público e sela o fato na trilha da empresa", async () => {
    const {db, order, retire} = setup();
    order("O1", "C1", 3);
    const r = await retire("O1", base());

    expect(r.code).toMatch(/^[A-HJ-NP-Z2-9]{5}-[A-HJ-NP-Z2-9]{5}$/);
    expect(r.retirement).toMatchObject({quantity: 3, recordHash: r.recordHash, verificationCode: r.code, chainSeq: 1});

    const ranges = [...db.docs.keys()].filter((k) => k.startsWith("retired_serials/"));
    expect(ranges).toHaveLength(1);
    expect(db.read(ranges[0])).toMatchObject({registryKey: "vcs", series: "A", from: 1, to: 3, count: 3, orderId: "O1", companyId: "C1"});

    const cert = db.read(`retirement_certificates/${r.code.replace("-", "")}`);
    expect(cert.recordHash).toBe(chain.sha256(cert.recordJson));
    const rec = JSON.parse(cert.recordJson);
    expect(rec).toMatchObject({
      standard: "Verra (VCS)", project: "Projeto Floresta Viva", vintage: "2022", creditType: "removal",
      creditKind: "nature", correspondingAdjustment: "none", quantity: 3, beneficiary: "Indústria Alfa S.A.",
      purpose: "Compensação 2025",
    });
    expect(JSON.stringify(rec)).not.toMatch(/Carbon Free/); // fornecedor e preço não vão a público
    expect(JSON.stringify(rec)).not.toMatch(/contact|email|phone|Contato/i);

    const ev = db.read(`audit_events/${chain.eventId("C1", 1)}`);
    expect(ev).toMatchObject({type: "offset_retired", actorUid: "ADM", actorRole: "b2y", refId: "O1"});
    expect(JSON.parse(ev.dataJson)).toMatchObject({recordHash: r.recordHash, verificationCode: r.code, quantity: 3});
    const head = db.read("audit_chains/C1");
    expect(chain.verifyChain([ev], {lastSeq: head.lastSeq, lastHash: head.lastHash})).toMatchObject({ok: true});
  });

  test("continua a cadeia existente da empresa sem quebrá-la", async () => {
    const {db, order, retire} = setup();
    order("O1", "C1", 3);
    order("O2", "C1", 2);
    await retire("O1", base());
    await retire("O2", base({serials: "A: 10-11"}));
    const events = [1, 2].map((n) => db.read(`audit_events/${chain.eventId("C1", n)}`));
    const head = db.read("audit_chains/C1");
    expect(head.lastSeq).toBe(2);
    expect(chain.verifyChain(events, {lastSeq: 2, lastHash: head.lastHash})).toMatchObject({ok: true, count: 2});
  });

  test("dupla contagem: faixa já aposentada por OUTRO cliente é recusada e nada é gravado", async () => {
    const {db, order, retire} = setup();
    order("O1", "C1", 3);
    order("O2", "C2", 3);
    await retire("O1", base({serials: "A: 1-3"}));
    const antes = db.docs.size;

    expect(await code(retire("O2", base({serials: "A: 3-5"})))).toBe("already-exists");
    expect(await code(retire("O2", base({serials: "A: 1-3"})))).toBe("already-exists");
    expect(db.docs.size).toBe(antes);
    expect(db.read("audit_chains/C2")).toBeUndefined();
  });

  test("faixas vizinhas, séries diferentes e registros diferentes não colidem", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 3);
    order("O2", "C2", 3);
    order("O3", "C3", 3);
    order("O4", "C4", 3, {quote: {standard: "Gold Standard", project: "Cozinhas Limpas", vintage: "2021"}});
    await retire("O1", base({serials: "A: 1-3"}));
    expect(await code(retire("O2", base({serials: "A: 4-6"})))).toBe("ok");
    expect(await code(retire("O3", base({serials: "B: 1-3"})))).toBe("ok");
    expect(await code(retire("O4", base({serials: "A: 1-3", registry: "Gold Standard Registry"})))).toBe("ok");
  });

  test("outro padrão usa o livro do próprio registro", async () => {
    const {order, retire} = setup();
    const q = {standard: "Outro", project: "X", vintage: "2023"};
    order("O1", "C1", 2, {quote: q});
    order("O2", "C2", 2, {quote: q});
    await retire("O1", base({registry: "Registro Z", serials: "9-10"}));
    expect(await code(retire("O2", base({registry: "Registro Z", serials: "9-10"})))).toBe("already-exists");
    order("O3", "C3", 2, {quote: q});
    expect(await code(retire("O3", base({registry: "Registro W", serials: "9-10"})))).toBe("ok");
  });

  test("a soma das séries precisa cobrir o pedido; a quantidade informada precisa bater", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 12.5);
    expect(await code(retire("O1", base({serials: "A: 1-12"})))).toBe("invalid-argument"); // 12 < 13
    expect(await code(retire("O1", base({serials: "A: 1-13", quantity: 14})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({serials: "A: 1-13", quantity: 13})))).toBe("ok");
  });

  test("exige prova pública: link https ou referência; recusa http", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 3);
    expect(await code(retire("O1", base({retirementUrl: ""})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({retirementUrl: "http://registry.example/1"})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({certificateUrl: "javascript:alert(1)"})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({retirementUrl: "", retirementReference: "Conta 77 / TX 9981"})))).toBe("ok");
  });

  test("beneficiário é obrigatório e nunca vem do nome do contato", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 3);
    expect(await code(retire("O1", base({beneficiary: ""})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({beneficiary: undefined})))).toBe("invalid-argument");
  });

  test("exige tipo do crédito (redução ou remoção) e rejeita valores fora da lista", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 3);
    expect(await code(retire("O1", base({creditType: undefined})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({creditType: "neutro"})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({correspondingAdjustment: "talvez"})))).toBe("invalid-argument");
    expect(await code(retire("O1", base({creditKind: undefined, correspondingAdjustment: undefined})))).toBe("ok");
  });

  test("aceita séries estruturadas no lugar do texto", async () => {
    const {order, retire} = setup();
    order("O1", "C1", 4);
    const r = await retire("O1", base({serials: undefined, serialRanges: [{series: "x", from: 1, to: 2}, {series: "x", from: 5, to: 6}]}));
    expect(r.retirement.quantity).toBe(4);
  });
});

describe("verificação pública", () => {
  async function emitted() {
    const s = setup();
    s.order("O1", "C1", 3);
    const r = await s.retire("O1", base());
    return {...s, r};
  }

  test("código correto confere o registro e a trilha; aceita minúsculas e sem hífen", async () => {
    const {core, r} = await emitted();
    const a = await core.verify(r.code);
    expect(a).toMatchObject({found: true, integrity: {recordOk: true, trailOk: true}, recordHash: r.recordHash});
    expect(a.record).toMatchObject({quantity: 3, standard: "Verra (VCS)"});
    expect((await core.verify(r.code.toLowerCase().replace("-", ""))).found).toBe(true);
  });

  test("a resposta pública não expõe empresa, pedido nem pessoas", async () => {
    const {core, r} = await emitted();
    const out = JSON.stringify(await core.verify(r.code));
    expect(out).not.toMatch(/C1|O1|ADM|orderId|companyId|chainSeq/);
  });

  test("código inexistente ou malformado não revela nada", async () => {
    const {core} = await emitted();
    expect(await core.verify("AAAAA-AAAAA")).toEqual({found: false});
    expect(await core.verify("123")).toEqual({found: false});
    expect(await core.verify(undefined)).toEqual({found: false});
  });

  test("registro adulterado é detectado", async () => {
    const {db, core, r} = await emitted();
    const path = `retirement_certificates/${r.code.replace("-", "")}`;
    const cert = db.read(path);
    db.seed(path, {...cert, recordJson: cert.recordJson.replace('"quantity":3', '"quantity":300')});
    expect((await core.verify(r.code)).integrity.recordOk).toBe(false);
  });

  test("evento da trilha adulterado é detectado", async () => {
    const {db, core, r} = await emitted();
    const path = `audit_events/${chain.eventId("C1", 1)}`;
    const ev = db.read(path);
    db.seed(path, {...ev, dataJson: ev.dataJson.replace(r.recordHash.slice(0, 4), "0000")});
    expect((await core.verify(r.code)).integrity).toMatchObject({recordOk: true, trailOk: false});
  });
});

describe("código de verificação", () => {
  test("é derivado do hash, sem caracteres ambíguos", () => {
    const h = chain.sha256("x");
    expect(makeVerificationCode(h)).toBe(makeVerificationCode(h));
    expect(makeVerificationCode(h)).not.toBe(makeVerificationCode(chain.sha256("y")));
    expect(makeVerificationCode(h)).not.toMatch(/[01IO]/);
  });

  test("beneficiário diferente muda o hash e o código", async () => {
    const a = setup();
    a.order("O1", "C1", 3);
    const b = setup();
    b.order("O1", "C1", 3);
    const ra = await a.retire("O1", base({beneficiary: "Empresa A"}));
    const rb = await b.retire("O1", base({beneficiary: "Empresa B"}));
    expect(ra.recordHash).not.toBe(rb.recordHash);
    expect(ra.code).not.toBe(rb.code);
  });
});

describe("trilha da empresa", () => {
  test("a aposentadoria aparece como ação da Equipe B2Y Carbon, sem nome de pessoa", async () => {
    const {db, order, retire} = setup();
    db.seed("users/C1", {accountType: "PJ", fullName: "Indústria Alfa"});
    db.seed("users/ADM", {fullName: "Fulano Administrador", isAdmin: true});
    order("O1", "C1", 3);
    await retire("O1", base());
    const inv = createInventoryHandlers({
      db, FieldValue: db.FieldValue, Timestamp: TS, FieldPath: {documentId: () => require("./fake_firestore").DOC_ID},
      now: () => Date.UTC(2026, 9, 29, 12), bucket: () => ({}),
    });
    const t = await inv.getAuditTrail({auth: {uid: "C1", token: {}}, data: {year: 2025}});
    const ev = t.events.find((e) => e.type === "offset_retired");
    expect(ev).toMatchObject({actorName: "Equipe B2Y Carbon", actorRoleLabel: "Equipe B2Y Carbon", actorTitle: ""});
    expect(JSON.stringify(t)).not.toContain("Fulano");
    expect(t.integrity).toMatchObject({ok: true});
  });
});
