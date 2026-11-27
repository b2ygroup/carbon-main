"use strict";

const s = require("../spend_footprint");

const tx = (o) => ({id: "t1", amountCents: 10000, channel: "card_debit", mcc: 5411, ...o});
const code = (fn) => {
  try {
    fn();
    return "ok";
  } catch (e) {
    return e.code;
  }
};

describe("Extrato de carbono: cálculo por gasto", () => {
  test("classifica por MCC e calcula valor × fator, em centavos inteiros", () => {
    const r = s.estimateTransaction(tx({mcc: 5541, amountCents: 12345}), {mode: "sandbox"});
    expect(r.categoryId).toBe("combustivel");
    expect(r.classifiedBy).toBe("mcc");
    expect(r.kgCO2e).toBe(61.725);
    expect(r.quality).toBe("estimado_por_gasto");
    expect(r.illustrative).toBe(true);
  });

  test("MCC fora da lista cai em 'outros'; sem MCC e sem CNAE também", () => {
    expect(s.categoryOf({mcc: 1234}).categoryId).toBe("outros");
    expect(s.categoryOf({}).categoryId).toBe("outros");
    expect(s.categoryOf({mcc: 3011}).categoryId).toBe("transporte_aereo");
    expect(s.categoryOf({mcc: 7011}).categoryId).toBe("hospedagem");
    expect(s.categoryOf({mcc: 5812}).categoryId).toBe("restaurantes");
  });

  test("Pix para pessoa jurídica usa a CNAE do recebedor quando não há MCC", () => {
    const r = s.estimateTransaction({id: "p1", amountCents: 20000, channel: "pix_pj", counterpartyCnae: "56.11-2-01"}, {mode: "sandbox"});
    expect(r.categoryId).toBe("restaurantes");
    expect(r.classifiedBy).toBe("cnae");
  });

  test("Pix para pessoa física fica fora do escopo", () => {
    const r = s.estimateTransaction({id: "p2", amountCents: 50000, channel: "pix_pf"}, {mode: "sandbox"});
    expect(r.included).toBe(false);
    expect(r.reason).toBe("pix_pf_fora_do_escopo");
    expect(r.kgCO2e).toBe(0);
  });

  test("é determinístico: mesma entrada, mesma saída", () => {
    const list = [tx({id: "a", mcc: 5541}), tx({id: "b", mcc: 4511, amountCents: 99999})];
    expect(JSON.stringify(s.buildStatement(list, {mode: "sandbox"}))).toBe(JSON.stringify(s.buildStatement(list, {mode: "sandbox"})));
  });

  test("id repetido no lote conta uma vez e usa o valor da primeira ocorrência", () => {
    const st = s.buildStatement([tx({id: "x", mcc: 5541}), tx({id: "x", mcc: 5541, amountCents: 1})], {mode: "sandbox"});
    expect(st.includedCount).toBe(1);
    expect(st.excluded.duplicada).toBe(1);
    expect(st.spentCents).toBe(10000);
    expect(st.totalKgCO2e).toBe(50);
  });

  test("estorno reduz o total e o total nunca fica negativo", () => {
    const st = s.buildStatement([tx({id: "c", mcc: 5541}), tx({id: "d", mcc: 5541, amountCents: -4000})], {mode: "sandbox"});
    expect(st.totalKgCO2e).toBe(30);
    const neg = s.buildStatement([tx({id: "e", mcc: 5541, amountCents: -1000})], {mode: "sandbox"});
    expect(neg.totalKgCO2e).toBe(0);
    expect(neg.suggestedOffsetKg).toBe(0);
  });

  test("extrato soma por categoria, ordena do maior para o menor e sugere compensação em kg inteiro, mínimo 1", () => {
    const st = s.buildStatement([
      tx({id: "1", mcc: 5541, amountCents: 10000}),
      tx({id: "2", mcc: 5812, amountCents: 10000}),
      tx({id: "3", mcc: 5812, amountCents: 10000}),
    ], {mode: "sandbox"});
    expect(st.categories.map((c) => c.categoryId)).toEqual(["combustivel", "restaurantes"]);
    expect(st.categories[1].transactions).toBe(2);
    expect(st.totalKgCO2e).toBe(80);
    expect(st.suggestedOffsetKg).toBe(80);
    const tiny = s.buildStatement([tx({id: "z", mcc: 5499, amountCents: 1})], {mode: "sandbox"});
    expect(tiny.suggestedOffsetKg).toBe(1);
  });

  test("dado inválido é recusado com código claro", () => {
    expect(code(() => s.estimateBatch([{id: "a", amountCents: 10.5, channel: "card_debit"}], {mode: "sandbox"}))).toBe("invalid_transaction");
    expect(code(() => s.estimateBatch([{id: "", amountCents: 100, channel: "card_debit"}], {mode: "sandbox"}))).toBe("invalid_transaction");
    expect(code(() => s.estimateBatch([{id: "a", amountCents: 100, channel: "boleto"}], {mode: "sandbox"}))).toBe("invalid_transaction");
    expect(code(() => s.estimateBatch([{id: "a", amountCents: 100, channel: "pix_pj", currency: "USD"}], {mode: "sandbox"}))).toBe("invalid_transaction");
    expect(code(() => s.estimateBatch([], {mode: "sandbox"}))).toBe("invalid_request");
    const big = Array.from({length: s.MAX_BATCH + 1}, (_, i) => ({id: `t${i}`, amountCents: 1, channel: "card_debit"}));
    expect(code(() => s.estimateBatch(big, {mode: "sandbox"}))).toBe("batch_too_large");
  });

  test("produção recusa calcular enquanto a tabela oficial não foi importada e validada", () => {
    expect(code(() => s.estimateBatch([tx()], {mode: "production"}))).toBe("factors_not_validated");
    expect(code(() => s.estimateBatch([tx()], {mode: "outro"}))).toBe("invalid_mode");
  });

  test("a metodologia diz que é estimativa e marca o ilustrativo", () => {
    const m = s.methodology("sandbox");
    expect(m.illustrative).toBe(true);
    expect(m.boundary).toMatch(/Estimativa por gasto/);
  });
  test("o extrato traz até 3 dicas nas categorias que mais emitem, sem números", () => {
    const st = s.buildStatement([
      tx({id: "a", mcc: 5541, amountCents: 10000}),
      tx({id: "b", mcc: 5812, amountCents: 5000}),
      tx({id: "c", mcc: 4511, amountCents: 20000}),
      tx({id: "d", mcc: 5311, amountCents: 1000}),
    ], {mode: "sandbox"});
    expect(st.insights.length).toBe(3);
    expect(st.insights[0].categoryId).toBe(st.categories[0].categoryId);
    st.insights.forEach((i) => { expect(i.tip).not.toMatch(/\d/); });
    const none = s.buildStatement([tx({id: "z", mcc: 5541, amountCents: -1000})], {mode: "sandbox"});
    expect(none.insights).toEqual([]);
  });
  test("meta de carbono: dentro, atenção e estourou", () => {
    const base = [tx({id: "m1", mcc: 5541, amountCents: 10000})]; // 50 kg
    expect(s.buildStatement(base, {mode: "sandbox", budgetKg: 100}).budget).toMatchObject({status: "dentro", remainingKg: 50, usedPercent: 50});
    expect(s.buildStatement(base, {mode: "sandbox", budgetKg: 60}).budget.status).toBe("atencao");
    expect(s.buildStatement(base, {mode: "sandbox", budgetKg: 40}).budget).toMatchObject({status: "estourou", remainingKg: 0});
    expect(s.buildStatement(base, {mode: "sandbox"}).budget).toBeNull();
    expect(code(() => s.buildStatement(base, {mode: "sandbox", budgetKg: 0}))).toBe("invalid_budget");
  });

  test("comparativo entre dois períodos", () => {
    const cur = s.buildStatement([tx({id: "a", mcc: 5541, amountCents: 10000}), tx({id: "b", mcc: 5812, amountCents: 10000})], {mode: "sandbox"});
    const prev = s.buildStatement([tx({id: "c", mcc: 5541, amountCents: 20000})], {mode: "sandbox"});
    const cmp = s.compareStatements(cur, prev);
    expect(cmp).toMatchObject({currentKg: 65, previousKg: 100, deltaKg: -35, deltaPercent: -35, direction: "caiu"});
    expect(cmp.byCategory[0].categoryId).toBe("combustivel");
    const zero = s.compareStatements(cur, s.buildStatement([tx({id: "z", mcc: 5541, amountCents: -100})], {mode: "sandbox"}));
    expect(zero.deltaPercent).toBeNull();
  });
});
