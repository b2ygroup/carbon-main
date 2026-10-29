"use strict";

const {FakeDB} = require("./fake_firestore");
const {verifyChain} = require("../inventory_chain");
const {classifyNcm, effectiveFactor, publicCatalog} = require("../material_catalog");
const {createAssuranceHandlers} = require("../product_assurance");
const {sanitizeVerification, buildPactFootprints, uuidFrom} = require("../assurance_core");
const {
  createProductHandlers, sanitizeFootprint, computeFootprint, parseNfe, isValidCnpj, massBalance, reconciliation, buildUpstream, buildTriage,
  FACTORS, DISCLAIMER,
} = require("../product_footprint");

const NOW = Date.UTC(2026, 9, 20, 15, 0, 0);
const clock = {t: NOW};
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});

function makeCnpj(base12) {
  const d = base12.split("").map(Number);
  const calc = (arr) => {
    let pos = arr.length - 7;
    let sum = 0;
    for (let i = 0; i < arr.length; i++) {
      sum += arr[i] * pos--;
      if (pos < 2) pos = 9;
    }
    const r = sum % 11;
    return r < 2 ? 0 : 11 - r;
  };
  const d1 = calc(d);
  const d2 = calc([...d, d1]);
  return base12 + d1 + d2;
}

const SUPPLIER = makeCnpj("112223330001"); // a empresa (fornecedor)
const BUYER = makeCnpj("445556660001"); // comprador
const ALU = makeCnpj("778889990001"); // fornecedor de alumínio

let seqKey = 0;
function chaveOf() {
  seqKey += 1;
  return "35" + String(seqKey).padStart(42, "0");
}

function nfeXml({chave, numero = "1001", emit = SUPPLIER, dest = BUYER, destName = "Marca Cosmeticos SA", emitName = "Fabrica de Embalagens SA", items, cStat = "100", fin = "1", dhEmi = "2026-10-15T10:00:00-03:00", doctype = false}) {
  const det = items.map((it, i) => `<det nItem="${i + 1}"><prod><cProd>${it.cod}</cProd><xProd>${it.desc || "Item"}</xProd><NCM>${it.ncm || "76129090"}</NCM><uCom>${it.un || "UN"}</uCom><qCom>${it.qtd}</qCom><vProd>10.00</vProd></prod></det>`).join("");
  return `${doctype ? "<!DOCTYPE foo [<!ENTITY x \"y\">]>" : ""}<?xml version="1.0"?><nfeProc><NFe><infNFe Id="NFe${chave}"><ide><nNF>${numero}</nNF><dhEmi>${dhEmi}</dhEmi><finNFe>${fin}</finNFe></ide><emit><CNPJ>${emit}</CNPJ><xNome>${emitName}</xNome></emit><dest><CNPJ>${dest}</CNPJ><xNome>${destName}</xNome></dest>${det}</infNFe></NFe><protNFe><infProt><chNFe>${chave}</chNFe><cStat>${cStat}</cStat></infProt></protNFe></nfeProc>`;
}

const aerosol = {
  name: "Aerossol alumínio 300 ml", sku: "aer-300", nfeUnit: "UN", unitsPerNfeUnit: 1, lossPct: 10,
  materials: [{name: "Alumínio", kind: "aluminio", massKg: 0.05, recycledPct: 0}],
  energy: {kwhPerUnit: 0.1, gridFactor: 0.03, source: "Fator médio MCTI"}, otherKg: 0.01, otherNote: "Gás natural da estufa",
};

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  let c = 0;
  const codes = ["ABCDEFGH2345", "JKLMNPQR6789", "STUVWXYZ2345", "ABCDEFGH6789"];
  const h = createProductHandlers({
    db, FieldValue: db.FieldValue, now: () => clock.t, randomCode: () => codes[c++ % codes.length], newId: (() => {
      let n = 0;
      return () => `id${++n}`;
    })(),
  });
  db.seed("users/C1", {accountType: "PJ", fullName: "Fabrica de Embalagens SA", tradeName: "Fabrica", cnpj: SUPPLIER});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra", cnpj: makeCnpj("999000110001")});
  db.seed("users/D1", {accountType: "PF", companyId: "C1"});
  return {db, h};
}

async function withProduct(h, over = {}) {
  return h.saveProductFootprint(rq("C1", {...aerosol, ...over}));
}

describe("cálculo da pegada por unidade", () => {
  test("alumínio com fator médio, perda de processo, energia e outros", () => {
    const fp = sanitizeFootprint(aerosol);
    const c = computeFootprint(fp);
    // 0,05 / 0,9 * 14,8 = 0,82222 ; energia 0,003 ; outros 0,01
    expect(c.breakdown.materialsKg).toBeCloseTo(0.8222, 3);
    expect(c.unitKg).toBeCloseTo(0.8222 + 0.003 + 0.01, 3);
    expect(c.quality).toBe("estimado");
    expect(c.verified).toBe(false);
    expect(c.factoryKgPerUnit).toBeCloseTo(0.013, 5);
  });
  test("alumínio 100% reciclado usa o fator indicativo", () => {
    const fp = sanitizeFootprint({...aerosol, lossPct: 0, energy: {}, otherKg: 0, materials: [{name: "Al", kind: "aluminio", massKg: 1, recycledPct: 100}]});
    expect(computeFootprint(fp).unitKg).toBeCloseTo(FACTORS.aluminio_reciclado.kgPerKg, 3);
  });
  test("tudo declarado com fonte vira qualidade 'declarado' (nunca 'verificado')", () => {
    const fp = sanitizeFootprint({
      ...aerosol, energy: {}, otherKg: 0,
      materials: [{name: "Alumínio", kind: "aluminio", massKg: 0.05, declaredFactor: 3.58, declaredSource: "Certificado do fornecedor nº 123"}],
    });
    const c = computeFootprint(fp);
    expect(c.quality).toBe("declarado");
    expect(c.verified).toBe(false);
    expect(c.qualityLabel).toMatch(/sem verificação independente/);
  });
  test("validações: sku, fonte do fator, energia sem fator, outras emissões sem descrição", () => {
    expect(() => sanitizeFootprint({...aerosol, sku: ""})).toThrow(/código do produto/);
    expect(() => sanitizeFootprint({...aerosol, materials: [{name: "Tampa", kind: "outro", massKg: 0.01}]})).toThrow(/fator/);
    expect(() => sanitizeFootprint({...aerosol, materials: [{name: "Tampa", kind: "outro", massKg: 0.01, declaredFactor: 2}]})).toThrow(/fonte/);
    expect(() => sanitizeFootprint({...aerosol, energy: {kwhPerUnit: 1}})).toThrow(/Fator da rede/);
    expect(() => sanitizeFootprint({...aerosol, otherNote: ""})).toThrow(/descreva/);
    expect(() => sanitizeFootprint({...aerosol, materials: []})).toThrow(/pelo menos um material/);
    expect(() => sanitizeFootprint({...aerosol, lossPct: 80})).toThrow(/Perda/);
  });
});

describe("CNPJ e leitura da NF-e", () => {
  test("validador de CNPJ", () => {
    expect(isValidCnpj(SUPPLIER)).toBe(true);
    expect(isValidCnpj("11222333000199")).toBe(false);
    expect(isValidCnpj("11111111111111")).toBe(false);
  });
  test("lê chave, número, partes e itens", () => {
    const ch = chaveOf();
    const n = parseNfe(nfeXml({chave: ch, items: [{cod: "aer-300", qtd: "1000.0000"}]}));
    expect(n.chave).toBe(ch);
    expect(n.numero).toBe("1001");
    expect(n.issuedDay).toBe("2026-10-15");
    expect(n.emitCnpj).toBe(SUPPLIER);
    expect(n.destCnpj).toBe(BUYER);
    expect(n.items[0]).toMatchObject({codigo: "AER-300", qtd: 1000, unidade: "UN"});
  });
  test("rejeita: sem protocolo, devolução, DOCTYPE/entidade, XML qualquer", () => {
    const ch = chaveOf();
    const it = [{cod: "a", qtd: 1}];
    expect(() => parseNfe(nfeXml({chave: ch, items: it, cStat: "110"}))).toThrow(/protocolo/);
    expect(() => parseNfe(nfeXml({chave: ch, items: it, fin: "4"}))).toThrow(/devolução/);
    expect(() => parseNfe(nfeXml({chave: ch, items: it, doctype: true}))).toThrow(/declaração externa/);
    expect(() => parseNfe("<a>" + "x".repeat(200) + "</a>")).toThrow(/NF-e/);
  });
});

describe("importar NF-e de venda", () => {
  test("cria lote por produto, soma linhas repetidas, lista o que não tem ficha e prende na cadeia", async () => {
    const {db, h} = setup();
    await withProduct(h);
    const ch = chaveOf();
    const xml = nfeXml({chave: ch, items: [
      {cod: "AER-300", qtd: "1000"}, {cod: "AER-300", qtd: "500"}, {cod: "FRETE", qtd: "1", desc: "Frete", ncm: "00000000"},
    ]});
    const r = await h.importNfeXml(rq("C1", {xml}));
    expect(r.kind).toBe("venda");
    expect(r.imported).toHaveLength(1);
    expect(r.imported[0].quantity).toBe(1500);
    const unit = r.imported[0].unitKg;
    expect(r.imported[0].totalKg).toBeCloseTo(unit * 1500, 2);
    expect(r.unmatched).toEqual([expect.objectContaining({codigo: "FRETE", reason: "sem_ficha"})]);
    expect(r.buyerName).toBe("Marca Cosmeticos SA");

    const ev = (await db.collection("production_events").where("companyId", "==", "C1").get()).docs.map((d) => d.data());
    const head = (await db.collection("production_chain_heads").doc("C1").get()).data();
    expect(verifyChain(ev.sort((a, b) => a.seq - b.seq), head).ok).toBe(true);
  });
  test("reenviar a mesma nota não duplica", async () => {
    const {db, h} = setup();
    await withProduct(h);
    const xml = nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "10"}]});
    await h.importNfeXml(rq("C1", {xml}));
    const again = await h.importNfeXml(rq("C1", {xml}));
    expect(again.imported).toHaveLength(0);
    expect(again.duplicates).toHaveLength(1);
    expect((await db.collection("production_batches").where("companyId", "==", "C1").get()).size).toBe(1);
  });
  test("cadastrar a ficha depois e reenviar importa só o que faltava", async () => {
    const {db, h} = setup();
    await withProduct(h);
    const xml = nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "10"}, {cod: "TUBO-1", qtd: "5"}]});
    const first = await h.importNfeXml(rq("C1", {xml}));
    expect(first.unmatched).toHaveLength(1);
    await h.saveProductFootprint(rq("C1", {...aerosol, name: "Tubo", sku: "tubo-1"}));
    const second = await h.importNfeXml(rq("C1", {xml}));
    expect(second.imported.map((x) => x.productName)).toEqual(["Tubo"]);
    expect(second.duplicates).toHaveLength(1);
    expect((await db.collection("production_batches").where("companyId", "==", "C1").get()).size).toBe(2);
  });
  test("unidade da nota convertida (MIL = 1000 unidades) e unidade diferente é recusada", async () => {
    const {h} = setup();
    await withProduct(h, {nfeUnit: "MIL", unitsPerNfeUnit: 1000});
    const ok = await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "2", un: "MIL"}]})}));
    expect(ok.imported[0].quantity).toBe(2000);
    const wrong = await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "2", un: "UN"}]})}));
    expect(wrong.unmatched[0].reason).toBe("unidade_diferente");
  });
  test("segurança: nota de outra empresa, venda a pessoa física, sem CNPJ cadastrado, não-PJ", async () => {
    const {db, h} = setup();
    await withProduct(h);
    const other = nfeXml({chave: chaveOf(), emit: makeCnpj("999000110001"), items: [{cod: "AER-300", qtd: 1}]});
    await expect(h.importNfeXml(rq("C1", {xml: other}))).rejects.toThrow(/não pertence à sua empresa/);
    const noCnpj = nfeXml({chave: chaveOf(), dest: "00000000000000", items: [{cod: "AER-300", qtd: 1}]});
    await expect(h.importNfeXml(rq("C1", {xml: noCnpj}))).rejects.toThrow(/pessoa física|sem CNPJ/);
    db.seed("users/C3", {accountType: "PJ", fullName: "Sem CNPJ"});
    await expect(h.importNfeXml(rq("C3", {xml: other}))).rejects.toThrow(/CNPJ da sua empresa/);
    await expect(h.importNfeXml(rq("D1", {xml: other}))).rejects.toThrow(/empresa/);
    await expect(h.importNfeXml(rq(null, {xml: other}))).rejects.toThrow(/logado/);
  });
  test("data futura é recusada", async () => {
    const {h} = setup();
    await withProduct(h);
    const xml = nfeXml({chave: chaveOf(), dhEmi: "2026-12-01T10:00:00-03:00", items: [{cod: "AER-300", qtd: 1}]});
    await expect(h.importNfeXml(rq("C1", {xml}))).rejects.toThrow(/futura/);
  });
});

describe("NF-e de compra e balanço de massa", () => {
  test("qualquer material entra pela NCM; tonelada vira kg; serviço é ignorado; duplicata não repete", async () => {
    const {db, h} = setup();
    const ch = chaveOf();
    const xml = nfeXml({
      chave: ch, emit: ALU, dest: SUPPLIER, emitName: "Fundicao Aluminio SA", items: [
        {cod: "BOB", ncm: "76061200", un: "KG", qtd: "2000", desc: "Bobina"},
        {cod: "LING", ncm: "76011000", un: "T", qtd: "1.5", desc: "Lingote"},
        {cod: "TINTA", ncm: "32081010", un: "KG", qtd: "100", desc: "Tinta"},
        {cod: "OLEO", ncm: "27101932", un: "L", qtd: "50", desc: "Diesel"},
        {cod: "FRETE", ncm: "00000000", un: "UN", qtd: "1", desc: "Frete"},
      ],
    });
    const r = await h.importNfeXml(rq("C1", {xml}));
    expect(r.kind).toBe("compra");
    expect(r.imported.map((x) => x.category)).toEqual(["aluminio", "aluminio", "quimicos_tintas", "combustiveis"]);
    expect(r.totalKg).toBe(3600);
    expect(r.imported.find((x) => x.category === "quimicos_tintas").note).toBe("sem_fator");
    expect(r.imported.find((x) => x.category === "combustiveis").note).toBe("combustivel");
    expect(r.imported.find((x) => x.category === "aluminio").note).toBe(null);
    expect(r.ignored).toEqual([expect.objectContaining({reason: "servico"})]);
    const again = await h.importNfeXml(rq("C1", {xml}));
    expect(again.imported).toHaveLength(0);
    expect(again.duplicates).toHaveLength(4);
    expect((await db.collection("material_purchases").where("companyId", "==", "C1").get()).size).toBe(4);
    const ev = (await db.collection("production_events").where("companyId", "==", "C1").get()).docs.map((d) => d.data()).sort((a, b) => a.seq - b.seq);
    expect(verifyChain(ev, (await db.collection("production_chain_heads").doc("C1").get()).data()).ok).toBe(true);
  });
  test("massBalance: coerente, sobra, excede, incompleto", () => {
    const b = (q) => ({status: "active", issuedDay: "2026-05-01", quantity: q, lossPct: 0, materials: [{kind: "aluminio", massKg: 1}]});
    const p = (kg) => [{issuedDay: "2026-05-01", kg, category: "aluminio"}];
    expect(massBalance(2026, p(1000), [b(950)]).status).toBe("coerente");
    expect(massBalance(2026, p(1000), [b(500)]).status).toBe("sobra");
    expect(massBalance(2026, p(1000), [b(1500)]).status).toBe("excede");
    expect(massBalance(2026, p(1000), []).status).toBe("incompleto");
    expect(massBalance(2026, [], []).status).toBe("sem_dados");
    expect(massBalance(2026, p(1000), [b(950)]).note).toMatch(/não como prova/);
  });
  test("reconciliation com o inventário da fábrica", () => {
    const batch = (q) => ({status: "active", issuedDay: "2026-03-01", quantity: q, factoryKgPerUnit: 0.013});
    expect(reconciliation(2026, [batch(1e6)], 0).status).toBe("sem_inventario");
    expect(reconciliation(2026, [batch(1e6)], 40).status).toBe("plausivel"); // 13 t / 40 t = 32,5%
    expect(reconciliation(2026, [batch(1e6)], 200).status).toBe("parcial");
    expect(reconciliation(2026, [batch(1e6)], 5).status).toBe("excede");
  });
});

describe("hub", () => {
  test("totais, notas, balanço e conferência no mesmo retorno", async () => {
    const {db, h} = setup();
    await withProduct(h);
    db.seed("emission_declarations/e1", {companyId: "C1", year: 2026, scope: 1, tco2e: 30});
    db.seed("emission_declarations/e2", {companyId: "C1", year: 2026, scope: 2, tco2e: 10});
    db.seed("emission_declarations/e3", {companyId: "C1", year: 2026, scope: 3, tco2e: 999});
    await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), emit: ALU, dest: SUPPLIER, items: [{cod: "B", ncm: "76061200", un: "KG", qtd: "1000"}]})}));
    await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "1000000"}]})}));
    const hub = await h.getProductHub(rq("C1", {}));
    expect(hub.year).toBe(2026);
    expect(hub.companyCnpjOk).toBe(true);
    expect(hub.products).toHaveLength(1);
    expect(hub.invoices).toHaveLength(1);
    expect(hub.summary.units).toBe(1000000);
    expect(hub.summary.byBuyer[0].buyerName).toBe("Marca Cosmeticos SA");
    expect(hub.massBalance.purchasedKg).toBe(1000);
    expect(hub.massBalance.soldKg).toBeGreaterThan(50000);
    expect(hub.massBalance.status).toBe("excede");
    expect(hub.reconciliation.declaredScope12T).toBe(40);
    expect(hub.reconciliation.status).toBe("plausivel");
    expect(hub.disclaimer).toBe(DISCLAIMER);
    expect(hub.factors.status).toBe("em validação");
  });
  test("empresa só enxerga os próprios dados", async () => {
    const {h} = setup();
    await withProduct(h);
    await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "10"}]})}));
    const other = await h.getProductHub(rq("C2", {}));
    expect(other.products).toHaveLength(0);
    expect(other.invoices).toHaveLength(0);
  });
  test("código de produto repetido e edição criam nova versão sem mexer em lotes antigos", async () => {
    const {db, h} = setup();
    const p = await withProduct(h);
    await expect(h.saveProductFootprint(rq("C1", {...aerosol, name: "Outro"}))).rejects.toThrow(/Já existe/);
    const xml = nfeXml({chave: chaveOf(), items: [{cod: "AER-300", qtd: "100"}]});
    const r = await h.importNfeXml(rq("C1", {xml}));
    const old = r.imported[0].unitKg;
    const upd = await h.saveProductFootprint(rq("C1", {...aerosol, id: p.id, materials: [{name: "Alumínio", kind: "aluminio", massKg: 0.04, recycledPct: 50}]}));
    expect(upd.version).toBe(2);
    expect(upd.unitKg).toBeLessThan(old);
    const b = (await db.collection("production_batches").doc(r.imported[0].batchId).get()).data();
    expect(b.unitKg).toBe(old);
    expect(b.productVersion).toBe(1);
    await expect(h.saveProductFootprint(rq("C2", {...aerosol, id: p.id, sku: "zz"}))).rejects.toThrow(/não encontrado/);
  });
});

describe("declaração verificável", () => {
  async function prepared() {
    const s = setup();
    await withProduct(s.h);
    const chave = chaveOf();
    const imp = await s.h.importNfeXml(rq("C1", {xml: nfeXml({chave, items: [{cod: "AER-300", qtd: "1000"}]})}));
    return {...s, chave, imp};
  }
  test("emite código, reutiliza e o comprador verifica sem login", async () => {
    const {h, chave, imp} = await prepared();
    const d = await h.createDeclaration(rq("C1", {chave}));
    expect(d.code).toBe("B2Y-ABCD-EFGH-2345");
    expect(d.declaration.totalKg).toBe(imp.totalKg);
    expect(d.declaration.disclaimer).toBe(DISCLAIMER);
    expect(d.declaration.items[0].qualityLabel).toMatch(/fator médio/);
    expect(JSON.stringify(d.declaration)).not.toMatch(/C1/);
    const again = await h.createDeclaration(rq("C1", {chave}));
    expect(again.reused).toBe(true);
    expect(again.code).toBe(d.code);

    const v = await h.verifyDeclarationCore("b2y-abcd-efgh-2345");
    expect(v.status).toBe(200);
    expect(v.body.integrity.ok).toBe(true);
    expect(v.body.declaration.buyerName).toBe("Marca Cosmeticos SA");
    expect(v.body.declaration.supplierCnpj).toBe(SUPPLIER);
  });
  test("composição só aparece se o fornecedor autorizou", async () => {
    const hidden = await prepared();
    const d1 = await hidden.h.createDeclaration(rq("C1", {chave: hidden.chave}));
    expect(d1.declaration.items[0].composition).toBeUndefined();
    expect(d1.declaration.items[0].breakdown.materialsKg).toBeGreaterThan(0);

    const s = setup();
    await withProduct(s.h, {shareComposition: true});
    const chave = chaveOf();
    await s.h.importNfeXml(rq("C1", {xml: nfeXml({chave, items: [{cod: "AER-300", qtd: "10"}]})}));
    const d2 = await s.h.createDeclaration(rq("C1", {chave}));
    expect(d2.declaration.items[0].composition[0].name).toBe("Alumínio");
  });
  test("adulteração do histórico é detectada pelo comprador", async () => {
    const {db, h, chave} = await prepared();
    const d = await h.createDeclaration(rq("C1", {chave}));
    const evs = await db.collection("production_events").where("companyId", "==", "C1").get();
    const ev = evs.docs[0];
    const data = ev.data();
    await ev.ref.update({dataJson: data.dataJson.replace('"quantity":1000', '"quantity":10')});
    const v = await h.verifyDeclarationCore(d.code);
    expect(v.body.integrity.ok).toBe(false);
    expect(v.body.integrity.chainOk).toBe(false);
    expect(v.body.message).toMatch(/não confere/);
  });
  test("lote alterado depois de declarado não passa", async () => {
    const {db, h, chave, imp} = await prepared();
    const d = await h.createDeclaration(rq("C1", {chave}));
    await db.collection("production_batches").doc(imp.imported[0].batchId).update({status: "voided"});
    const v = await h.verifyDeclarationCore(d.code);
    expect(v.body.integrity.ok).toBe(false);
  });
  test("revogar e anular nota invalidam o código; código inexistente é 404", async () => {
    const {h, chave} = await prepared();
    const d = await h.createDeclaration(rq("C1", {chave}));
    await h.revokeDeclaration(rq("C1", {code: d.code}));
    const v = await h.verifyDeclarationCore(d.code);
    expect(v.body.status).toBe("revoked");
    expect(v.body.message).toMatch(/revogada/);

    const s = await prepared();
    const d2 = await s.h.createDeclaration(rq("C1", {chave: s.chave}));
    await s.h.voidInvoice(rq("C1", {chave: s.chave, reason: "Nota cancelada"}));
    expect((await s.h.verifyDeclarationCore(d2.code)).body.status).toBe("revoked");
    await expect(s.h.createDeclaration(rq("C1", {chave: s.chave}))).rejects.toThrow(/sem lotes ativos/);
    expect((await s.h.verifyDeclarationCore("B2Y-ZZZZ-ZZZZ-ZZZZ")).status).toBe(404);
    expect((await s.h.verifyDeclarationCore("x")).status).toBe(404);
  });
  test("nova ficha na mesma nota gera nova versão do código e revoga a anterior", async () => {
    const {h, chave} = await prepared();
    const d1 = await h.createDeclaration(rq("C1", {chave}));
    await h.saveProductFootprint(rq("C1", {...aerosol, name: "Tampa", sku: "tampa-1"}));
    // reimporta a mesma nota agora com um item a mais
    const xml = nfeXml({chave, items: [{cod: "AER-300", qtd: "1000"}, {cod: "TAMPA-1", qtd: "1000"}]});
    await h.importNfeXml(rq("C1", {xml}));
    const d2 = await h.createDeclaration(rq("C1", {chave}));
    expect(d2.replaced).toBe(true);
    expect(d2.code).not.toBe(d1.code);
    expect(d2.declaration.items).toHaveLength(2);
    expect((await h.verifyDeclarationCore(d1.code)).body.status).toBe("revoked");
    expect((await h.verifyDeclarationCore(d2.code)).body.integrity.ok).toBe(true);
  });
  test("outra empresa não declara nem anula lote alheio", async () => {
    const {h, chave} = await prepared();
    await expect(h.createDeclaration(rq("C2", {chave}))).rejects.toThrow(/sem lotes ativos/);
    await expect(h.voidInvoice(rq("C2", {chave, reason: "teste de fraude"}))).rejects.toThrow(/Nenhum lote ativo/);
    await expect(h.revokeDeclaration(rq("C2", {code: "B2Y-ABCD-EFGH-2345"}))).rejects.toThrow(/não encontrada/);
  });
});

describe("catálogo de materiais e emissão a montante", () => {
  test("classifica por capítulo da NCM; vazio/zerado é serviço", () => {
    expect(classifyNcm("76061200")).toBe("aluminio");
    expect(classifyNcm("7210")).toBe("aco_ferro");
    expect(classifyNcm("39011000")).toBe("plasticos_borracha");
    expect(classifyNcm("48025610")).toBe("papel_papelao");
    expect(classifyNcm("27101932")).toBe("combustiveis");
    expect(classifyNcm("99999999")).toBe("outros");
    expect(classifyNcm("00000000")).toBeNull();
    expect(classifyNcm("")).toBeNull();
  });
  test("só o alumínio tem fator padrão verificado; os demais exigem fator da empresa com fonte", () => {
    expect(effectiveFactor("aluminio", {}).kgPerKg).toBe(14.8);
    expect(effectiveFactor("aco_ferro", {})).toBeNull();
    expect(effectiveFactor("aco_ferro", {aco_ferro: {kgPerKg: 2, source: "x"}})).toMatchObject({kgPerKg: 2, origin: "empresa"});
    expect(effectiveFactor("aluminio", {aluminio: {kgPerKg: 3.58, source: "cert"}})).toMatchObject({kgPerKg: 3.58, origin: "empresa"});
    const cat = publicCatalog();
    expect(cat.filter((c) => c.defaultFactor).map((c) => c.id)).toEqual(["aluminio"]);
  });
  const P = (category, kg, extra = {}) => ({issuedDay: "2026-04-01", category, kg, ...extra});
  test("buildUpstream: calcula onde há fator, marca o que falta e não mistura combustível", () => {
    const up = buildUpstream(2026, [
      P("aluminio", 1000), P("plasticos_borracha", 500), P("papel_papelao", 200), P("combustiveis", 100), P("quimicos_tintas", 100),
      P("aco_ferro", null), {issuedDay: "2025-01-01", category: "aluminio", kg: 9999},
    ], {plasticos_borracha: {kgPerKg: 2, source: "Ficha do fornecedor"}});
    const by = Object.fromEntries(up.categories.map((c) => [c.id, c]));
    expect(by.aluminio.emissionKg).toBe(14800);
    expect(by.plasticos_borracha.emissionKg).toBe(1000);
    expect(by.plasticos_borracha.factor.origin).toBe("empresa");
    expect(by.papel_papelao.status).toBe("calculado");
    expect(by.papel_papelao.factor).toMatchObject({origin: "biblioteca", chosen: false, license: "Open Government Licence v3.0"});
    expect(by.papel_papelao.emissionKg).toBe(257.4); // 200 kg x 1,28701682
    expect(by.quimicos_tintas.status).toBe("sem_fator");
    expect(by.combustiveis.status).toBe("inventario");
    expect(by.aco_ferro.noMassItems).toBe(1);
    expect(up.emissionKg).toBe(16057.4);
    expect(up.totalKg).toBe(1800); // 1000 + 500 + 200 + 100 (sem combustível e sem item sem massa)
    expect(up.coveragePct).toBeCloseTo((1700 / 1800) * 100, 1);
    expect(up.noMassItems).toBe(1);
  });
  test("buildTriage: separa reduzir, dados, compensar e remoção; sequestro nunca vem da nota", () => {
    const up = buildUpstream(2026, [P("aluminio", 1000), P("papel_papelao", 200), P("combustiveis", 10), P("aco_ferro", 50)], {});
    const t = buildTriage({upstream: up, scope12T: 5, offsetsT: 4, hasSales: true});
    const ids = t.actions.map((a) => a.id);
    expect(ids).toEqual(expect.arrayContaining(["reduzir_top", "dados_fator", "referencia_internacional", "biogenico", "combustivel", "compensar", "remocao", "declaracao"]));
    expect(t.grossT).toBeCloseTo(14.8 + 0.2574 + 5, 2);
    expect(t.residualT).toBeCloseTo(14.8 + 0.2574 + 5 - 4, 2);
    expect(ids).not.toContain("sbce");
    const remocao = t.actions.find((a) => a.id === "remocao").text;
    expect(remocao).toMatch(/Nota fiscal não gera remoção/);
    expect(JSON.stringify(t)).not.toMatch(/garant|crédito automático/i);
    const big = buildTriage({upstream: {emissionKg: 12000000, categories: [], noMassItems: 0}, scope12T: 0, offsetsT: 0, hasSales: false});
    expect(big.actions.map((a) => a.id)).toContain("sbce");
  });
  test("compensação já feita abate o residual e não fica negativo", () => {
    const up = buildUpstream(2026, [P("aluminio", 100)], {});
    const t = buildTriage({upstream: up, scope12T: 0, offsetsT: 50, hasSales: false});
    expect(t.residualT).toBe(0);
    expect(t.actions.map((a) => a.id)).not.toContain("compensar");
  });
  test("saveMaterialFactor exige fonte, aceita remoção e recusa categoria inválida/combustível", async () => {
    const {h} = setup();
    await expect(h.saveMaterialFactor(rq("C1", {category: "aco_ferro", kgPerKg: 2}))).rejects.toThrow(/fonte/);
    await expect(h.saveMaterialFactor(rq("C1", {category: "nada", kgPerKg: 2, source: "abc"}))).rejects.toThrow(/inválida/);
    await expect(h.saveMaterialFactor(rq("C1", {category: "combustiveis", kgPerKg: 2, source: "abc"}))).rejects.toThrow(/inválida/);
    await expect(h.saveMaterialFactor(rq("C1", {category: "aco_ferro", kgPerKg: -1, source: "abc"}))).rejects.toThrow(/Fator/);
    const ok = await h.saveMaterialFactor(rq("C1", {category: "aco_ferro", kgPerKg: 2, source: "Certificado da usina nº 9"}));
    expect(ok.factors.aco_ferro.kgPerKg).toBe(2);
    const hub = await h.getProductHub(rq("C1", {}));
    expect(hub.companyFactors.aco_ferro.source).toMatch(/Certificado/);
    const removed = await h.saveMaterialFactor(rq("C1", {category: "aco_ferro", kgPerKg: null}));
    expect(removed.factors.aco_ferro).toBeUndefined();
    await expect(h.saveMaterialFactor(rq("D1", {category: "aco_ferro", kgPerKg: 2, source: "abc"}))).rejects.toThrow(/empresa/);
  });
});

describe("caso completo: fabricante de embalagens (ponta a ponta)", () => {
  test("compra de vários materiais → ficha → venda → hub → declaração → verificação → compensação abate", async () => {
    const {db, h} = setup();
    db.seed("emission_declarations/e1", {companyId: "C1", year: 2026, scope: 1, tco2e: 1.5});
    db.seed("emission_declarations/e2", {companyId: "C1", year: 2026, scope: 2, tco2e: 0.5});
    db.seed("carbon_offsets/o1", {userId: "C1", offsetAmountKg: 1000, createdAt: new Date(NOW - 86400000)});
    db.seed("carbon_offsets/o2", {companyId: "C1", offsetAmountKg: 500, createdAt: new Date(NOW - 86400000)});
    db.seed("carbon_offsets/o3", {userId: "C1", offsetAmountKg: 99999, createdAt: new Date(Date.UTC(2025, 5, 1))});
    await h.saveMaterialFactor(rq("C1", {category: "plasticos_borracha", kgPerKg: 2.1, source: "Ficha do fornecedor da resina"}));

    // 1) entrada de matéria-prima (aluminio + resina + papelão + verniz)
    await h.importNfeXml(rq("C1", {xml: nfeXml({chave: chaveOf(), emit: ALU, dest: SUPPLIER, items: [
      {cod: "BOB", ncm: "76061200", un: "KG", qtd: "6000"},
      {cod: "PP", ncm: "39021000", un: "KG", qtd: "800"},
      {cod: "CX", ncm: "48191000", un: "KG", qtd: "300"},
      {cod: "VERN", ncm: "32089019", un: "KG", qtd: "120"},
    ]})}));

    // 2) ficha e 3) venda de 100 mil unidades
    await withProduct(h);
    const chave = chaveOf();
    const sale = await h.importNfeXml(rq("C1", {xml: nfeXml({chave, items: [{cod: "AER-300", qtd: "100000"}]})}));
    expect(sale.imported[0].quantity).toBe(100000);

    // 4) hub: a montante, balanço, triagem
    const hub = await h.getProductHub(rq("C1", {}));
    const up = Object.fromEntries(hub.upstream.categories.map((c) => [c.id, c]));
    expect(up.aluminio.emissionKg).toBe(88800);
    expect(up.plasticos_borracha.emissionKg).toBe(1680);
    expect(up.papel_papelao.status).toBe("calculado");
    expect(up.papel_papelao.emissionKg).toBe(386.1);
    expect(up.quimicos_tintas.status).toBe("sem_fator");
    expect(hub.upstream.emissionKg).toBe(90866.1);
    expect(hub.massBalance.purchasedKg).toBe(6000);
    expect(hub.massBalance.soldKg).toBeGreaterThan(5000); // 100 mil x 0,05 kg / 0,9 = 5555,6
    expect(hub.massBalance.status).toBe("coerente");
    expect(hub.triage.offsetsT).toBe(1.5);
    expect(hub.triage.factoryT).toBe(2);
    expect(hub.triage.grossT).toBeCloseTo(90.8661 + 2, 2);
    expect(hub.triage.residualT).toBeCloseTo(90.8661 + 2 - 1.5, 2);
    const ids = hub.triage.actions.map((a) => a.id);
    expect(ids).toEqual(expect.arrayContaining(["reduzir_top", "dados_fator", "referencia_internacional", "biogenico", "compensar", "remocao", "declaracao"]));
    expect(hub.libraries[0]).toMatchObject({license: "Open Government Licence v3.0"});
    expect(hub.catalog.length).toBeGreaterThan(10);

    // 5) declaração e verificação pelo comprador
    const d = await h.createDeclaration(rq("C1", {chave}));
    const v = await h.verifyDeclarationCore(d.code);
    expect(v.body.integrity.ok).toBe(true);
    expect(v.body.declaration.totalKg).toBeCloseTo(sale.totalKg, 2);
  });
});

describe("verificação independente registrada e exportação PACT", () => {
  const goodVerification = (code, over = {}) => ({
    code, verifierName: "Verificadora Exemplo Ltda", accreditationBody: "Cgcre/Inmetro", accreditationRef: "OVV-0000 (exemplo)",
    standard: "ISO 14064-3", level: "limitada", coverage: "produto", reportId: "REL-2026-001", reportDate: "2026-10-18",
    reportSha256: "a".repeat(64), scopeNote: "Escopo de teste", ...over,
  });

  async function declared() {
    const ctx = setup();
    ctx.db.seed("users/ADM", {accountType: "PF", isAdmin: true});
    await withProduct(ctx.h);
    const chave = chaveOf();
    await ctx.h.importNfeXml(rq("C1", {xml: nfeXml({chave, items: [{cod: "AER-300", qtd: "1000"}]})}));
    const d = await ctx.h.createDeclaration(rq("C1", {chave}));
    const a = createAssuranceHandlers({db: ctx.db, now: () => clock.t});
    return {...ctx, a, code: d.code, id: d.code.replace(/[^A-Z0-9]/g, "").slice(3)};
  }

  test("sem verificação: a página pública diz isso e traz o hash do conteúdo", async () => {
    const {h, code} = await declared();
    const v = await h.verifyDeclarationCore(code);
    expect(v.body.declaration.verification).toBeNull();
    expect(v.body.declaration.declarationHash).toMatch(/^[0-9a-f]{64}$/);
    expect(v.body.declaration.disclaimer).toMatch(/não foi verificada por terceiro independente/);
  });

  test("só administrador registra; empresa, visitante e outro usuário são recusados", async () => {
    const {a, code} = await declared();
    await expect(a.registerVerification(rq(null, goodVerification(code)))).rejects.toMatchObject({code: "unauthenticated"});
    await expect(a.registerVerification(rq("C1", goodVerification(code)))).rejects.toMatchObject({code: "permission-denied"});
    await expect(a.registerVerification(rq("D1", goodVerification(code)))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("registro válido aparece para o comprador, amarrado ao hash, sem expor quem registrou", async () => {
    const {a, h, code} = await declared();
    await a.registerVerification(rq("ADM", goodVerification(code)));
    const v = await h.verifyDeclarationCore(code);
    const ver = v.body.declaration.verification;
    expect(ver).toMatchObject({verifierName: "Verificadora Exemplo Ltda", standard: "ISO 14064-3", levelLabel: "Asseguração limitada", matchesDeclaration: true});
    expect(v.body.declaration.disclaimer).toMatch(/verificador independente/);
    expect(v.body.declaration.disclaimer).not.toMatch(/não foi verificada por terceiro independente/);
    expect(JSON.stringify(v.body)).not.toMatch(/ADM/);
    expect(v.body.integrity.ok).toBe(true);
  });

  test("se o conteúdo da declaração mudar depois, a verificação deixa de bater", async () => {
    const {a, h, db, code, id} = await declared();
    await a.registerVerification(rq("ADM", goodVerification(code)));
    await db.collection("product_declarations").doc(id).update({totalKg: 1});
    const v = await h.verifyDeclarationCore(code);
    expect(v.body.declaration.verification.matchesDeclaration).toBe(false);
  });

  test("validações do registro: norma, nível, data futura, hash, campos curtos, declaração revogada", async () => {
    const {a, h, code} = await declared();
    const go = (over) => a.registerVerification(rq("ADM", goodVerification(code, over)));
    await expect(go({standard: "Minha norma"})).rejects.toThrow(/Norma/);
    await expect(go({level: "total"})).rejects.toThrow(/Nível/);
    await expect(go({reportDate: "2099-01-01"})).rejects.toThrow(/futura/);
    await expect(go({reportDate: "18/10/2026"})).rejects.toThrow(/Data/);
    await expect(go({reportSha256: "xyz"})).rejects.toThrow(/hash/);
    await expect(go({verifierName: "ab"})).rejects.toThrow(/verificador/);
    await expect(go({accreditationRef: ""})).rejects.toThrow(/acreditação/);
    await expect(a.registerVerification(rq("ADM", goodVerification("B2Y-ZZZZ-ZZZZ-ZZZZ")))).rejects.toMatchObject({code: "not-found"});
    await h.revokeDeclaration(rq("C1", {code}));
    await expect(go({})).rejects.toMatchObject({code: "failed-precondition"});
  });

  test("revogar a verificação exige administrador e motivo", async () => {
    const {a, h, code} = await declared();
    await a.registerVerification(rq("ADM", goodVerification(code)));
    await expect(a.revokeVerification(rq("C1", {code, reason: "x1x"}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(a.revokeVerification(rq("ADM", {code, reason: ""}))).rejects.toThrow(/motivo/);
    await a.revokeVerification(rq("ADM", {code, reason: "Relatório substituído"}));
    expect((await h.verifyDeclarationCore(code)).body.declaration.verification).toBeNull();
  });

  test("histórico de registros fica guardado para auditoria", async () => {
    const {a, db, code} = await declared();
    await a.registerVerification(rq("ADM", goodVerification(code)));
    clock.t += 1000;
    await a.registerVerification(rq("ADM", goodVerification(code, {reportId: "REL-2026-002"})));
    const logs = (await db.collection("declaration_verifications").get()).docs.map((d) => d.data());
    expect(logs).toHaveLength(2);
    expect(logs.every((l) => l.by === "ADM")).toBe(true);
  });

  test("exportação PACT (rascunho): por kg, só a dona, com avisos do que falta", async () => {
    const {a, code} = await declared();
    const out = await a.exportPactFootprint(rq("C1", {code}));
    expect(out.footprints).toHaveLength(1);
    const fp = out.footprints[0];
    expect(fp.pcf.declaredUnit).toBe("kilogram");
    expect(fp.id).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
    expect(Number(fp.pcf.pCfExcludingBiogenic)).toBeCloseTo(fp.b2yReference.unitKgCO2ePerPiece / 0.05, 3);
    expect(fp.companyIds[0]).toBe(`urn:br:cnpj:${SUPPLIER}`);
    expect(fp.pcf.assurance).toBeUndefined();
    expect(out.conformance.status).toBe("parcial");
    expect(out.conformance.missing).toContain("biogenicCarbonContent");
    expect(fp.comment).toMatch(/RASCUNHO/);
    await expect(a.exportPactFootprint(rq("C2", {code}))).rejects.toMatchObject({code: "not-found"});
    await expect(a.exportPactFootprint(rq(null, {code}))).rejects.toMatchObject({code: "unauthenticated"});
  });

  test("com verificação registrada, o PACT leva o bloco de asseguração", async () => {
    const {a, code} = await declared();
    await a.registerVerification(rq("ADM", goodVerification(code, {level: "razoavel", coverage: "sistema_de_calculo"})));
    const fp = (await a.exportPactFootprint(rq("C1", {code}))).footprints[0];
    expect(fp.pcf.assurance).toMatchObject({assurance: true, level: "reasonable", coverage: "PCF system", providerName: "Verificadora Exemplo Ltda", standardName: "ISO 14064-3"});
  });

  test("identificador PACT é estável e a sanitização rejeita entrada vazia", () => {
    expect(uuidFrom("a")).toBe(uuidFrom("a"));
    expect(uuidFrom("a")).not.toBe(uuidFrom("b"));
    expect(() => sanitizeVerification({}, "2026-10-20")).toThrow();
    expect(buildPactFootprints({code: "X", decl: {items: [{productName: "p", batchId: "nao"}], issuedAtIso: "2026-10-20T00:00:00Z"}, batches: [], referencePeriod: {start: "a", end: "b"}}).skipped).toHaveLength(1);
  });
});

describe("biblioteca de fatores com licença", () => {
  const lib = require("../factor_library");
  const {CATEGORIES} = require("../material_catalog");

  test("integridade: valores positivos, categorias existentes, no máximo um padrão por categoria, fonte com licença", () => {
    const ids = new Set(CATEGORIES.map((c) => c.id));
    const defaults = {};
    for (const l of lib.LIBRARIES) {
      expect(l.source.license).toBe("Open Government Licence v3.0");
      expect(l.source.licenseUrl).toMatch(/^https:\/\/www\.nationalarchives\.gov\.uk\//);
      expect(l.source.attribution).toMatch(/Open Government Licence/);
      expect(l.file.sha256).toMatch(/^[0-9a-f]{64}$/);
      for (const e of l.entries) {
        expect(ids.has(e.categoryId)).toBe(true);
        expect(e.primaryKgPerKg).toBeGreaterThan(0);
        expect(Number.isInteger(e.row) && e.row > 0).toBe(true);
        if (e.closedLoopKgPerKg !== null) expect(e.closedLoopKgPerKg).toBeGreaterThanOrEqual(0);
        if (e.isCategoryDefault) defaults[e.categoryId] = (defaults[e.categoryId] || 0) + 1;
      }
    }
    expect(Object.values(defaults).every((n) => n === 1)).toBe(true);
    expect(Object.keys(defaults).sort()).toEqual(["madeira_cortica", "papel_papelao", "plasticos_borracha", "vidro"]);
  });

  test("os números batem com o arquivo oficial (kg CO₂e por tonelada ÷ 1000)", () => {
    const v = (id) => lib.entry(id).primaryKgPerKg;
    expect(v("desnz26_plasticos_media")).toBeCloseTo(3.1705068, 6);
    expect(v("desnz26_pp")).toBeCloseTo(2.57525292, 6);
    expect(v("desnz26_papel_misto")).toBeCloseTo(1.28701682, 6);
    expect(v("desnz26_vidro")).toBeCloseTo(1.40276667, 6);
    expect(v("desnz26_madeira")).toBeCloseTo(0.26950416, 6);
    expect(v("desnz26_aco_latas")).toBeCloseTo(2.86158251, 6);
    expect(v("desnz26_aluminio_latas")).toBeCloseTo(9.11358251, 6);
    expect(lib.entry("desnz26_vidro").closedLoopKgPerKg).toBeCloseTo(0.82318954, 6);
  });

  test("prioridade: empresa > padrão público (alumínio IAI) > biblioteca > nada", () => {
    expect(effectiveFactor("aluminio", {})).toMatchObject({kgPerKg: 14.8, origin: "padrao"});
    expect(effectiveFactor("vidro", {})).toMatchObject({origin: "biblioteca", chosen: false, entryId: "desnz26_vidro"});
    expect(effectiveFactor("aco_ferro", {})).toBeNull();
    expect(effectiveFactor("vidro", {vidro: {kgPerKg: 1, source: "Certificado do fornecedor"}})).toMatchObject({kgPerKg: 1, origin: "empresa"});
    expect(effectiveFactor("aco_ferro", {aco_ferro: {kgPerKg: 2.86158, source: "x", libraryId: "desnz26_aco_latas"}})).toMatchObject({origin: "biblioteca", chosen: true});
  });

  test("catálogo público traz as referências por categoria e a atribuição da fonte", () => {
    const cat = publicCatalog();
    expect(cat.find((c) => c.id === "plasticos_borracha").library.length).toBeGreaterThan(5);
    expect(cat.find((c) => c.id === "combustiveis").library).toEqual([]);
    expect(cat.find((c) => c.id === "plasticos_borracha").library.filter((e) => e.isDefault)).toHaveLength(1);
  });

  test("empresa escolhe uma referência: o servidor define valor e fonte, não o cliente", async () => {
    const {h} = setup();
    const r = await h.saveMaterialFactor(rq("C1", {category: "plasticos_borracha", libraryId: "desnz26_pp", kgPerKg: 999, source: "inventado"}));
    expect(r.factors.plasticos_borracha.kgPerKg).toBeCloseTo(2.57525, 5);
    expect(r.factors.plasticos_borracha.source).toMatch(/Open Government Licence v3\.0/);
    expect(r.factors.plasticos_borracha.source).not.toMatch(/inventado/);
    await expect(h.saveMaterialFactor(rq("C1", {category: "vidro", libraryId: "desnz26_pp"}))).rejects.toThrow(/Referência da biblioteca inválida/);
    await expect(h.saveMaterialFactor(rq("C1", {category: "vidro", libraryId: "nao_existe"}))).rejects.toThrow(/Referência da biblioteca inválida/);
    const hub = await h.getProductHub(rq("C1", {}));
    expect(hub.companyFactors.plasticos_borracha.libraryId).toBe("desnz26_pp");
    expect(hub.libraries[0].attribution).toMatch(/Open Government Licence/);
  });
});
