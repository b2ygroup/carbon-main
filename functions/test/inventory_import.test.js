"use strict";

// Importação em lote por planilha, unidades operacionais e fatores de referência.

const {FakeDB, DOC_ID} = require("./fake_firestore");
const {createInventoryHandlers} = require("../inventory_audit");
const {parseInventoryCsv, parseNumberBR} = require("../inventory_import");
const rules = require("../inventory_rules");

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

function setup() {
  let t = Date.UTC(2026, 9, 20, 12, 0, 0);
  const db = new FakeDB({now: () => (t += 1000), makeTimestamp: (ms) => new TS(ms)});
  const h = createInventoryHandlers({db, FieldValue: db.FieldValue, Timestamp: TS, FieldPath: {documentId: () => DOC_ID}, bucket: () => ({})});
  db.seed("users/C1", {accountType: "PJ", fullName: "Indústria Teste"});
  return {db, h};
}

const CSV = [
  "categoria;unidade_operacional;quantidade;unidade_medida;fator;fonte_fator;tco2e;metodo;observacoes",
  "s2_localizacao;Fábrica SP;100.000;kWh;0,0385;MCTI SIN 2023;;calculado;fatura out",
  "Energia elétrica (localização);Fábrica RJ;50000;kWh;0,0385;MCTI SIN 2023;;;fatura out",
  "s1_estacionaria;Fábrica SP;5000;L;2,5;Tabela do consultor;12,5;;caldeira",
].join("\n");

describe("leitor de planilha", () => {
  test("números no formato brasileiro e internacional", () => {
    expect(parseNumberBR("1.250,5").value).toBe(1250.5);
    expect(parseNumberBR("0,0385").value).toBe(0.0385);
    expect(parseNumberBR("100.000").value).toBe(100000);
    expect(parseNumberBR("1.234.567").value).toBe(1234567);
    expect(parseNumberBR("1250.5").value).toBe(1250.5);
    expect(parseNumberBR("").empty).toBe(true);
    expect(parseNumberBR("12abc").invalid).toBe(true);
  });

  test("separadores, aspas, BOM, cabeçalho sem acento e categoria por nome", () => {
    const csv = "﻿Categoria,Unidade,Quantidade,Fator\n\"Energia elétrica (localização)\",\"Fábrica, SP\",\"1000\",\"0.0385\"\n";
    const r = parseInventoryCsv(csv, rules.CATEGORY_LABELS);
    expect(r.delimiter).toBe(",");
    expect(r.rows[0].error).toBe("");
    expect(r.rows[0].raw).toMatchObject({category: "s2_localizacao", facility: "Fábrica, SP", activityQty: 1000, factor: 0.0385});
    const tab = parseInventoryCsv("categoria\ttco2e\ns3_residuos\t2,5\n", rules.CATEGORY_LABELS);
    expect(tab.rows[0].raw).toMatchObject({category: "s3_residuos", tco2e: 2.5});
  });

  test("avisa de categoria desconhecida, número inválido e coluna sem categoria", () => {
    const r = parseInventoryCsv("categoria;tco2e\nqualquer;abc\n", rules.CATEGORY_LABELS);
    expect(r.rows[0].error).toMatch(/categoria desconhecida/);
    expect(r.rows[0].error).toMatch(/valor numérico inválido/);
    expect(parseInventoryCsv("a;b\n1;2\n", rules.CATEGORY_LABELS).problems[0]).toMatch(/coluna "categoria"/);
    expect(parseInventoryCsv("", rules.CATEGORY_LABELS).problems[0]).toMatch(/vazio/);
    const big = "categoria;tco2e\n" + Array(160).fill("s3_residuos;1").join("\n");
    expect(parseInventoryCsv(big, rules.CATEGORY_LABELS).problems[0]).toMatch(/máximo/);
  });
});

describe("importação em lote", () => {
  test("pré-visualização não grava nada e mostra totais por unidade", async () => {
    const {db, h} = setup();
    const r = await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, fileName: "out.csv"}));
    expect(r.dryRun).toBe(true);
    expect(r.valid).toBe(3);
    expect(r.errors).toEqual([]);
    expect(r.totals.total).toBeCloseTo(3.85 + 1.925 + 12.5, 6);
    expect(r.byFacility.map((f) => f.facility)).toEqual(["Fábrica RJ", "Fábrica SP"]);
    expect([...db.docs.keys()].some((k) => k.startsWith("emission_declarations/"))).toBe(false);
  });

  test("grava tudo numa transação, com evento por lançamento e um do lote", async () => {
    const {db, h} = setup();
    const r = await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, fileName: "out.csv", dryRun: false}));
    expect(r.imported).toBe(3);
    const decls = [...db.docs.entries()].filter(([k]) => k.startsWith("emission_declarations/")).map(([, v]) => v);
    expect(decls).toHaveLength(3);
    expect(decls.every((d) => d.companyId === "C1" && d.verification === "declared" && d.year === YEAR)).toBe(true);
    expect(decls.find((d) => d.facility === "Fábrica RJ").method).toBe("calculado");
    const t = await h.getAuditTrail(rq("C1", {limit: 300}));
    expect(t.integrity).toMatchObject({ok: true, count: 4});
    expect(t.events[0].type).toBe("declarations_imported");
  });

  test("tudo ou nada: uma linha ruim bloqueia a importação inteira", async () => {
    const {db, h} = setup();
    const ruim = CSV + "\ns2_localizacao;Fábrica SP;-5;kWh;0,0385;x;;;\n";
    const prev = await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: ruim}));
    expect(prev.errors).toHaveLength(1);
    expect(prev.errors[0].line).toBe(5);
    expect(await code(h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: ruim, dryRun: false})))).toBe("failed-precondition");
    expect([...db.docs.keys()].some((k) => k.startsWith("emission_declarations/"))).toBe(false);
  });

  test("a mesma planilha não entra duas vezes, mas pode voltar se os lançamentos foram apagados", async () => {
    const {db, h} = setup();
    await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, dryRun: false}));
    expect(await code(h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, dryRun: false})))).toBe("already-exists");
    const ids = [...db.docs.keys()].filter((k) => k.startsWith("emission_declarations/")).map((k) => k.split("/")[1]);
    for (const id of ids) await h.deleteEmissionDeclaration(rq("C1", {id}));
    await expect(h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, dryRun: false}))).resolves.toMatchObject({imported: 3});
  });

  test("avisa quando o total diverge de quantidade x fator e quando falta a unidade", async () => {
    const {h} = setup();
    const csv = "categoria;quantidade;fator;tco2e\ns2_localizacao;100000;0,0385;9\n";
    const r = await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: csv}));
    expect(r.errors).toEqual([]);
    expect(r.warnings.map((w) => w.message).join(" ")).toMatch(/difere de quantidade x fator/);
    expect(r.warnings.map((w) => w.message).join(" ")).toMatch(/Sem unidade operacional/);
  });

  test("exige login e respeita o ano", async () => {
    const {h} = setup();
    expect(await code(h.importEmissionDeclarations(rq(null, {year: YEAR, csvText: CSV})))).toBe("unauthenticated");
    expect(await code(h.importEmissionDeclarations(rq("C1", {year: 1990, csvText: CSV})))).toBe("invalid-argument");
    expect(await code(h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: "   "})))).toBe("invalid-argument");
  });

  test("importar depois do envio ao verificador reabre o ciclo", async () => {
    const {db, h} = setup();
    db.seed(`inventory_cycles/C1_${YEAR}`, {companyId: "C1", year: YEAR, status: "submitted_for_verification", packageHash: "abc"});
    await h.importEmissionDeclarations(rq("C1", {year: YEAR, csvText: CSV, dryRun: false}));
    expect(db.read(`inventory_cycles/C1_${YEAR}`).status).toBe("draft");
  });
});

describe("unidades operacionais", () => {
  const base = (over) => ({
    year: YEAR, scope: 2, category: "s2_localizacao", method: "calculado", verification: "declared",
    activityQty: 100000, activityUnit: "kWh", factor: 0.0385, factorSource: "MCTI", tco2e: 3.85, ...over,
  });

  test("lançamento guarda a unidade e o dossiê traz totais por unidade", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica SP"})));
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica RJ", activityQty: 200000, tco2e: 7.7})));
    const d = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    expect(d.manifest.byFacility).toEqual([
      {facility: "Fábrica RJ", scope1: 0, scope2: 7.7, scope3: 0, total: 7.7},
      {facility: "Fábrica SP", scope1: 0, scope2: 3.85, scope3: 0, total: 3.85},
    ]);
    expect(d.manifest.totals.total).toBeCloseTo(11.55, 6);
  });

  test("sem nenhuma unidade o dossiê continua igual ao de antes (mesmo hash)", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base()));
    const d = await h.getInventoryDossier(rq("C1", {year: YEAR}));
    expect(d.manifest.byFacility).toBeUndefined();
    expect(Object.keys(d.manifest.declarations[0])).not.toContain("facility");
  });

  test("duas fábricas com a mesma categoria não geram aviso de dupla contagem", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica SP"})));
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica RJ"})));
    const v = await h.runInventoryValidation(rq("C1", {year: YEAR}));
    expect(v.findings.some((f) => f.code === "W001")).toBe(false);
    expect(v.findings.some((f) => f.code === "I004")).toBe(true);
  });

  test("duas vezes a mesma categoria na MESMA fábrica gera aviso; faltar a unidade também", async () => {
    const {h} = setup();
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica SP"})));
    await h.saveEmissionDeclaration(rq("C1", base({facility: "Fábrica SP"})));
    await h.saveEmissionDeclaration(rq("C1", base({category: "s2_escolha"})));
    const v = await h.runInventoryValidation(rq("C1", {year: YEAR}));
    expect(v.findings.find((f) => f.code === "W001").message).toMatch(/Fábrica SP/);
    expect(v.findings.some((f) => f.code === "W007")).toBe(true);
  });
});

describe("fatores de referência", () => {
  test("lista os fatores confirmados, com fonte, aviso e pendências do especialista", async () => {
    const {h} = setup();
    const r = await h.getInventoryReferences(rq("C1", {}));
    const f2023 = r.factorLibrary.factors.find((f) => f.id === "br_sin_2023_anual");
    expect(f2023).toMatchObject({factor: 0.0385, activityUnit: "kWh", categoryId: "s2_localizacao"});
    expect(f2023.source).toMatch(/MCTI/);
    expect(r.factorLibrary.status).toBe("em validação");
    expect(r.factorLibrary.pending.length).toBeGreaterThan(0);
    expect(r.importTemplate.split("\n")[0]).toMatch(/^categoria;unidade_operacional;quantidade/);
    expect(r.categories.length).toBe(Object.keys(rules.CATEGORY_SCOPE).length);
    expect(await code(h.getInventoryReferences(rq(null, {})))).toBe("unauthenticated");
  });

  test("todo fator da biblioteca tem unidade, valor positivo, fonte e como foi confirmado", () => {
    const lib = require("../factor_data/br_reference.json");
    expect(lib.entries.length).toBeGreaterThan(0);
    lib.entries.forEach((e) => {
      expect(e.kgCO2ePerUnit).toBeGreaterThan(0);
      expect(e.activityUnit).toBeTruthy();
      expect(e.sourceName).toBeTruthy();
      expect(e.confirmedVia).toMatch(/^https:\/\//);
      expect(rules.CATEGORY_SCOPE[e.categoryId]).toBeDefined();
    });
  });
});
