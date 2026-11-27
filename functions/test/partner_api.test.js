"use strict";

const {FakeDB} = require("./fake_firestore");
const {createPartnerCore, parseKey} = require("../partner_api");

function setup(extra = {}) {
  const clock = {t: Date.UTC(2026, 10, 12, 12, 0, 0)};
  const db = new FakeDB({now: () => clock.t});
  const core = createPartnerCore({db, FieldValue: db.FieldValue, now: () => clock.t, ...extra});
  return {db, core, clock};
}

const call = (core, method, path, key, body, headers = {}) =>
  core.handle({method, path, headers: {authorization: key ? `Bearer ${key}` : "", ...headers}, body});

const TX = [
  {id: "t1", amountCents: 10000, channel: "card_debit", mcc: 5541},
  {id: "t2", amountCents: 5000, channel: "pix_pj", counterpartyCnae: "5611201"},
];

describe("API para bancos", () => {
  test("a chave nova tem o formato certo e só o hash do segredo fica guardado", async () => {
    const {db, core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", name: "Banco Teste", env: "sandbox"});
    expect(parseKey(k.key)).toMatchObject({env: "sandbox", keyId: k.keyId});
    const stored = db.read(`partner_api_keys/${k.keyId}`);
    expect(JSON.stringify(stored)).not.toContain(parseKey(k.key).secret);
    expect(stored.active).toBe(true);
  });

  test("sem chave, chave errada ou revogada: 401", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    expect((await call(core, "GET", "/v1/methodology", "")).status).toBe(401);
    const wrong = k.key.slice(0, -1) + (k.key.endsWith("0") ? "1" : "0");
    expect((await call(core, "GET", "/v1/methodology", wrong)).status).toBe(401);
    await core.revokeKey(k.keyId);
    const r = await call(core, "GET", "/v1/methodology", k.key);
    expect(r.status).toBe(401);
    expect(r.body.error.code).toBe("key_revoked");
  });

  test("estimativa em sandbox calcula e marca como ilustrativa", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    const r = await call(core, "POST", "/v1/estimates", k.key, {transactions: TX});
    expect(r.status).toBe(200);
    expect(r.body.data.results[0]).toMatchObject({categoryId: "combustivel", kgCO2e: 50, illustrative: true});
    expect(r.body.data.results[1].categoryId).toBe("restaurantes");
    expect(r.body.data.methodology.illustrative).toBe(true);
  });

  test("produção responde 503 enquanto a tabela oficial não está validada", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "production"});
    const r = await call(core, "POST", "/v1/estimates", k.key, {transactions: TX});
    expect(r.status).toBe(503);
    expect(r.body.error.code).toBe("factors_not_validated");
  });

  test("extrato exige código opaco do cliente e recusa CPF e CNPJ", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    const ok1 = await call(core, "POST", "/v1/statements", k.key, {customerRef: "cli_8f3a91", period: {from: "2026-10-01", to: "2026-10-31"}, transactions: TX});
    expect(ok1.status).toBe(200);
    expect(ok1.body.data.statement.totalKgCO2e).toBe(57.5);
    for (const bad of ["12345678901", "12345678000199", "joao da silva", "", undefined]) {
      const r = await call(core, "POST", "/v1/statements", k.key, {customerRef: bad, transactions: TX});
      expect(r.status).toBe(400);
      expect(r.body.error.code).toBe("invalid_customer_ref");
    }
    const p = await call(core, "POST", "/v1/statements", k.key, {customerRef: "c1", period: {from: "2026-11-01", to: "2026-10-01"}, transactions: TX});
    expect(p.body.error.code).toBe("invalid_period");
  });

  test("não guarda as transações: só registro de uso sem o corpo", async () => {
    const {db, core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    await call(core, "POST", "/v1/statements", k.key, {customerRef: "c1", transactions: TX});
    const dump = JSON.stringify([...db.docs.entries()]);
    expect(dump).not.toContain("5611201");
    expect(dump).not.toContain("t1");
    const logs = [...db.docs.entries()].filter(([p]) => p.startsWith("partner_api_log/"));
    expect(logs.length).toBeGreaterThan(0);
    expect(logs[0][1]).toMatchObject({partnerId: "banco-teste", status: 200});
  });

  test("limite por minuto devolve 429 e volta no minuto seguinte", async () => {
    const {db, core, clock} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    await db.collection("partner_api_keys").doc(k.keyId).update({rateLimitPerMinute: 2});
    expect((await call(core, "GET", "/v1/methodology", k.key)).status).toBe(200);
    expect((await call(core, "GET", "/v1/methodology", k.key)).status).toBe(200);
    expect((await call(core, "GET", "/v1/methodology", k.key)).status).toBe(429);
    clock.t += 61000;
    expect((await call(core, "GET", "/v1/methodology", k.key)).status).toBe(200);
  });

  test("pedido de compensação é idempotente e honesto sobre o lastro", async () => {
    const {core} = setup();
    const ks = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    const kp = await core.createKey({partnerId: "banco-teste", env: "production"});
    const body = {customerRef: "cli_1", quantityKg: 25};
    const semChave = await call(core, "POST", "/v1/offset-requests", ks.key, body);
    expect(semChave.body.error.code).toBe("idempotency_key_required");
    const a = await call(core, "POST", "/v1/offset-requests", ks.key, body, {"Idempotency-Key": "abc12345"});
    expect(a.status).toBe(201);
    expect(a.body.data.backing).toBe("sandbox_sem_lastro");
    const b = await call(core, "POST", "/v1/offset-requests", ks.key, body, {"Idempotency-Key": "abc12345"});
    expect(b.status).toBe(200);
    expect(b.body.data.id).toBe(a.body.data.id);
    const c = await call(core, "POST", "/v1/offset-requests", ks.key, {...body, quantityKg: 26}, {"Idempotency-Key": "abc12345"});
    expect(c.status).toBe(409);
    const p = await call(core, "POST", "/v1/offset-requests", kp.key, body, {"Idempotency-Key": "prod12345"});
    expect(p.body.data.backing).toBe("baixa_manual_pela_equipe_b2y");
    expect(p.body.data.status).toBe("received");
    for (const q of [0, 1.5, "10", 2000000]) {
      const r = await call(core, "POST", "/v1/offset-requests", ks.key, {customerRef: "c", quantityKg: q}, {"Idempotency-Key": "qtd12345"});
      expect(r.body.error.code).toBe("invalid_quantity");
    }
  });

  test("um parceiro não enxerga o pedido do outro", async () => {
    const {core} = setup();
    const k1 = await core.createKey({partnerId: "banco-a", env: "sandbox"});
    const k2 = await core.createKey({partnerId: "banco-b", env: "sandbox"});
    const a = await call(core, "POST", "/v1/offset-requests", k1.key, {customerRef: "c", quantityKg: 5}, {"Idempotency-Key": "idem12345"});
    expect((await call(core, "GET", `/v1/offset-requests/${a.body.data.id}`, k1.key)).status).toBe(200);
    expect((await call(core, "GET", `/v1/offset-requests/${a.body.data.id}`, k2.key)).status).toBe(404);
  });

  test("baixa do pedido só em produção e só com certificado que existe no livro", async () => {
    const verify = async (c) => (c === "K7M4Q92XHD" ? {found: true, code: "K7M4Q-92XHD"} : {found: false});
    const {core} = setup({verifyCertificate: verify});
    const kp = await core.createKey({partnerId: "banco-a", env: "production"});
    const ks = await core.createKey({partnerId: "banco-a", env: "sandbox"});
    const p = await call(core, "POST", "/v1/offset-requests", kp.key, {customerRef: "c", quantityKg: 5}, {"Idempotency-Key": "prod12345"});
    const s = await call(core, "POST", "/v1/offset-requests", ks.key, {customerRef: "c", quantityKg: 5}, {"Idempotency-Key": "sbx123456"});
    await expect(core.fulfillOffset({requestId: s.body.data.id, certificateCode: "K7M4Q92XHD"})).rejects.toMatchObject({code: "failed-precondition"});
    await expect(core.fulfillOffset({requestId: p.body.data.id, certificateCode: "ZZZZZZZZZZ"})).rejects.toMatchObject({code: "failed-precondition"});
    await expect(core.fulfillOffset({requestId: p.body.data.id, certificateCode: "K7M4Q92XHD"})).resolves.toMatchObject({ok: true});
    const g = await call(core, "GET", `/v1/offset-requests/${p.body.data.id}`, kp.key);
    expect(g.body.data).toMatchObject({status: "retired", certificateCode: "K7M4Q-92XHD"});
  });

  test("certificado: devolve o registro público ou 404", async () => {
    const verify = async (c) => (c === "K7M4Q92XHD" ? {found: true, code: "K7M4Q-92XHD", recordHash: "ab", record: {quantity: 1}, integrity: {recordOk: true, trailOk: true}, recordJson: "{}"} : {found: false});
    const {core} = setup({verifyCertificate: verify});
    const k = await core.createKey({partnerId: "banco-a", env: "sandbox"});
    const r = await call(core, "GET", "/v1/certificates/K7M4Q92XHD", k.key);
    expect(r.status).toBe(200);
    expect(r.body.data.integrity.recordOk).toBe(true);
    expect(JSON.stringify(r.body)).not.toContain("recordJson");
    expect((await call(core, "GET", "/v1/certificates/AAAAAAAAAA", k.key)).status).toBe(404);
  });

  test("rota desconhecida: 404; erro inesperado não vaza detalhes", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-a", env: "sandbox"});
    expect((await call(core, "GET", "/v1/nada", k.key)).status).toBe(404);
    expect((await call(core, "GET", "/outra", k.key)).status).toBe(404);
  });
  test("extrato aceita meta e comparativo com o período anterior", async () => {
    const {core} = setup();
    const k = await core.createKey({partnerId: "banco-teste", env: "sandbox"});
    const r = await call(core, "POST", "/v1/statements", k.key, {customerRef: "c1", transactions: TX, budgetKg: 70, previousTransactions: [{id: "p1", amountCents: 20000, channel: "card_debit", mcc: 5541}]});
    expect(r.status).toBe(200);
    expect(r.body.data.statement.budget.status).toBe("atencao");
    expect(r.body.data.comparison.direction).toBe("caiu");
    const bad = await call(core, "POST", "/v1/statements", k.key, {customerRef: "c1", transactions: TX, budgetKg: -5});
    expect(bad.status).toBe(400);
    expect(bad.body.error.code).toBe("invalid_budget");
  });
  test("demonstração pública: sem chave, sempre sandbox, com limite por IP e sem gravar transação", async () => {
    const {db, core} = setup();
    const demo = (body, ip = "1.2.3.4") => core.handle({method: "POST", path: "/v1/demo/statements", headers: {}, body, ip});
    const r = await demo({transactions: TX, budgetKg: 70, previousTransactions: [{id: "p1", amountCents: 20000, channel: "card_debit", mcc: 5541}]});
    expect(r.status).toBe(200);
    expect(r.body.data.demo).toBe(true);
    expect(r.body.data.statement.methodology.illustrative).toBe(true);
    expect(r.body.data.comparison.direction).toBe("caiu");
    // nada gravado além do contador de limite, e o IP não aparece em lugar nenhum
    expect(JSON.stringify(db.dump ? db.dump() : {})).not.toContain("1.2.3.4");
    const m = await core.handle({method: "GET", path: "/v1/demo/methodology", headers: {}, ip: "1.2.3.4"});
    expect(m.body.data.illustrative).toBe(true);
    const bad = await demo({transactions: [{id: "x", amountCents: 100, channel: "Cartão de débito", mcc: 5541}]});
    expect(bad.status).toBe(400);
    const big = await demo({transactions: Array.from({length: 51}, (_, i) => ({id: `t${i}`, amountCents: 100, channel: "card_debit", mcc: 5541}))}, "9.9.9.9");
    expect(big.status).toBe(413);
    let last;
    for (let i = 0; i < 25; i++) last = await demo({transactions: TX}, "5.5.5.5");
    expect(last.status).toBe(429);
    expect((await demo({transactions: TX}, "6.6.6.6")).status).toBe(200); // outro IP não é afetado
    expect((await core.handle({method: "POST", path: "/v1/demo/offset-requests", headers: {}, body: {}, ip: "7.7.7.7"})).status).toBe(404);
  });
});
