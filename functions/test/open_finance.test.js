"use strict";

const {createOpenFinanceCore, createMockProvider, normalizeTransaction} = require("../open_finance");

const NOW = Date.UTC(2026, 10, 12);
const codeOf = async (p) => { try { await p; return null; } catch (e) { return e.code; } };

function setup(extraTx = []) {
  const consents = {c1: {consentId: "c1", customerRef: "cli_1", status: "AUTHORIZED", expiresAt: "2027-01-01T00:00:00Z"}};
  const transactions = {c1: [
    {id: "a", kind: "debit_card", amount: 100, mcc: 5541, date: "2026-10-05"},
    {id: "b", kind: "credit_card", amount: 50, date: "2026-10-10"},
    {id: "c", kind: "pix", amount: 30, counterpartyDocType: "CPF", date: "2026-10-12"},
    {id: "d", kind: "credit_card", amount: 100, mcc: 5541, date: "2026-09-05"},
    ...extraTx,
  ]};
  return {consents, core: createOpenFinanceCore({provider: createMockProvider({consents, transactions}), now: () => NOW})};
}

describe("Open Finance (provedor simulado)", () => {
  test("normaliza tipos, centavos e Pix para pessoa física", () => {
    expect(normalizeTransaction({id: 1, kind: "pix", amount: 12.34, counterpartyDocType: "CNPJ"})).toEqual({id: "1", amountCents: 1234, channel: "pix_pj"});
    expect(normalizeTransaction({id: 2, kind: "pix", amount: 5}).channel).toBe("pix_pf");
    expect(normalizeTransaction({id: 3, kind: "credit_card", amount: -10, mcc: 5812})).toEqual({id: "3", amountCents: -1000, channel: "card_credit", mcc: 5812});
    expect(() => normalizeTransaction({id: 4, kind: "boleto", amount: 1})).toThrow();
  });

  test("busca, calcula o extrato e conta o que veio sem MCC", async () => {
    const {core} = setup();
    const r = await core.statementFromConsent({consentId: "c1", from: "2026-10-01", to: "2026-10-31", mode: "sandbox"});
    expect(r.customerRef).toBe("cli_1");
    expect(r.statement.totalKgCO2e).toBe(55); // 100 x 0.5 + 50 x 0.1 (sem MCC cai em outros); Pix PF fica fora
    expect(r.semMcc).toBe(1);
    expect(r.statement.excluded.pix_pf_fora_do_escopo).toBe(1);
  });

  test("compara com o período anterior e aplica a meta", async () => {
    const {core} = setup();
    const r = await core.statementFromConsent({
      consentId: "c1", from: "2026-10-01", to: "2026-10-31", previousFrom: "2026-09-01", previousTo: "2026-09-30", mode: "sandbox", budgetKg: 60,
    });
    expect(r.comparison.previousKg).toBe(50);
    expect(r.comparison.direction).toBe("subiu");
    expect(r.statement.budget.status).toBe("atencao");
  });

  test("recusa sem consentimento autorizado, expirado, período ruim e cliente com CPF", async () => {
    const {core, consents} = setup();
    consents.c1.status = "AWAITING_AUTHORISATION";
    expect(await codeOf(core.statementFromConsent({consentId: "c1", from: "2026-10-01", to: "2026-10-31", mode: "sandbox"}))).toBe("consent_not_authorized");
    consents.c1.status = "AUTHORIZED";
    consents.c1.expiresAt = "2026-11-01T00:00:00Z";
    expect(await codeOf(core.statementFromConsent({consentId: "c1", from: "2026-10-01", to: "2026-10-31", mode: "sandbox"}))).toBe("consent_expired");
    consents.c1.expiresAt = null;
    expect(await codeOf(core.statementFromConsent({consentId: "c1", from: "2026-10-31", to: "2026-10-01", mode: "sandbox"}))).toBe("invalid_period");
    expect(await codeOf(core.statementFromConsent({consentId: "c1", from: "2025-01-01", to: "2026-10-01", mode: "sandbox"}))).toBe("period_too_long");
    expect(await codeOf(core.startConsent({customerRef: "12345678901", redirectUrl: "https://banco.com.br/ok"}))).toBe("invalid_customer_ref");
    expect(await codeOf(core.startConsent({customerRef: "cli_1", redirectUrl: "http://banco.com.br/ok"}))).toBe("invalid_redirect");
  });

  test("sem provedor configurado, não cria o núcleo", () => {
    expect(() => createOpenFinanceCore({provider: null})).toThrow();
  });

  test("período sem transações volta vazio, sem erro", async () => {
    const {core} = setup();
    const r = await core.statementFromConsent({consentId: "c1", from: "2026-01-01", to: "2026-01-31", mode: "sandbox"});
    expect(r.empty).toBe(true);
  });
});
