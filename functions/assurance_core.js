// functions/assurance_core.js
//
// Verificação independente e exportação no formato PACT (WBCSD Pathfinder).
//
// Regra de ouro: a B2Y NÃO verifica nada. Este módulo só REGISTRA que um
// verificador independente acreditado emitiu um relatório sobre uma declaração
// específica, amarrando o registro ao conteúdo (hash) da declaração. Quem
// afirma "verificado" é o relatório do terceiro; a B2Y mostra a referência para
// o comprador conferir com o verificador.
//
// Padrões globais usados como referência (não são certificações da B2Y):
//   - ISO 14064-3  (validação e verificação de declarações de GEE)
//   - ISO 14065    (requisitos para organismos de verificação acreditados)
//   - ISO 14067    (pegada de carbono de produtos)
//   - GHG Protocol Product Life Cycle Accounting and Reporting Standard
//   - PACT Pathfinder Framework (troca de pegada de produto entre empresas)

"use strict";

const crypto = require("crypto");
const {canonical} = require("./inventory_chain");

const STANDARDS = ["ISO 14064-3", "ISO 14067", "ISO 14040/14044 (revisão crítica)", "Outro"];
const LEVELS = ["limitada", "razoavel"];
const COVERAGES = ["produto", "linha_de_produtos", "sistema_de_calculo"];

const DISCLAIMER_VERIFIED = "Estimativa calculada pela plataforma B2Y Carbon com os dados informados pelo fornecedor e as notas fiscais enviadas. A B2Y não é certificadora nem auditora. Os dados de verificação abaixo foram registrados a partir de relatório de verificador independente e devem ser conferidos com o relatório original e com o verificador. O comprador deve avaliar a adequação ao seu inventário.";

const bad = (m) => {
  const e = new Error(m);
  e.code = "invalid-argument";
  throw e;
};
const txt = (v, max) => String(v === undefined || v === null ? "" : v).replace(/\s+/g, " ").trim().slice(0, max);

function sha256(s) {
  return crypto.createHash("sha256").update(s).digest("hex");
}

// Hash do conteúdo público da declaração (sem o bloco de verificação).
function declarationHash(base) {
  return sha256(canonical(base));
}

function sanitizeVerification(input, todayIso) {
  const i = input || {};
  const verifierName = txt(i.verifierName, 120);
  if (verifierName.length < 3) bad("Informe o nome do verificador.");
  const accreditationBody = txt(i.accreditationBody, 120);
  if (accreditationBody.length < 3) bad("Informe o organismo que acredita o verificador (ex.: Cgcre/Inmetro).");
  const accreditationRef = txt(i.accreditationRef, 80);
  if (accreditationRef.length < 3) bad("Informe o número ou a referência da acreditação.");
  const standard = txt(i.standard, 60);
  if (!STANDARDS.includes(standard)) bad("Norma inválida.");
  const level = txt(i.level, 20);
  if (!LEVELS.includes(level)) bad("Nível de asseguração inválido (limitada ou razoavel).");
  const coverage = txt(i.coverage, 30);
  if (!COVERAGES.includes(coverage)) bad("Cobertura inválida.");
  const reportId = txt(i.reportId, 80);
  if (reportId.length < 3) bad("Informe o número do relatório do verificador.");
  const reportDate = txt(i.reportDate, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(reportDate) || Number.isNaN(Date.parse(reportDate))) bad("Data do relatório inválida (AAAA-MM-DD).");
  if (todayIso && reportDate > todayIso) bad("A data do relatório não pode ser futura.");
  const reportSha256 = txt(i.reportSha256, 64).toLowerCase();
  if (reportSha256 && !/^[0-9a-f]{64}$/.test(reportSha256)) bad("O hash do relatório deve ter 64 caracteres hexadecimais.");
  return {
    verifierName, accreditationBody, accreditationRef, standard, level, coverage, reportId, reportDate, reportSha256,
    scopeNote: txt(i.scopeNote, 500),
  };
}

const LEVEL_LABEL = {limitada: "Asseguração limitada", razoavel: "Asseguração razoável"};
const COVERAGE_LABEL = {produto: "Produto", linha_de_produtos: "Linha de produtos", sistema_de_calculo: "Sistema de cálculo"};

// Visão pública da verificação. matches = o conteúdo atual da declaração é o mesmo que foi registrado.
function publicVerification(v, currentHash) {
  if (!v) return null;
  return {
    verifierName: v.verifierName, accreditationBody: v.accreditationBody, accreditationRef: v.accreditationRef,
    standard: v.standard, level: v.level, levelLabel: LEVEL_LABEL[v.level] || v.level,
    coverage: v.coverage, coverageLabel: COVERAGE_LABEL[v.coverage] || v.coverage,
    reportId: v.reportId, reportDate: v.reportDate, reportSha256: v.reportSha256 || null, scopeNote: v.scopeNote || "",
    registeredAtIso: v.registeredAtIso,
    matchesDeclaration: !!currentHash && v.declarationHash === currentHash,
    note: "Informação registrada pela B2Y a partir de relatório do verificador. Confira o relatório original com o verificador.",
  };
}

// ---------------------------------------------------------------- PACT

const PACT_SPEC_VERSION = "2.0.0";

function uuidFrom(seed) {
  const h = crypto.createHash("sha256").update(seed).digest();
  h[6] = (h[6] & 0x0f) | 0x50;
  h[8] = (h[8] & 0x3f) | 0x80;
  const x = h.subarray(0, 16).toString("hex");
  return `${x.slice(0, 8)}-${x.slice(8, 12)}-${x.slice(12, 16)}-${x.slice(16, 20)}-${x.slice(20, 32)}`;
}

const numStr = (n) => String(Math.round(Number(n) * 1e6) / 1e6);

// Campos obrigatórios do modelo PACT que a plataforma ainda NÃO consegue preencher com dado real.
const PACT_MISSING = [
  "fossilCarbonContent", "biogenicCarbonContent", "pCfIncludingBiogenic", "fossilGhgEmissions",
  "geographicScope (regional)", "exemptedEmissionsPercent", "packagingEmissionsIncluded", "dqi",
];

// Monta um ProductFootprint por item da declaração, por kg de produto (unidade declarada: quilograma).
// decl: documento da declaração; batches: lotes (com materials[].massKg); user: dados da empresa.
function buildPactFootprints({code, decl, batches, referencePeriod}) {
  const byId = new Map(batches.map((b) => [b.id, b]));
  const footprints = [];
  const skipped = [];
  for (const it of decl.items || []) {
    const b = byId.get(it.batchId);
    const massKg = b ? (b.materials || []).reduce((s, m) => s + (Number(m.massKg) || 0), 0) : 0;
    if (!b || !(massKg > 0)) {
      skipped.push({productName: it.productName, reason: "sem_massa_do_produto"});
      continue;
    }
    const perKg = it.unitKg / massKg;
    const fp = {
      id: uuidFrom(`${code}|${it.eventSeq}|${it.eventHash}`),
      specVersion: PACT_SPEC_VERSION,
      version: 1,
      created: decl.issuedAtIso,
      status: decl.status === "active" ? "Active" : "Deprecated",
      companyName: decl.supplierName,
      companyIds: [`urn:br:cnpj:${decl.supplierCnpj}`],
      productDescription: it.productName,
      productIds: [`urn:br:cnpj:${decl.supplierCnpj}:sku:${b.sku || it.productName}`],
      productNameCompany: it.productName,
      comment: "RASCUNHO gerado pela B2Y Carbon a partir de declaração verificável. Cálculo de berço ao portão parcial; campos obrigatórios do PACT ainda não preenchidos: " + PACT_MISSING.join(", ") + ".",
      pcf: {
        declaredUnit: "kilogram",
        unitaryProductAmount: "1",
        pCfExcludingBiogenic: numStr(perKg),
        characterizationFactors: "AR6",
        crossSectoralStandardsUsed: ["GHG Protocol Product standard"],
        boundaryProcessesDescription: decl.boundary,
        referencePeriodStart: referencePeriod.start,
        referencePeriodEnd: referencePeriod.end,
        secondaryEmissionFactorSources: [{name: "Fatores padrão B2Y Carbon (em validação) e fatores informados pelo fornecedor", version: decl.factorsVersion}],
      },
      b2yReference: {code, unitKgCO2ePerPiece: it.unitKg, massKgPerPiece: numStr(massKg), quality: it.quality, eventHash: it.eventHash},
    };
    if (decl.verification) {
      const v = decl.verification;
      fp.pcf.assurance = {
        assurance: true,
        coverage: v.coverage === "produto" ? "product line" : (v.coverage === "linha_de_produtos" ? "product line" : "PCF system"),
        level: v.level === "razoavel" ? "reasonable" : "limited",
        boundary: "Cradle-to-Gate",
        providerName: v.verifierName,
        completedAt: `${v.reportDate}T00:00:00Z`,
        standardName: v.standard,
        comments: `Relatório ${v.reportId}; acreditação ${v.accreditationBody} ${v.accreditationRef}.`,
      };
    }
    footprints.push(fp);
  }
  return {
    footprints, skipped,
    conformance: {
      status: "parcial",
      specVersion: PACT_SPEC_VERSION,
      missing: PACT_MISSING,
      note: "Rascunho no formato do modelo de dados PACT. Ainda não foi validado contra o esquema oficial nem testado com outra plataforma. Não use para troca automática antes dessa validação.",
    },
  };
}

module.exports = {
  STANDARDS, LEVELS, COVERAGES, DISCLAIMER_VERIFIED, sanitizeVerification, publicVerification, declarationHash,
  buildPactFootprints, uuidFrom, PACT_SPEC_VERSION, PACT_MISSING, sha256,
};
