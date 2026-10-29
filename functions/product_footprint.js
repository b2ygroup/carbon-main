// functions/product_footprint.js
//
// Pegada do Produto: o fornecedor (ex.: fabricante de embalagens) cadastra a
// ficha do produto UMA vez e depois nada é digitado — as notas fiscais (XML da
// NF-e) alimentam a plataforma:
//
//  - NF-e de VENDA (emitente = a empresa): cada item vira um lote com a pegada
//    congelada (kg CO2e por unidade x quantidade), preso à cadeia de hash.
//  - NF-e de COMPRA (destinatário = a empresa): QUALQUER material (classificado pela
//    NCM) vira entrada de matéria-prima. Dá a emissão a montante (Escopo 3, bens
//    comprados, método de dados médios) e o balanço de massa do alumínio.
//  - Declaração por nota: código verificável que o comprador confere num link
//    público (autenticidade + integridade).
//  - Conferência com o inventário da fábrica (Escopo 1 e 2) e balanço de massa.
//
// Honestidade: é uma ESTIMATIVA berço-ao-portão. Não é ACV certificada, não é
// ISO 14067 verificada e a B2Y não certifica nada. Os fatores padrão estão "em
// validação"; dado declarado pelo fornecedor entra como declarado, sem
// verificação independente. A NF-e é lida do XML enviado: exigimos o protocolo
// de autorização e que o emitente/destinatário seja o CNPJ da empresa, mas ainda
// não consultamos a SEFAZ (etapa futura).

"use strict";

const crypto = require("crypto");
const {XMLParser} = require("fast-xml-parser");
const {onCall, onRequest, HttpsError} = require("firebase-functions/v2/https");
const {canonical, eventHash, eventId, verifyChain, GENESIS} = require("./inventory_chain");
const {classifyNcm, categoryOf, effectiveFactor, publicCatalog, libraryMeta} = require("./material_catalog");
const factorLibrary = require("./factor_library");
const {DISCLAIMER_VERIFIED, publicVerification, declarationHash} = require("./assurance_core");

const FACTORS = {
  version: "2026-10-20",
  status: "em validação",
  aluminio_primario: {
    label: "Alumínio primário (média global)",
    kgPerKg: 14.8,
    source: "International Aluminium Institute — média global 2023, berço ao portão",
    url: "https://international-aluminium.org/landing/aluminium-carbon-footprint-faqs/",
  },
  aluminio_reciclado: {
    label: "Alumínio reciclado (referência indicativa)",
    kgPerKg: 0.74,
    source: "Referência indicativa: cerca de 5% do primário (o setor cita ~95% menos emissões na reciclagem)",
    url: "https://monitormercantil.com.br/o-alum-nio-brasileiro-verde/",
  },
  note: "O fator do alumínio varia muito com a fonte de energia da fundição; o dado do seu fornecedor de alumínio substitui o fator médio e melhora a qualidade da estimativa.",
};

const BOUNDARY = "Berço ao portão (parcial): matéria-prima + energia da fábrica. Não inclui transporte, uso nem fim de vida.";
const DISCLAIMER = "Estimativa calculada pela plataforma B2Y Carbon com os dados informados pelo fornecedor e as notas fiscais enviadas. Não é análise de ciclo de vida certificada, não foi verificada por terceiro independente e a B2Y não é certificadora nem auditora. O comprador deve avaliar a adequação ao seu inventário.";

const MAX_PRODUCTS = 100;
const MAX_MATERIALS = 12;
const MAX_XML_CHARS = 2 * 1024 * 1024;
const MAX_MATCHED_ITEMS = 60;
const CODE_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";

const round = (v, d) => {
  const f = Math.pow(10, d);
  return Math.round((Number(v) + Number.EPSILON) * f) / f;
};
const num = (v) => (typeof v === "number" ? v : (typeof v === "string" && v.trim() !== "" ? Number(v.replace(",", ".")) : NaN));
const text = (v, max) => String(v === undefined || v === null ? "" : v).replace(/\s+/g, " ").trim().slice(0, max);
const digits = (v) => String(v === undefined || v === null ? "" : v).replace(/\D/g, "");

function bad(msg) {
  throw new HttpsError("invalid-argument", msg);
}

function inRange(v, min, max, label) {
  const n = num(v);
  if (!Number.isFinite(n) || n < min || n > max) bad(`${label}: informe um número entre ${min} e ${max}.`);
  return n;
}

function isValidCnpj(raw) {
  const c = digits(raw);
  if (c.length !== 14 || /^(\d)\1+$/.test(c)) return false;
  const calc = (len) => {
    let sum = 0;
    let pos = len - 7;
    for (let i = len; i >= 1; i--) {
      sum += Number(c[len - i]) * pos--;
      if (pos < 2) pos = 9;
    }
    const r = sum % 11;
    return r < 2 ? 0 : 11 - r;
  };
  return calc(12) === Number(c[12]) && calc(13) === Number(c[13]);
}

// ---------------------------------------------------------------- ficha e cálculo

function sanitizeFootprint(input) {
  const i = input || {};
  const name = text(i.name, 80);
  if (name.length < 3) bad("Dê um nome ao produto (mínimo 3 letras).");
  const sku = text(i.sku, 30).toUpperCase();
  if (sku.length < 1) bad("Informe o código do produto no seu ERP (o mesmo que aparece na nota fiscal).");
  const nfeUnit = text(i.nfeUnit || "UN", 6).toUpperCase();
  const unitsPerNfeUnit = i.unitsPerNfeUnit === undefined || i.unitsPerNfeUnit === "" ? 1 :
    inRange(i.unitsPerNfeUnit, 0.000001, 1e6, "Unidades por unidade da nota");
  const lossPct = i.lossPct === undefined || i.lossPct === "" ? 0 : inRange(i.lossPct, 0, 50, "Perda de processo (%)");
  if (!Array.isArray(i.materials) || i.materials.length === 0) bad("Informe pelo menos um material.");
  if (i.materials.length > MAX_MATERIALS) bad(`No máximo ${MAX_MATERIALS} materiais por produto.`);

  const materials = i.materials.map((m, idx) => {
    const mname = text(m && m.name, 60);
    if (mname.length < 2) bad(`Material ${idx + 1}: informe o nome.`);
    const kind = m.kind === "aluminio" ? "aluminio" : "outro";
    const massKg = inRange(m.massKg, 0.00001, 1000, `${mname}: massa por unidade (kg)`);
    const hasDeclared = m.declaredFactor !== undefined && m.declaredFactor !== null && m.declaredFactor !== "";
    if (hasDeclared || kind === "outro") {
      if (!hasDeclared) bad(`${mname}: informe o fator de emissão (kg CO₂e por kg) e a fonte.`);
      const factor = inRange(m.declaredFactor, 0, 1000, `${mname}: fator (kg CO₂e/kg)`);
      const source = text(m.declaredSource, 200);
      if (source.length < 3) bad(`${mname}: informe a fonte do fator (certificado, ficha técnica, base de dados).`);
      return {name: mname, kind, massKg: round(massKg, 6), mode: "declarado", factor: round(factor, 4), source};
    }
    const recycledPct = m.recycledPct === undefined || m.recycledPct === "" ? 0 : inRange(m.recycledPct, 0, 100, `${mname}: % reciclado`);
    const r = recycledPct / 100;
    const factor = FACTORS.aluminio_primario.kgPerKg * (1 - r) + FACTORS.aluminio_reciclado.kgPerKg * r;
    return {
      name: mname, kind, massKg: round(massKg, 6), mode: "padrao", recycledPct: round(recycledPct, 2),
      factor: round(factor, 4), source: `Fator médio (${FACTORS.status}): ${FACTORS.aluminio_primario.source}`,
    };
  });

  const e = i.energy || {};
  const kwh = e.kwhPerUnit === undefined || e.kwhPerUnit === "" ? 0 : inRange(e.kwhPerUnit, 0, 100000, "Energia elétrica (kWh/unidade)");
  let energy = {kwhPerUnit: 0, gridFactor: 0, source: ""};
  if (kwh > 0) {
    const gf = inRange(e.gridFactor, 0, 2, "Fator da rede (kg CO₂e/kWh)");
    const src = text(e.source, 200);
    if (src.length < 3) bad("Energia elétrica: informe a fonte do fator (ex.: fator médio do MCTI do ano, contrato de energia renovável).");
    energy = {kwhPerUnit: round(kwh, 6), gridFactor: round(gf, 6), source: src};
  }
  const otherKg = i.otherKg === undefined || i.otherKg === "" ? 0 : inRange(i.otherKg, 0, 10000, "Outras emissões (kg CO₂e/unidade)");
  const otherNote = text(i.otherNote, 200);
  if (otherKg > 0 && otherNote.length < 3) bad("Outras emissões: descreva do que se trata (ex.: gás natural da estufa de cura).");

  return {
    name, sku, nfeUnit, unitsPerNfeUnit: round(unitsPerNfeUnit, 6), unit: "un", lossPct: round(lossPct, 2), materials, energy,
    otherKg: round(otherKg, 6), otherNote: otherKg > 0 ? otherNote : "",
    evidence: text(i.evidence, 300), shareComposition: i.shareComposition === true, archived: i.archived === true,
  };
}

function computeFootprint(fp) {
  const lossFactor = 1 / (1 - (fp.lossPct || 0) / 100);
  const parts = fp.materials.map((m) => ({name: m.name, kg: m.massKg * lossFactor * m.factor}));
  const materialsKg = parts.reduce((s, p) => s + p.kg, 0);
  const energyKg = fp.energy.kwhPerUnit * fp.energy.gridFactor;
  const otherKg = fp.otherKg || 0;
  const unitKg = round(materialsKg + energyKg + otherKg, 4);
  const allDeclared = fp.materials.every((m) => m.mode === "declarado") &&
    (fp.energy.kwhPerUnit === 0 || fp.energy.source.length >= 3);
  return {
    unitKg,
    factoryKgPerUnit: round(energyKg + otherKg, 6),
    breakdown: {
      materialsKg: round(materialsKg, 4), energyKg: round(energyKg, 4), otherKg: round(otherKg, 4),
      materials: parts.map((p) => ({name: p.name, kg: round(p.kg, 4)})),
    },
    quality: allDeclared ? "declarado" : "estimado",
    qualityLabel: qualityLabel(allDeclared ? "declarado" : "estimado"),
    verified: false,
  };
}

function qualityLabel(q) {
  return q === "declarado" ?
    "Dados declarados pelo fornecedor (sem verificação independente)" :
    "Estimativa com fator médio de mercado (em validação)";
}

// ---------------------------------------------------------------- NF-e

const xmlParser = new XMLParser({ignoreAttributes: false, attributeNamePrefix: "@_", parseTagValue: false, processEntities: false});

function parseNfe(xml) {
  const raw = String(xml || "");
  if (raw.length < 100) bad("O arquivo está vazio ou não é uma NF-e.");
  if (raw.length > MAX_XML_CHARS) bad("XML grande demais (limite 2 MB).");
  if (/<!DOCTYPE|<!ENTITY/i.test(raw)) bad("XML com declaração externa não é aceito.");
  let obj;
  try {
    obj = xmlParser.parse(raw);
  } catch (e) {
    bad("Não consegui ler este XML.");
  }
  const root = obj && obj.nfeProc ? obj.nfeProc : obj;
  const nfe = root && root.NFe ? root.NFe : null;
  if (!nfe || !nfe.infNFe) bad("Este XML não parece ser uma NF-e.");
  const inf = nfe.infNFe;
  let chave = String(inf["@_Id"] || "").replace(/^NFe/, "");
  const prot = root.protNFe && root.protNFe.infProt ? root.protNFe.infProt : null;
  if (!/^\d{44}$/.test(chave)) chave = String((prot && prot.chNFe) || "");
  if (!/^\d{44}$/.test(chave)) bad("Não encontrei a chave de acesso (44 dígitos) na nota.");
  const cStat = prot ? String(prot.cStat || "") : "";
  if (cStat !== "100" && cStat !== "150") {
    bad("A nota não tem o protocolo de autorização da SEFAZ. Envie o XML autorizado (nfeProc), não o XML sem protocolo.");
  }
  const ide = inf.ide || {};
  if (String(ide.finNFe || "1") === "4") bad("Notas de devolução ainda não são tratadas. Fale com a B2Y para ajustar o lote.");
  const dets = Array.isArray(inf.det) ? inf.det : inf.det ? [inf.det] : [];
  if (dets.length === 0 || dets.length > 500) bad("Nota sem itens ou com itens demais.");
  const items = dets.map((d, k) => {
    const p = d.prod || {};
    return {
      nItem: Number(d["@_nItem"] || k + 1),
      codigo: text(p.cProd, 60).toUpperCase(),
      descricao: text(p.xProd, 200),
      ncm: digits(p.NCM),
      qtd: num(p.qCom),
      unidade: text(p.uCom, 10).toUpperCase(),
    };
  });
  const emit = inf.emit || {};
  const dest = inf.dest || {};
  return {
    chave, numero: text(ide.nNF, 12),
    issuedDay: text(ide.dhEmi || ide.dEmi, 40).slice(0, 10),
    emitCnpj: digits(emit.CNPJ), emitName: text(emit.xNome, 120),
    destCnpj: digits(dest.CNPJ), destCpf: digits(dest.CPF), destName: text(dest.xNome, 120),
    items,
  };
}

// ---------------------------------------------------------------- agregações

function normalizeCode(raw) {
  let c = String(raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (c.startsWith("B2Y")) c = c.slice(3);
  return c;
}

function formatCode(id) {
  return `B2Y-${id.slice(0, 4)}-${id.slice(4, 8)}-${id.slice(8, 12)}`;
}

function defaultRandomCode() {
  const bytes = crypto.randomBytes(12);
  let out = "";
  for (let k = 0; k < 12; k++) out += CODE_ALPHABET[bytes[k] % CODE_ALPHABET.length];
  return out;
}

function summarize(batches) {
  const active = batches.filter((b) => b.status === "active");
  const byBuyer = new Map();
  const byProduct = new Map();
  const byMonth = new Map();
  let units = 0;
  let totalKg = 0;
  for (const b of active) {
    units += b.quantity;
    totalKg += b.totalKg;
    const bb = byBuyer.get(b.buyerName) || {buyerName: b.buyerName, units: 0, totalKg: 0, invoices: new Set()};
    bb.units += b.quantity; bb.totalKg += b.totalKg; bb.invoices.add(b.chave);
    byBuyer.set(b.buyerName, bb);
    const bp = byProduct.get(b.productId) || {productId: b.productId, productName: b.productName, units: 0, totalKg: 0};
    bp.units += b.quantity; bp.totalKg += b.totalKg;
    byProduct.set(b.productId, bp);
    const mk = String(b.issuedDay || "").slice(0, 7);
    const bm = byMonth.get(mk) || {month: mk, units: 0, totalKg: 0};
    bm.units += b.quantity; bm.totalKg += b.totalKg;
    byMonth.set(mk, bm);
  }
  const fin = (o) => ({...o, totalKg: round(o.totalKg, 3)});
  return {
    batches: active.length, voided: batches.length - active.length, units, totalKg: round(totalKg, 3),
    byBuyer: [...byBuyer.values()].map((b) => fin({buyerName: b.buyerName, units: b.units, totalKg: b.totalKg, invoices: b.invoices.size}))
      .sort((a, b) => b.totalKg - a.totalKg),
    byProduct: [...byProduct.values()].map(fin).sort((a, b) => b.totalKg - a.totalKg),
    byMonth: [...byMonth.values()].map(fin).sort((a, b) => a.month.localeCompare(b.month)),
  };
}

function aluminiumKgInBatch(b) {
  const lossFactor = 1 / (1 - (b.lossPct || 0) / 100);
  return (b.materials || []).filter((m) => m.kind === "aluminio")
    .reduce((s, m) => s + m.massKg * lossFactor * b.quantity, 0);
}

// Balanço de massa do alumínio: o que entrou por NF-e de compra x o que saiu
// dentro dos produtos vendidos (já com a perda de processo). É um ALERTA, não prova:
// estoque inicial/final e produção ainda não vendida não aparecem nas notas.
function massBalance(year, purchases, batches) {
  const inYear = (d) => String(d || "").startsWith(String(year));
  const isAlu = (p) => (p.category ? p.category === "aluminio" : String(p.ncm || "").startsWith("76"));
  const purchasedKg = purchases.filter((p) => inYear(p.issuedDay) && isAlu(p)).reduce((s, p) => s + (Number.isFinite(p.kg) ? p.kg : 0), 0);
  const soldKg = batches.filter((b) => b.status === "active" && inYear(b.issuedDay)).reduce((s, b) => s + aluminiumKgInBatch(b), 0);
  let status = "sem_dados";
  let diffPct = null;
  if (purchasedKg > 0 && soldKg > 0) {
    diffPct = round(((purchasedKg - soldKg) / purchasedKg) * 100, 1);
    status = Math.abs(diffPct) <= 15 ? "coerente" : (diffPct > 0 ? "sobra" : "excede");
  } else if (purchasedKg > 0 || soldKg > 0) {
    status = "incompleto";
  }
  return {
    year, purchasedKg: round(purchasedKg, 1), soldKg: round(soldKg, 1), diffKg: round(purchasedKg - soldKg, 1), diffPct, status,
    note: "Alerta de coerência. Estoque e produção não vendida não aparecem nas notas; use para investigar, não como prova.",
  };
}

// Quanto da emissão da fábrica (Escopo 1 e 2 declarado no inventário) é explicado
// pela parte "fábrica" dos produtos vendidos.
function reconciliation(year, batches, declaredScope12T) {
  const inYear = (d) => String(d || "").startsWith(String(year));
  const factoryT = batches.filter((b) => b.status === "active" && inYear(b.issuedDay))
    .reduce((s, b) => s + (b.factoryKgPerUnit || 0) * b.quantity, 0) / 1000;
  let status = "sem_inventario";
  let coveragePct = null;
  if (declaredScope12T > 0) {
    coveragePct = round((factoryT / declaredScope12T) * 100, 1);
    status = coveragePct > 110 ? "excede" : (coveragePct < 30 ? "parcial" : "plausivel");
  }
  return {
    year, productsFactoryT: round(factoryT, 3), declaredScope12T: round(declaredScope12T, 3), coveragePct, status,
    note: "Indicador de coerência entre a ficha dos produtos e o inventário da fábrica. Não é auditoria.",
  };
}


// Emissão a montante: massa comprada por categoria x fator (da empresa ou padrão).
// Só calcula onde existe fator com fonte; o resto fica "sem fator" e aparece como pendência.
function buildUpstream(year, purchases, companyFactors) {
  const rows = purchases.filter((p) => String(p.issuedDay || "").startsWith(String(year)));
  const by = new Map();
  let noMassItems = 0;
  for (const p of rows) {
    const id = p.category || classifyNcm(p.ncm) || "outros";
    const cat = categoryOf(id);
    const g = by.get(id) || {id, label: cat.label, biogenic: cat.biogenic, fuel: !!cat.fuel, kg: 0, items: 0, noMassItems: 0};
    g.items += 1;
    if (Number.isFinite(p.kg) && p.kg > 0) g.kg += p.kg;
    else {
      g.noMassItems += 1;
      noMassItems += 1;
    }
    by.set(id, g);
  }
  const categories = [...by.values()].map((g) => {
    const f = g.fuel ? null : effectiveFactor(g.id, companyFactors);
    const status = g.fuel ? "inventario" : (f ? "calculado" : "sem_fator");
    return {...g, kg: round(g.kg, 1), factor: f, emissionKg: f ? round(g.kg * f.kgPerKg, 1) : null, status};
  }).sort((a, b) => ((b.emissionKg || 0) - (a.emissionKg || 0)) || (b.kg - a.kg));
  const mass = categories.filter((c) => !c.fuel);
  const massTotal = mass.reduce((s, c) => s + c.kg, 0);
  const massWith = mass.filter((c) => c.status === "calculado").reduce((s, c) => s + c.kg, 0);
  return {
    year, totalKg: round(massTotal, 1), emissionKg: round(categories.reduce((s, c) => s + (c.emissionKg || 0), 0), 1),
    coveragePct: massTotal > 0 ? round((massWith / massTotal) * 100, 1) : null, categories, noMassItems,
    method: "Dados médios (GHG Protocol, Escopo 3 categoria 1): massa comprada × fator do material. Estimativa. Fator da empresa só vale com fonte; referências da biblioteca vêm de fonte pública com licença registrada.",
  };
}

// Triagem: o que reduzir, que dado falta, o que compensar e o que é (e não é) remoção.
function buildTriage({upstream, scope12T, offsetsT, hasSales}) {
  const upstreamT = (upstream.emissionKg || 0) / 1000;
  const grossT = upstreamT + (scope12T || 0);
  const residualT = Math.max(0, grossT - (offsetsT || 0));
  const actions = [];
  const top = upstream.categories.find((c) => c.status === "calculado" && c.emissionKg > 0);
  if (top && upstream.emissionKg > 0) {
    const share = Math.round((top.emissionKg / upstream.emissionKg) * 100);
    actions.push({
      id: "reduzir_top", kind: "reduzir", title: `Reduzir primeiro: ${top.label}`,
      text: `${top.label} responde por cerca de ${share}% da emissão estimada das compras. Peça o fator do fornecedor (muda o resultado), avalie conteúdo reciclado e reduza perdas antes de pensar em compensar.`,
    });
  }
  const missing = upstream.categories.filter((c) => c.status === "sem_fator");
  if (missing.length) {
    actions.push({
      id: "dados_fator", kind: "dados", title: "Faltam fatores de emissão",
      text: `Sem fator, estes materiais ficam fora do cálculo: ${missing.map((c) => c.label).join(", ")}. Informe o fator do seu fornecedor (ou de uma base que você adote), sempre com a fonte.`,
    });
  }
  const refs = upstream.categories.filter((c) => c.status === "calculado" && c.factor && c.factor.origin === "biblioteca" && !c.factor.chosen);
  if (refs.length) {
    actions.push({
      id: "referencia_internacional", kind: "dados", title: "Fatores de referência internacional",
      text: `${refs.map((c) => c.label).join(", ")} usam uma referência do Reino Unido (DESNZ 2026, licença Open Government Licence v3.0), não o dado do seu fornecedor. O resultado é estimado. Peça o fator ao fornecedor para melhorar a qualidade.`,
    });
  }
  if (upstream.noMassItems > 0) {
    actions.push({
      id: "dados_massa", kind: "dados", title: "Itens sem massa",
      text: `${upstream.noMassItems} item(ns) de compra vieram em unidade que não é massa (ex.: litro, peça). Informe o peso na ficha do produto ou use notas em KG/T para entrarem no cálculo.`,
    });
  }
  if (upstream.categories.some((c) => c.biogenic)) {
    actions.push({
      id: "biogenico", kind: "regulatorio", title: "Papel, papelão e madeira: carbono biogênico",
      text: "O carbono biogênico armazenado nesses materiais não é remoção nem crédito. A contabilização própria segue o novo padrão de Setor Terrestre e Remoções do GHG Protocol (vigência a partir de 2027); trate com especialista.",
    });
  }
  if (upstream.categories.some((c) => c.fuel)) {
    actions.push({
      id: "combustivel", kind: "dados", title: "Combustíveis comprados",
      text: "Notas de combustível não entram aqui: lance o consumo no inventário (Escopo 1) para a emissão ser contada uma vez só.",
    });
  }
  if (residualT > 0) {
    actions.push({
      id: "compensar", kind: "compensar", title: "Compensar só o residual",
      text: `Depois de reduzir, o residual estimado é ${round(residualT, 2)} tCO₂e. Dá para compensar com B2Y Coin (crédito de uso interno, não é crédito certificado) ou pedir cotação de crédito certificado de terceiros. A compensação não substitui a redução.`,
    });
  }
  actions.push({
    id: "remocao", kind: "remocao", title: "Sequestro e remoção: só por projeto",
    text: "Nota fiscal não gera remoção de carbono. Sequestro existe quando há projeto (floresta, restauração) com linha de base, monitoramento e certificação. Se a empresa tem área própria, cadastre em Áreas de Mata para monitoramento por satélite; créditos de remoção são sempre de terceiros certificados.",
  });
  if (grossT >= 10000) {
    actions.push({
      id: "sbce", kind: "regulatorio", title: "Atenção ao mercado regulado",
      text: "O Sistema Brasileiro de Comércio de Emissões (Lei 15.042/2024) prevê relato acima de 10 mil tCO₂e/ano. Confirme com especialista se a sua operação é alcançada; a regulamentação ainda está em andamento.",
    });
  }
  if (hasSales) {
    actions.push({
      id: "declaracao", kind: "comercial", title: "Entregue o dado ao comprador",
      text: "A pegada dos produtos vendidos não soma ao seu inventário: ela é o dado que o seu comprador usa no Escopo 3 dele. Gere a declaração por nota.",
    });
  }
  return {
    grossT: round(grossT, 3), upstreamT: round(upstreamT, 3), factoryT: round(scope12T || 0, 3), offsetsT: round(offsetsT || 0, 3),
    residualT: round(residualT, 3), actions,
    note: "Estimativa de apoio à decisão (compras calculadas + Escopo 1 e 2 declarados − compensações). Não é inventário nem auditoria.",
  };
}

// Conteúdo público imutável da declaração (é o que o hash de verificação cobre).
function publicBase(x) {
  return {
    supplierName: x.supplierName, supplierCnpj: x.supplierCnpj, buyerName: x.buyerName, invoiceNumber: x.invoiceNumber,
    chave: x.chave, issuedDay: x.issuedDay, issuedAtIso: x.issuedAtIso, totalKg: x.totalKg, totalUnits: x.totalUnits,
    // batchId contém o id interno da conta: nunca vai para a visão pública.
    items: (x.items || []).map(({batchId, ...pub}) => pub), factorsVersion: x.factorsVersion, boundary: x.boundary, disclaimer: x.disclaimer,
  };
}

function publicView(x) {
  const base = publicBase(x);
  const hash = declarationHash(base);
  return {
    ...base,
    disclaimer: x.verification ? DISCLAIMER_VERIFIED : base.disclaimer,
    declarationHash: hash,
    verification: publicVerification(x.verification, hash),
  };
}

// ---------------------------------------------------------------- handlers

function createProductHandlers(deps) {
  const {db, FieldValue} = deps;
  const nowFn = deps.now || (() => Date.now());
  const randomCode = deps.randomCode || defaultRandomCode;
  const newId = deps.newId || (() => crypto.randomBytes(8).toString("hex"));

  async function requireCompany(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const uid = request.auth.uid;
    const snap = await db.collection("users").doc(uid).get();
    const u = snap.exists ? snap.data() : {};
    if (u.accountType !== "PJ") throw new HttpsError("permission-denied", "Disponível apenas para contas de empresa.");
    return {uid, user: u};
  }

  const companyName = (u) => text(u.tradeName || u.fullName || u.companyName || "Empresa", 120);

  async function declaredScope12(uid, year) {
    const snap = await db.collection("emission_declarations").where("companyId", "==", uid).get();
    return snap.docs.map((d) => d.data()).filter((x) => x.year === year && (x.scope === 1 || x.scope === 2))
      .reduce((s, x) => s + (Number(x.tco2e) || 0), 0);
  }

  async function offsetsTons(uid, year) {
    const [a, b] = await Promise.all([
      db.collection("carbon_offsets").where("userId", "==", uid).get(),
      db.collection("carbon_offsets").where("companyId", "==", uid).get(),
    ]);
    const seen = new Map();
    for (const d of [...a.docs, ...b.docs]) seen.set(d.id, d.data());
    let kg = 0;
    for (const x of seen.values()) {
      const c = x.createdAt;
      const ms = c && c.toDate ? c.toDate().getTime() : (c instanceof Date ? c.getTime() : Number(c));
      if (Number.isFinite(ms) && new Date(ms).getUTCFullYear() !== year) continue;
      kg += Number(x.offsetAmountKg) || 0;
    }
    return kg / 1000;
  }

  async function getProductHub(request) {
    const {uid, user} = await requireCompany(request);
    const year = Number(request.data && request.data.year) || new Date(nowFn()).getUTCFullYear();
    const [fpSnap, batchSnap, decSnap, purSnap] = await Promise.all([
      db.collection("product_footprints").where("companyId", "==", uid).get(),
      db.collection("production_batches").where("companyId", "==", uid).get(),
      db.collection("product_declarations").where("companyId", "==", uid).get(),
      db.collection("material_purchases").where("companyId", "==", uid).get(),
    ]);
    const products = fpSnap.docs.map((d) => ({id: d.id, ...d.data()})).map((p) => ({
      id: p.id, name: p.name, sku: p.sku, nfeUnit: p.nfeUnit, unitsPerNfeUnit: p.unitsPerNfeUnit, version: p.version,
      unitKg: p.unitKg, quality: p.quality, qualityLabel: p.qualityLabel, archived: !!p.archived, lossPct: p.lossPct,
      materials: p.materials, energy: p.energy, otherKg: p.otherKg, otherNote: p.otherNote, evidence: p.evidence,
      shareComposition: !!p.shareComposition, breakdown: p.breakdown,
    })).sort((a, b) => a.name.localeCompare(b.name));

    const decByChave = new Map();
    for (const d of decSnap.docs) {
      const x = d.data();
      if (x.status === "active") decByChave.set(x.chave, formatCode(d.id));
    }
    const all = batchSnap.docs.map((d) => ({id: d.id, ...d.data()}));
    const summary = summarize(all);
    const inv = new Map();
    for (const b of all) {
      const g = inv.get(b.chave) || {
        chave: b.chave, invoiceNumber: b.invoiceNumber, buyerName: b.buyerName, buyerCnpj: b.buyerCnpj || "",
        issuedDay: b.issuedDay, units: 0, totalKg: 0, items: [], active: 0, voided: 0,
      };
      if (b.status === "active") {
        g.units += b.quantity; g.totalKg += b.totalKg; g.active += 1;
      } else {
        g.voided += 1;
      }
      g.items.push({productName: b.productName, quantity: b.quantity, unitKg: b.unitKg, totalKg: b.totalKg, status: b.status, quality: b.quality});
      inv.set(b.chave, g);
    }
    const invoices = [...inv.values()].map((g) => ({
      ...g, totalKg: round(g.totalKg, 3), declarationCode: decByChave.get(g.chave) || null,
    })).sort((a, b) => String(b.issuedDay).localeCompare(String(a.issuedDay))).slice(0, 200);

    const purchases = purSnap.docs.map((d) => d.data());
    const [scope12, companyFactors, offsetsT] = await Promise.all([declaredScope12(uid, year), loadCompanyFactors(uid), offsetsTons(uid, year)]);
    const upstream = buildUpstream(year, purchases, companyFactors);
    const triage = buildTriage({upstream, scope12T: scope12, offsetsT, hasSales: summary.batches > 0});
    return {
      factors: FACTORS, boundary: BOUNDARY, disclaimer: DISCLAIMER, maxProducts: MAX_PRODUCTS, year,
      companyCnpjOk: isValidCnpj(user.cnpj), products, invoices, summary,
      massBalance: massBalance(year, purchases, all), reconciliation: reconciliation(year, all, scope12),
      purchasesCount: purchases.length, upstream, triage, catalog: publicCatalog(), libraries: libraryMeta(), companyFactors,
    };
  }

  async function saveProductFootprint(request) {
    const {uid} = await requireCompany(request);
    const data = (request && request.data) || {};
    const fp = sanitizeFootprint(data);
    const calc = computeFootprint(fp);
    const mine = await db.collection("product_footprints").where("companyId", "==", uid).get();
    const dupSku = mine.docs.find((d) => d.data().sku === fp.sku && d.id !== text(data.id, 40));
    if (dupSku) bad("Já existe um produto com esse código. Edite o existente.");
    let id = text(data.id, 40);
    let version = 1;
    if (id) {
      const prev = mine.docs.find((d) => d.id === id);
      if (!prev) throw new HttpsError("not-found", "Produto não encontrado.");
      version = Number(prev.data().version || 1) + 1;
    } else {
      if (mine.size >= MAX_PRODUCTS) throw new HttpsError("resource-exhausted", `Limite de ${MAX_PRODUCTS} produtos.`);
      id = `p_${newId()}`;
    }
    await db.collection("product_footprints").doc(id).set({
      companyId: uid, ...fp, version, unitKg: calc.unitKg, factoryKgPerUnit: calc.factoryKgPerUnit, breakdown: calc.breakdown,
      quality: calc.quality, qualityLabel: calc.qualityLabel, verified: false, factorsVersion: FACTORS.version,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return {id, version, unitKg: calc.unitKg, breakdown: calc.breakdown, quality: calc.quality, qualityLabel: calc.qualityLabel};
  }

  async function loadCompanyFactors(uid) {
    const snap = await db.collection("material_factors").doc(uid).get();
    return snap.exists && snap.data().factors ? snap.data().factors : {};
  }

  // Fator próprio por categoria de material. Sempre com fonte; kgPerKg null remove.
  // Alternativa: libraryId escolhe uma referência da biblioteca com licença (valor e fonte vêm do servidor).
  async function saveMaterialFactor(request) {
    const {uid} = await requireCompany(request);
    const d = (request && request.data) || {};
    const category = text(d.category, 40);
    const cat = categoryOf(category);
    if (cat.id !== category || cat.fuel) bad("Categoria de material inválida.");
    const current = await loadCompanyFactors(uid);
    const next = {...current};
    const atIso = new Date(nowFn()).toISOString();
    if (d.libraryId) {
      const e = factorLibrary.entry(text(d.libraryId, 60));
      if (!e || e.categoryId !== category) bad("Referência da biblioteca inválida para esta categoria.");
      next[category] = {kgPerKg: round(e.primaryKgPerKg, 5), source: factorLibrary.sourceText(e), libraryId: e.id, updatedAtIso: atIso};
    } else if (d.kgPerKg === null || d.kgPerKg === undefined || d.kgPerKg === "") {
      delete next[category];
    } else {
      const kgPerKg = inRange(d.kgPerKg, 0, 1000, "Fator (kg CO₂e por kg)");
      const source = text(d.source, 200);
      if (source.length < 3) bad("Informe a fonte do fator (certificado do fornecedor, base de dados, ficha técnica).");
      next[category] = {kgPerKg: round(kgPerKg, 4), source, updatedAtIso: atIso};
    }
    await db.collection("material_factors").doc(uid).set({companyId: uid, factors: next, updatedAt: FieldValue.serverTimestamp()});
    return {ok: true, factors: next};
  }

  // Lê o XML e grava o que for da empresa. Idempotente por chave de acesso.
  async function importNfeXml(request) {
    const {uid, user} = await requireCompany(request);
    const myCnpj = digits(user.cnpj);
    if (!isValidCnpj(myCnpj)) bad("O CNPJ da sua empresa não está cadastrado ou é inválido. Complete o cadastro antes de importar notas.");
    const nfe = parseNfe(request.data && request.data.xml);
    const isSale = nfe.emitCnpj === myCnpj;
    const isPurchase = nfe.destCnpj === myCnpj;
    if (isSale === isPurchase) {
      throw new HttpsError("permission-denied", "Esta nota não pertence à sua empresa: o CNPJ do emitente (venda) ou do destinatário (compra) precisa ser o CNPJ cadastrado.");
    }
    const atIso = new Date(nowFn()).toISOString();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(nfe.issuedDay)) bad("Data de emissão da nota inválida.");
    if (Date.parse(nfe.issuedDay) > nowFn() + 24 * 3600 * 1000) bad("A nota tem data futura.");

    if (isPurchase) return importPurchase(uid, nfe, atIso);
    if (!isValidCnpj(nfe.destCnpj)) {
      bad("Esta nota de venda é para pessoa física ou sem CNPJ de destino. A declaração de pegada é para compradores empresa.");
    }
    return importSale(uid, nfe, atIso);
  }

  async function importSale(uid, nfe, atIso) {
    const prodSnap = await db.collection("product_footprints").where("companyId", "==", uid).get();
    const bySku = new Map(prodSnap.docs.map((d) => [d.data().sku, {id: d.id, ...d.data()}]));
    const matched = [];
    const unmatched = [];
    for (const it of nfe.items) {
      const p = bySku.get(it.codigo);
      if (!p) {
        unmatched.push({codigo: it.codigo, descricao: it.descricao, qtd: it.qtd, unidade: it.unidade, reason: "sem_ficha"});
      } else if (p.archived) {
        unmatched.push({codigo: it.codigo, descricao: it.descricao, qtd: it.qtd, unidade: it.unidade, reason: "arquivado"});
      } else if (p.nfeUnit && it.unidade !== p.nfeUnit) {
        unmatched.push({codigo: it.codigo, descricao: it.descricao, qtd: it.qtd, unidade: it.unidade, reason: "unidade_diferente"});
      } else if (!Number.isFinite(it.qtd) || it.qtd <= 0) {
        unmatched.push({codigo: it.codigo, descricao: it.descricao, qtd: it.qtd, unidade: it.unidade, reason: "quantidade_invalida"});
      } else {
        matched.push({it, p});
      }
    }
    if (matched.length > MAX_MATCHED_ITEMS) bad(`Nota com mais de ${MAX_MATCHED_ITEMS} itens com ficha. Divida em mais de um envio.`);

    // Várias linhas do mesmo produto na mesma nota somam num lote só.
    const grouped = new Map();
    for (const m of matched) {
      const g = grouped.get(m.p.id) || {p: m.p, qty: 0};
      g.qty += m.it.qtd * (m.p.unitsPerNfeUnit || 1);
      grouped.set(m.p.id, g);
    }

    const imported = [];
    const duplicates = [];
    await db.runTransaction(async (tx) => {
      const headRef = db.collection("production_chain_heads").doc(uid);
      const entries = [...grouped.values()].map((g) => ({
        ...g, batchId: `${uid}_${nfe.chave}_${g.p.id}`.slice(0, 160),
      }));
      const [headSnap, ...batchSnaps] = await Promise.all([tx.get(headRef), ...entries.map((e) => tx.get(db.collection("production_batches").doc(e.batchId)))]);
      let head = headSnap.exists ? headSnap.data() : null;
      entries.forEach((e, k) => {
        if (batchSnaps[k].exists && batchSnaps[k].data().status === "active") {
          duplicates.push({productName: e.p.name});
          return;
        }
        const quantity = Math.round(e.qty);
        if (quantity < 1) return;
        const totalKg = round(e.p.unitKg * quantity, 3);
        const snapshot = {
          companyId: uid, batchId: e.batchId, chave: nfe.chave, invoiceNumber: nfe.numero, issuedDay: nfe.issuedDay,
          productId: e.p.id, productName: e.p.name, productVersion: e.p.version, sku: e.p.sku,
          buyerName: nfe.destName, buyerCnpj: nfe.destCnpj, quantity, unitKg: e.p.unitKg, totalKg, quality: e.p.quality,
          factoryKgPerUnit: e.p.factoryKgPerUnit || 0, breakdown: e.p.breakdown, shareComposition: !!e.p.shareComposition,
          materials: e.p.materials.map((m) => ({name: m.name, kind: m.kind, massKg: m.massKg, factor: m.factor, mode: m.mode, source: m.source})),
          energy: e.p.energy, otherKg: e.p.otherKg, lossPct: e.p.lossPct, factorsVersion: e.p.factorsVersion || FACTORS.version,
        };
        const seq = head ? head.lastSeq + 1 : 1;
        const prevHash = head ? head.lastHash : GENESIS;
        const hash = eventHash({prevHash, seq, type: "batch", actorUid: uid, atIso, refId: e.batchId, dataJson: canonical(snapshot)});
        tx.set(db.collection("production_events").doc(eventId(uid, seq)), {
          companyId: uid, seq, prevHash, hash, type: "batch", actorUid: uid, atIso, refId: e.batchId, dataJson: canonical(snapshot),
        });
        tx.set(db.collection("production_batches").doc(e.batchId), {
          ...snapshot, status: "active", eventSeq: seq, eventHash: hash, createdAt: FieldValue.serverTimestamp(),
        });
        head = {lastSeq: seq, lastHash: hash};
        imported.push({batchId: e.batchId, productName: e.p.name, quantity, unitKg: e.p.unitKg, totalKg, quality: e.p.quality});
      });
      if (imported.length) tx.set(headRef, head);
    });
    return {
      kind: "venda", numero: nfe.numero, chave: nfe.chave, buyerName: nfe.destName, imported, unmatched, duplicates,
      totalKg: round(imported.reduce((s, x) => s + x.totalKg, 0), 3),
    };
  }

  async function importPurchase(uid, nfe, atIso) {
    const companyFactors = await loadCompanyFactors(uid);
    const picked = [];
    const ignored = [];
    for (const it of nfe.items) {
      const category = classifyNcm(it.ncm);
      if (!category) {
        ignored.push({codigo: it.codigo, descricao: it.descricao, reason: "servico"});
        continue;
      }
      let kg = null;
      if (it.unidade === "KG") kg = it.qtd;
      else if (it.unidade === "T" || it.unidade === "TON") kg = it.qtd * 1000;
      else if (it.unidade === "G") kg = it.qtd / 1000;
      if (!Number.isFinite(kg) || kg <= 0) kg = null;
      picked.push({it, category, kg: kg === null ? null : round(kg, 3)});
    }
    if (picked.length > 200) bad("Nota de compra com itens demais para um envio (máx. 200 itens de material).");
    const imported = [];
    const duplicates = [];
    await db.runTransaction(async (tx) => {
      const headRef = db.collection("production_chain_heads").doc(uid);
      const ids = picked.map((p) => `${uid}_${nfe.chave}_${p.it.nItem}`.slice(0, 160));
      const [headSnap, ...snaps] = await Promise.all([tx.get(headRef), ...ids.map((id) => tx.get(db.collection("material_purchases").doc(id)))]);
      let head = headSnap.exists ? headSnap.data() : null;
      picked.forEach((p, k) => {
        if (snaps[k].exists) {
          duplicates.push({descricao: p.it.descricao});
          return;
        }
        const rec = {
          companyId: uid, chave: nfe.chave, invoiceNumber: nfe.numero, issuedDay: nfe.issuedDay, nItem: p.it.nItem,
          supplierCnpj: nfe.emitCnpj, supplierName: nfe.emitName, ncm: p.it.ncm, descricao: p.it.descricao,
          category: p.category, kg: p.kg, qtd: Number.isFinite(p.it.qtd) ? p.it.qtd : null, unidade: p.it.unidade,
        };
        const seq = head ? head.lastSeq + 1 : 1;
        const prevHash = head ? head.lastHash : GENESIS;
        const hash = eventHash({prevHash, seq, type: "purchase", actorUid: uid, atIso, refId: ids[k], dataJson: canonical(rec)});
        tx.set(db.collection("production_events").doc(eventId(uid, seq)), {
          companyId: uid, seq, prevHash, hash, type: "purchase", actorUid: uid, atIso, refId: ids[k], dataJson: canonical(rec),
        });
        tx.set(db.collection("material_purchases").doc(ids[k]), {...rec, eventSeq: seq, eventHash: hash, createdAt: FieldValue.serverTimestamp()});
        head = {lastSeq: seq, lastHash: hash};
        const cat = categoryOf(p.category);
        const f = cat.fuel ? null : effectiveFactor(p.category, companyFactors);
        imported.push({
          descricao: p.it.descricao, category: p.category, categoryLabel: cat.label, kg: p.kg,
          note: cat.fuel ? "combustivel" : (p.kg === null ? "sem_massa" : (f ? null : "sem_fator")),
        });
      });
      if (imported.length) tx.set(headRef, head);
    });
    return {
      kind: "compra", numero: nfe.numero, chave: nfe.chave, supplierName: nfe.emitName, imported, ignored, duplicates,
      totalKg: round(imported.reduce((s, x) => s + (x.kg || 0), 0), 3),
    };
  }

  async function voidInvoice(request) {
    const {uid} = await requireCompany(request);
    const d = (request && request.data) || {};
    const chave = digits(d.chave);
    const reason = text(d.reason, 200);
    if (chave.length !== 44) bad("Chave de acesso inválida.");
    if (reason.length < 3) bad("Explique o motivo da anulação.");
    const snap = await db.collection("production_batches").where("companyId", "==", uid).where("chave", "==", chave).get();
    const active = snap.docs.filter((x) => x.data().status === "active");
    if (active.length === 0) throw new HttpsError("not-found", "Nenhum lote ativo para essa nota.");
    const atIso = new Date(nowFn()).toISOString();
    await db.runTransaction(async (tx) => {
      const headRef = db.collection("production_chain_heads").doc(uid);
      const [hs] = await Promise.all([tx.get(headRef), ...active.map((a) => tx.get(a.ref))]);
      let head = hs.exists ? hs.data() : null;
      for (const a of active) {
        const seq = head ? head.lastSeq + 1 : 1;
        const prevHash = head ? head.lastHash : GENESIS;
        const dataJson = canonical({batchId: a.id, reason});
        const hash = eventHash({prevHash, seq, type: "void", actorUid: uid, atIso, refId: a.id, dataJson});
        tx.set(db.collection("production_events").doc(eventId(uid, seq)), {
          companyId: uid, seq, prevHash, hash, type: "void", actorUid: uid, atIso, refId: a.id, dataJson,
        });
        tx.update(a.ref, {status: "voided", voidReason: reason, voidedAtIso: atIso});
        head = {lastSeq: seq, lastHash: hash};
      }
      tx.set(headRef, head);
    });
    const decs = await db.collection("product_declarations").where("chave", "==", chave).get();
    for (const dc of decs.docs) {
      if (dc.data().companyId === uid && dc.data().status === "active") {
        await dc.ref.update({status: "revoked", revokedAtIso: atIso, revokedReason: "Nota anulada pelo fornecedor"});
      }
    }
    return {ok: true, voided: active.length};
  }

  async function createDeclaration(request) {
    const {uid, user} = await requireCompany(request);
    const chave = digits(request && request.data && request.data.chave);
    if (chave.length !== 44) bad("Chave de acesso inválida.");
    const snap = await db.collection("production_batches").where("companyId", "==", uid).where("chave", "==", chave).get();
    const batches = snap.docs.map((x) => ({id: x.id, ...x.data()})).filter((b) => b.status === "active")
      .sort((a, b) => a.eventSeq - b.eventSeq);
    if (batches.length === 0) throw new HttpsError("not-found", "Nota sem lotes ativos.");
    const ids = batches.map((b) => b.id).sort().join("|");

    const existing = await db.collection("product_declarations").where("chave", "==", chave).get();
    const mine = existing.docs.filter((x) => x.data().companyId === uid && x.data().status === "active");
    const same = mine.find((x) => x.data().batchKey === ids);
    if (same) return {code: formatCode(same.id), reused: true, declaration: publicView(same.data())};
    const atIso = new Date(nowFn()).toISOString();
    for (const old of mine) await old.ref.update({status: "revoked", revokedAtIso: atIso, revokedReason: "Substituída por nova versão da nota"});

    let id = null;
    for (let tries = 0; tries < 5 && !id; tries++) {
      const cand = randomCode();
      const taken = await db.collection("product_declarations").doc(cand).get();
      if (!taken.exists) id = cand;
    }
    if (!id) throw new HttpsError("internal", "Não foi possível gerar o código. Tente de novo.");
    const first = batches[0];
    const items = batches.map((b) => {
      const it = {
        batchId: b.id, productName: b.productName, productVersion: b.productVersion, quantity: b.quantity, unitKg: b.unitKg,
        totalKg: b.totalKg, quality: b.quality, qualityLabel: qualityLabel(b.quality), eventSeq: b.eventSeq, eventHash: b.eventHash,
        breakdown: {materialsKg: b.breakdown.materialsKg, energyKg: b.breakdown.energyKg, otherKg: b.breakdown.otherKg},
      };
      if (b.shareComposition) it.composition = b.materials.map((m) => ({name: m.name, massKg: m.massKg, factor: m.factor, source: m.source}));
      return it;
    });
    const decl = {
      companyId: uid, chave, batchKey: ids, status: "active", issuedAtIso: atIso, issuedDay: first.issuedDay,
      supplierName: companyName(user), supplierCnpj: digits(user.cnpj), buyerName: first.buyerName, invoiceNumber: first.invoiceNumber,
      totalKg: round(batches.reduce((s, b) => s + b.totalKg, 0), 3), totalUnits: batches.reduce((s, b) => s + b.quantity, 0),
      items, factorsVersion: first.factorsVersion, boundary: BOUNDARY, disclaimer: DISCLAIMER,
    };
    await db.collection("product_declarations").doc(id).set(decl);
    return {code: formatCode(id), reused: false, replaced: mine.length > 0, declaration: publicView(decl)};
  }

  async function revokeDeclaration(request) {
    const {uid} = await requireCompany(request);
    const id = normalizeCode(request && request.data && request.data.code);
    const ref = db.collection("product_declarations").doc(id);
    const s = await ref.get();
    if (!s.exists || s.data().companyId !== uid) throw new HttpsError("not-found", "Declaração não encontrada.");
    if (s.data().status !== "active") return {ok: true};
    await ref.update({status: "revoked", revokedAtIso: new Date(nowFn()).toISOString(), revokedReason: "Revogada pelo fornecedor"});
    return {ok: true};
  }

  // Núcleo da verificação pública (sem autenticação). Só devolve campos públicos.
  async function verifyDeclarationCore(rawCode) {
    const id = normalizeCode(rawCode);
    const notFound = {status: 404, body: {found: false, message: "Código não encontrado. Confira o código recebido do fornecedor."}};
    if (id.length !== 12) return notFound;
    const snap = await db.collection("product_declarations").doc(id).get();
    if (!snap.exists) return notFound;
    const x = snap.data();
    const body = {found: true, code: formatCode(id), status: x.status, declaration: publicView(x)};
    if (x.status !== "active") {
      body.message = "Esta declaração foi revogada ou substituída pelo fornecedor e não deve ser usada.";
      return {status: 200, body};
    }
    const evSnap = await db.collection("production_events").where("companyId", "==", x.companyId).get();
    const events = evSnap.docs.map((d) => d.data()).sort((a, b) => a.seq - b.seq);
    const headSnap = await db.collection("production_chain_heads").doc(x.companyId).get();
    const chain = verifyChain(events, headSnap.exists ? headSnap.data() : null);
    let allMatch = true;
    for (const it of x.items) {
      const ev = events.find((e) => e.seq === it.eventSeq && e.type === "batch");
      let ok = !!ev && ev.hash === it.eventHash && ev.refId === it.batchId;
      if (ok) {
        try {
          const sn = JSON.parse(ev.dataJson);
          ok = sn.totalKg === it.totalKg && sn.quantity === it.quantity && sn.unitKg === it.unitKg && sn.chave === x.chave;
        } catch (e) {
          ok = false;
        }
      }
      const b = await db.collection("production_batches").doc(it.batchId).get();
      if (!ok || !b.exists || b.data().status !== "active") allMatch = false;
    }
    body.integrity = {chainOk: chain.ok, itemsOk: allMatch, ok: chain.ok && allMatch, headSeq: chain.headSeq || null};
    if (!body.integrity.ok) body.message = "Atenção: a verificação de integridade não confere. Peça ao fornecedor uma nova declaração.";
    return {status: 200, body};
  }

  return {
    getProductHub, saveProductFootprint, saveMaterialFactor, importNfeXml, voidInvoice, createDeclaration, revokeDeclaration,
    verifyDeclarationCore,
  };
}

function createProductFunctions(deps) {
  const h = createProductHandlers(deps);
  const opts = {region: "southamerica-east1", memory: "512MiB"};
  return {
    getProductHub: onCall(opts, (r) => h.getProductHub(r)),
    saveProductFootprint: onCall(opts, (r) => h.saveProductFootprint(r)),
    saveMaterialFactor: onCall(opts, (r) => h.saveMaterialFactor(r)),
    importNfeXml: onCall({...opts, memory: "1GiB", timeoutSeconds: 120}, (r) => h.importNfeXml(r)),
    voidInvoice: onCall(opts, (r) => h.voidInvoice(r)),
    createDeclaration: onCall(opts, (r) => h.createDeclaration(r)),
    revokeDeclaration: onCall(opts, (r) => h.revokeDeclaration(r)),
    verifyDeclaration: onRequest({region: "southamerica-east1", memory: "256MiB", cors: true}, async (req, res) => {
      if (req.method !== "GET") {
        res.status(405).json({found: false, message: "Use GET."});
        return;
      }
      try {
        const out = await h.verifyDeclarationCore(req.query.code);
        res.set("Cache-Control", "no-store");
        res.status(out.status).json(out.body);
      } catch (e) {
        res.status(500).json({found: false, message: "Falha ao verificar. Tente de novo em instantes."});
      }
    }),
  };
}

module.exports = {
  createProductHandlers, createProductFunctions, sanitizeFootprint, computeFootprint, parseNfe, isValidCnpj,
  summarize, massBalance, reconciliation, buildUpstream, buildTriage, normalizeCode, formatCode, FACTORS, BOUNDARY, DISCLAIMER,
  publicBase, publicView,
};
