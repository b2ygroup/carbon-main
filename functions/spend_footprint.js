// functions/spend_footprint.js
//
// Extrato de Carbono: estimativa da pegada a partir do GASTO (cartão e Pix para pessoa jurídica).
//
// O que é: método por gasto (spend-based). Multiplica o valor de cada transação pelo fator
// da categoria do estabelecimento (MCC). É ESTIMATIVA, sem medição direta: o rótulo de
// qualidade do dado é sempre "estimado_por_gasto".
//
// Regras:
//  - Funções puras e determinísticas: mesma entrada, mesma saída. Nada de relógio nem rede.
//  - Valores em centavos inteiros (nada de ponto flutuante para dinheiro).
//  - Os fatores vêm de arquivo com fonte registrada (factor_data/spend_reference.json). Nada é
//    digitado de memória. Enquanto a tabela oficial não for importada e validada, o modo
//    "production" RECUSA calcular. O modo "sandbox" usa valores ilustrativos e marca o resultado.
//  - Pix para pessoa física fica fora do escopo (sem categoria de consumo identificável).
//  - Estorno (valor negativo) reduz o total. Repetir o mesmo id de transação não soma de novo.

"use strict";

const reference = require("./factor_data/spend_reference.json");
const sandbox = require("./factor_data/spend_sandbox.json");

const MAX_BATCH = 1000;
const MAX_AMOUNT_CENTS = 100000000000; // R$ 1 bilhão por transação: acima disso é erro de dado.
const CHANNELS = ["card_debit", "card_credit", "pix_pj", "pix_pf"];
const QUALITY = "estimado_por_gasto";
const BOUNDARY = "Estimativa por gasto: valor da transação × fator da categoria do estabelecimento. " +
  "Não é medição direta nem inventário verificado.";

// Categoria a partir do MCC (ISO 18245). Faixas e códigos de uso comum; o que não casa vai para "outros".
const MCC_RULES = [
  {categoryId: "transporte_aereo", test: (m) => (m >= 3000 && m <= 3299) || m === 4511 || m === 4582},
  {categoryId: "hospedagem", test: (m) => (m >= 3500 && m <= 3999) || m === 7011 || m === 7012},
  {categoryId: "transporte_terrestre", test: (m) => [4011, 4111, 4112, 4121, 4131, 4784, 7512, 7513].includes(m)},
  {categoryId: "combustivel", test: (m) => m === 5541 || m === 5542 || m === 5983},
  {categoryId: "alimentacao", test: (m) => [5411, 5422, 5441, 5451, 5462, 5499].includes(m)},
  {categoryId: "restaurantes", test: (m) => [5811, 5812, 5813, 5814].includes(m)},
  {categoryId: "energia_servicos", test: (m) => m === 4900 || m === 4814 || m === 4899},
  {categoryId: "servicos", test: (m) => (m >= 7200 && m <= 7999) || (m >= 8000 && m <= 8999) || [6300, 6411].includes(m)},
  {categoryId: "varejo", test: (m) => (m >= 5000 && m <= 5999)},
];

// Pix PJ sem MCC: divisão da CNAE (2 primeiros dígitos) do recebedor, quando o banco enviar.
const CNAE_DIV_RULES = [
  {categoryId: "energia_servicos", test: (d) => d === 35 || d === 36},
  {categoryId: "transporte_terrestre", test: (d) => d === 49},
  {categoryId: "transporte_aereo", test: (d) => d === 51},
  {categoryId: "hospedagem", test: (d) => d === 55},
  {categoryId: "restaurantes", test: (d) => d === 56},
  {categoryId: "varejo", test: (d) => d >= 45 && d <= 47},
  {categoryId: "servicos", test: (d) => d >= 58 && d <= 96},
];

class SpendError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

function tableFor(mode) {
  if (mode === "sandbox") return {lib: sandbox, illustrative: true};
  if (mode === "production") {
    if (reference.status !== "validada" || !reference.entries.length) {
      throw new SpendError("factors_not_validated",
          "A tabela oficial de fatores por gasto ainda não foi importada e validada. O ambiente de produção não calcula.");
    }
    return {lib: reference, illustrative: false};
  }
  throw new SpendError("invalid_mode", "Modo inválido: use sandbox ou production.");
}

function categoryOf(tx) {
  if (tx.mcc !== undefined && tx.mcc !== null && tx.mcc !== "") {
    const m = Number(tx.mcc);
    if (Number.isInteger(m) && m >= 0 && m <= 9999) {
      const r = MCC_RULES.find((x) => x.test(m));
      return {categoryId: r ? r.categoryId : "outros", by: "mcc"};
    }
  }
  if (tx.counterpartyCnae !== undefined && tx.counterpartyCnae !== null && tx.counterpartyCnae !== "") {
    const digits = String(tx.counterpartyCnae).replace(/\D/g, "");
    if (digits.length >= 2) {
      const d = Number(digits.slice(0, 2));
      const r = CNAE_DIV_RULES.find((x) => x.test(d));
      return {categoryId: r ? r.categoryId : "outros", by: "cnae"};
    }
  }
  return {categoryId: "outros", by: "default"};
}

function round6(n) {
  return Math.round(n * 1e6) / 1e6;
}

function validateTx(tx, i) {
  if (!tx || typeof tx !== "object") throw new SpendError("invalid_transaction", `Transação ${i}: formato inválido.`);
  const id = typeof tx.id === "string" ? tx.id.trim() : "";
  if (!id || id.length > 80) throw new SpendError("invalid_transaction", `Transação ${i}: "id" obrigatório (até 80 caracteres).`);
  if (!Number.isInteger(tx.amountCents)) throw new SpendError("invalid_transaction", `Transação ${id}: "amountCents" deve ser inteiro (centavos).`);
  if (Math.abs(tx.amountCents) > MAX_AMOUNT_CENTS) throw new SpendError("invalid_transaction", `Transação ${id}: valor fora do limite.`);
  if (tx.currency !== undefined && tx.currency !== "BRL") throw new SpendError("invalid_transaction", `Transação ${id}: só BRL é aceito.`);
  if (!CHANNELS.includes(tx.channel)) throw new SpendError("invalid_transaction", `Transação ${id}: "channel" deve ser ${CHANNELS.join(", ")}.`);
  return id;
}

// Uma transação. Retorna sempre um objeto; transações fora do escopo voltam com included:false.
function estimateTransaction(tx, {mode}) {
  const id = validateTx(tx, 0);
  const {lib, illustrative} = tableFor(mode);
  if (tx.channel === "pix_pf") {
    return {id, included: false, reason: "pix_pf_fora_do_escopo", kgCO2e: 0, illustrative};
  }
  const cat = categoryOf(tx);
  const factor = lib.entries.find((e) => e.categoryId === cat.categoryId) ||
    lib.entries.find((e) => e.categoryId === "outros");
  if (!factor) throw new SpendError("factor_missing", `Sem fator para a categoria ${cat.categoryId}.`);
  const kg = round6((tx.amountCents / 100) * factor.kgPerBRL);
  return {
    id, included: true, categoryId: factor.categoryId, classifiedBy: cat.by, factorId: factor.id,
    kgPerBRL: factor.kgPerBRL, kgCO2e: kg, quality: QUALITY, illustrative,
  };
}

function methodology(mode) {
  const {lib, illustrative} = tableFor(mode);
  return {
    libraryId: lib.libraryId, version: lib.version, status: lib.status, illustrative, quality: QUALITY, boundary: BOUNDARY,
    note: lib.note,
  };
}

// Lote: id repetido conta uma vez (idempotência); as repetidas voltam como duplicate.
function estimateBatch(transactions, {mode}) {
  if (!Array.isArray(transactions) || !transactions.length) throw new SpendError("invalid_request", "Envie ao menos uma transação.");
  if (transactions.length > MAX_BATCH) throw new SpendError("batch_too_large", `No máximo ${MAX_BATCH} transações por chamada.`);
  const seen = new Set();
  const results = [];
  for (let i = 0; i < transactions.length; i++) {
    const tx = transactions[i];
    const id = validateTx(tx, i);
    if (seen.has(id)) {
      results.push({id, included: false, reason: "duplicada", kgCO2e: 0, illustrative: tableFor(mode).illustrative});
      continue;
    }
    seen.add(id);
    results.push(estimateTransaction(tx, {mode}));
  }
  return results;
}

// Dicas por categoria: texto qualitativo, SEM números (nenhum percentual de redução é prometido).
const TIPS = {
  combustivel: "Agrupar trajetos, manter os pneus calibrados e, quando der, usar transporte coletivo ou carona costuma reduzir o combustível usado.",
  transporte_aereo: "Voos diretos e menos viagens curtas por avião tendem a emitir menos. Para reuniões, vale avaliar a opção remota.",
  transporte_terrestre: "Trocar parte das corridas por transporte coletivo, bicicleta ou caminhada reduz a emissão do deslocamento.",
  alimentacao: "Planejar as compras para evitar desperdício de comida ajuda, porque o alimento jogado fora carrega a pegada de quem o produziu.",
  restaurantes: "Pratos com menos carne vermelha e porções que não sobram costumam ter pegada menor.",
  hospedagem: "Hospedagens que informam práticas de energia e água, e estadias mais longas em menos destinos, ajudam a reduzir.",
  energia_servicos: "Reduzir o consumo nos horários de pico e revisar equipamentos antigos costuma baixar a conta e a emissão.",
  varejo: "Comprar menos e escolher itens duráveis ou de segunda mão reduz a pegada do consumo.",
  servicos: "Serviços têm pegada menor por real gasto; foque nas categorias maiores do extrato.",
  outros: "Revise as compras sem categoria definida: elas podem esconder gastos de maior pegada.",
};

// Meta de carbono do cliente (definida pelo banco ou pelo cliente): quanto já usou do limite do período.
// Faixas: abaixo de 80% = "dentro"; de 80% a 100% = "atencao"; acima de 100% = "estourou".
const BUDGET_WARN_RATIO = 0.8;
function budgetStatus(usedKg, limitKg) {
  if (typeof limitKg !== "number" || !Number.isFinite(limitKg) || limitKg <= 0 || limitKg > 1e9) {
    throw new SpendError("invalid_budget", "budgetKg deve ser um número maior que zero.");
  }
  const used = round6(usedKg);
  const ratio = used / limitKg;
  return {
    limitKg, usedKg: used, remainingKg: round6(Math.max(0, limitKg - used)),
    usedPercent: Math.round(ratio * 1000) / 10,
    status: ratio > 1 ? "estourou" : ratio >= BUDGET_WARN_RATIO ? "atencao" : "dentro",
  };
}

// Comparativo entre dois extratos (período atual × anterior). Puro: recebe os dois extratos já calculados.
function compareStatements(current, previous) {
  const prevBy = new Map(previous.categories.map((c) => [c.categoryId, c.kgCO2e]));
  const curBy = new Map(current.categories.map((c) => [c.categoryId, c.kgCO2e]));
  const ids = [...new Set([...curBy.keys(), ...prevBy.keys()])];
  const byCategory = ids.map((id) => {
    const cur = curBy.get(id) || 0;
    const prev = prevBy.get(id) || 0;
    return {categoryId: id, currentKg: cur, previousKg: prev, deltaKg: round6(cur - prev)};
  }).sort((a, b) => Math.abs(b.deltaKg) - Math.abs(a.deltaKg) || a.categoryId.localeCompare(b.categoryId));
  const delta = round6(current.totalKgCO2e - previous.totalKgCO2e);
  return {
    currentKg: current.totalKgCO2e,
    previousKg: previous.totalKgCO2e,
    deltaKg: delta,
    deltaPercent: previous.totalKgCO2e > 0 ? Math.round((delta / previous.totalKgCO2e) * 1000) / 10 : null,
    direction: delta > 0 ? "subiu" : delta < 0 ? "caiu" : "igual",
    byCategory,
  };
}

// Extrato do período: soma por categoria, total e sugestão de compensação.
function buildStatement(transactions, {mode, budgetKg} = {}) {
  const results = estimateBatch(transactions, {mode});
  const byCat = new Map();
  let total = 0;
  let spentCents = 0;
  const excluded = {};
  const amountById = new Map();
  for (const t of transactions) {
    const k = t.id.trim();
    if (!amountById.has(k)) amountById.set(k, t.amountCents);
  }
  for (const r of results) {
    if (!r.included) {
      excluded[r.reason] = (excluded[r.reason] || 0) + 1;
      continue;
    }
    total = round6(total + r.kgCO2e);
    spentCents += amountById.get(r.id);
    const c = byCat.get(r.categoryId) || {categoryId: r.categoryId, kgCO2e: 0, spentCents: 0, transactions: 0};
    c.kgCO2e = round6(c.kgCO2e + r.kgCO2e);
    c.spentCents += amountById.get(r.id);
    c.transactions += 1;
    byCat.set(r.categoryId, c);
  }
  const categories = [...byCat.values()].sort((a, b) => b.kgCO2e - a.kgCO2e || a.categoryId.localeCompare(b.categoryId));
  const net = Math.max(0, total);
  return {
    totalKgCO2e: net,
    spentCents,
    includedCount: results.filter((r) => r.included).length,
    excluded,
    categories,
    // Compensar a partir de 1 kg: arredonda para cima em kg inteiro.
    suggestedOffsetKg: net > 0 ? Math.max(1, Math.ceil(net)) : 0,
    // Até 3 dicas, nas categorias de maior emissão do período (só categorias com emissão positiva).
    budget: budgetKg == null ? null : budgetStatus(net, budgetKg),
    insights: categories.filter((c) => c.kgCO2e > 0).slice(0, 3).map((c) => ({categoryId: c.categoryId, tip: TIPS[c.categoryId] || TIPS.outros})),
    methodology: methodology(mode),
  };
}

module.exports = {
  estimateTransaction, estimateBatch, buildStatement, compareStatements, budgetStatus, categoryOf, methodology, tableFor, SpendError,
  MAX_BATCH, CHANNELS, QUALITY,
};
