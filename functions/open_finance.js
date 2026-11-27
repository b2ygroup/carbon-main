// functions/open_finance.js
//
// Camada de ENTRADA de transações via Open Finance, independente de fornecedor.
//
// O que isto é: o desenho e a lógica (consentimento -> transações -> extrato de carbono), testados com um
// provedor simulado. O que isto NÃO é: uma conexão real com o Open Finance Brasil. Para conectar de verdade é
// preciso um provedor autorizado (instituição participante ou agregador licenciado) com contrato e chaves,
// e um adaptador que traduza a resposta dele para o formato canônico abaixo. Esse adaptador ainda não existe.
//
// Regras:
//  - Sem guardar transações: o fluxo busca, calcula e devolve o extrato. Nada é gravado aqui.
//  - Só calcula com consentimento AUTORIZADO e dentro da validade.
//  - Cliente identificado por código opaco (nunca CPF/CNPJ), como na API para bancos.
//  - Se a transação vier sem MCC, ela cai em "outros" e é contada em semMcc: não inventamos categoria.

"use strict";

const spend = require("./spend_footprint");

class OpenFinanceError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

const MAX_PERIOD_DAYS = 366;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

// Formato canônico que o adaptador de cada provedor deve entregar:
// {id, kind:"credit_card"|"debit_card"|"pix", amount: número em reais (compra positiva, estorno negativo),
//  mcc?: número, counterpartyDocType?: "CNPJ"|"CPF", date: "AAAA-MM-DD"}
function normalizeTransaction(raw) {
  if (!raw || typeof raw !== "object") throw new OpenFinanceError("invalid_transaction", "Transação inválida do provedor.");
  const cents = Math.round(Number(raw.amount) * 100);
  if (!Number.isFinite(cents)) throw new OpenFinanceError("invalid_transaction", `Valor inválido na transação ${raw.id}.`);
  let channel;
  if (raw.kind === "credit_card") channel = "card_credit";
  else if (raw.kind === "debit_card") channel = "card_debit";
  else if (raw.kind === "pix") channel = raw.counterpartyDocType === "CNPJ" ? "pix_pj" : "pix_pf";
  else throw new OpenFinanceError("invalid_transaction", `Tipo de transação não suportado: ${raw.kind}.`);
  const tx = {id: String(raw.id), amountCents: cents, channel};
  if (Number.isInteger(raw.mcc)) tx.mcc = raw.mcc;
  return tx;
}

function validDay(v) {
  return typeof v === "string" && DAY.test(v) && !Number.isNaN(Date.parse(`${v}T00:00:00Z`));
}

function createOpenFinanceCore({provider, now = () => Date.now()}) {
  if (!provider || typeof provider.createConsent !== "function") {
    throw new OpenFinanceError("provider_not_configured", "Nenhum provedor de Open Finance configurado.");
  }

  async function startConsent({customerRef, redirectUrl}) {
    if (typeof customerRef !== "string" || !/^[A-Za-z0-9_-]{1,64}$/.test(customerRef) || /^\d{11}$|^\d{14}$/.test(customerRef)) {
      throw new OpenFinanceError("invalid_customer_ref", "customerRef deve ser um código opaco, nunca CPF ou CNPJ.");
    }
    if (typeof redirectUrl !== "string" || !/^https:\/\//.test(redirectUrl)) {
      throw new OpenFinanceError("invalid_redirect", "redirectUrl deve usar https.");
    }
    return provider.createConsent({customerRef, redirectUrl});
  }

  async function statementFromConsent({consentId, from, to, mode, budgetKg, previousFrom, previousTo}) {
    if (!validDay(from) || !validDay(to) || from > to) throw new OpenFinanceError("invalid_period", "Período inválido (AAAA-MM-DD, from <= to).");
    const days = (Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86400000 + 1;
    if (days > MAX_PERIOD_DAYS) throw new OpenFinanceError("period_too_long", `Período máximo: ${MAX_PERIOD_DAYS} dias.`);
    const consent = await provider.getConsent(consentId);
    if (!consent || consent.status !== "AUTHORIZED") throw new OpenFinanceError("consent_not_authorized", "O cliente ainda não autorizou o acesso.");
    if (consent.expiresAt && Date.parse(consent.expiresAt) <= now()) throw new OpenFinanceError("consent_expired", "O consentimento expirou. Peça nova autorização ao cliente.");

    const load = async (f, t) => {
      const raws = await provider.listTransactions(consentId, {from: f, to: t});
      const txs = raws.map(normalizeTransaction);
      return {txs, semMcc: txs.filter((x) => x.mcc === undefined && x.channel !== "pix_pf").length};
    };
    const cur = await load(from, to);
    if (!cur.txs.length) return {customerRef: consent.customerRef, period: {from, to}, statement: null, empty: true, semMcc: 0, comparison: null};
    const statement = spend.buildStatement(cur.txs, {mode, budgetKg: budgetKg == null ? null : budgetKg});
    let comparison = null;
    if (previousFrom && previousTo) {
      const prev = await load(previousFrom, previousTo);
      if (prev.txs.length) comparison = spend.compareStatements(statement, spend.buildStatement(prev.txs, {mode}));
    }
    return {customerRef: consent.customerRef, period: {from, to}, statement, comparison, semMcc: cur.semMcc, empty: false};
  }

  return {startConsent, statementFromConsent};
}

// Provedor simulado: para testes e demonstração. Não fala com nenhum banco.
function createMockProvider({consents = {}, transactions = {}} = {}) {
  return {
    name: "mock",
    async createConsent({customerRef}) {
      const consentId = `mock_${Object.keys(consents).length + 1}`;
      consents[consentId] = {consentId, customerRef, status: "AWAITING_AUTHORISATION", expiresAt: null};
      return {consentId, url: `https://exemplo.invalid/autorizar/${consentId}`};
    },
    async getConsent(id) {
      return consents[id] || null;
    },
    async listTransactions(id, {from, to}) {
      return (transactions[id] || []).filter((t) => t.date >= from && t.date <= to);
    },
  };
}

module.exports = {createOpenFinanceCore, createMockProvider, normalizeTransaction, OpenFinanceError, MAX_PERIOD_DAYS};
