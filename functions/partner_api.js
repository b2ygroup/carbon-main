// functions/partner_api.js
//
// API para bancos e parceiros: Extrato de Carbono embutido no app do parceiro.
//
// Desenho:
//  - SEM ESTADO sobre transações: o banco envia as transações, a B2Y devolve o cálculo e NÃO guarda
//    as transações (LGPD: nenhum dado pessoal; o cliente é um código opaco do banco).
//  - Chave de API por parceiro: "b2yk_<ambiente>_<id>_<segredo>". Só o hash do segredo fica guardado.
//  - Ambiente "sandbox" usa fatores ILUSTRATIVOS e marca todas as respostas. Ambiente "production"
//    recusa calcular enquanto a tabela oficial de fatores não for importada e validada.
//  - Limite por minuto, registro de uso (sem corpo das requisições) e idempotência na compensação.
//  - Compensação: o pedido entra na fila. A baixa do crédito certificado no registro público e o
//    certificado dependem de estoque contratado com fornecedor, e são feitos pela equipe B2Y
//    (fluxo de certified_offsets / retirement_ledger). A API NÃO promete baixa automática.
//
// Rotas (todas sob /v1, autenticadas por "Authorization: Bearer <chave>"):
//   GET  /v1/methodology
//   POST /v1/estimates        {transactions:[...]}
//   POST /v1/statements       {customerRef, period?, transactions:[...], budgetKg?, previousTransactions?:[...]}
//   POST /v1/offset-requests  {customerRef, quantityKg}   + cabeçalho Idempotency-Key
//   GET  /v1/offset-requests/:id
//   GET  /v1/certificates/:code

"use strict";

const crypto = require("crypto");
const {onRequest, onCall, HttpsError} = require("firebase-functions/v2/https");
const spend = require("./spend_footprint");

const ENVS = ["sandbox", "production"];
const DEFAULT_LIMIT_PER_MIN = 120;
const MAX_OFFSET_KG = 1000000;

function sha256(s) {
  return crypto.createHash("sha256").update(s).digest("hex");
}

function safeEqualHex(a, b) {
  const x = Buffer.from(String(a), "hex");
  const y = Buffer.from(String(b), "hex");
  return x.length === y.length && x.length > 0 && crypto.timingSafeEqual(x, y);
}

function newKey(env) {
  const keyId = crypto.randomBytes(6).toString("hex");
  const secret = crypto.randomBytes(20).toString("hex");
  return {keyId, secret, key: `b2yk_${env}_${keyId}_${secret}`, secretHash: sha256(secret)};
}

function parseKey(raw) {
  const m = /^b2yk_(sandbox|production)_([0-9a-f]{12})_([0-9a-f]{40})$/.exec(String(raw || ""));
  return m ? {env: m[1], keyId: m[2], secret: m[3]} : null;
}

function ok(status, data, requestId) {
  return {status, body: {data, requestId}};
}

function fail(status, code, message, requestId) {
  return {status, body: {error: {code, message}, requestId}};
}

// Código do cliente: opaco. Recusa o que parece CPF ou CNPJ (só dígitos com 11 ou 14 posições).
function validCustomerRef(v) {
  if (typeof v !== "string") return false;
  if (!/^[A-Za-z0-9._:-]{1,64}$/.test(v)) return false;
  if (/^\d{11}$/.test(v) || /^\d{14}$/.test(v)) return false;
  return true;
}

function validDay(v) {
  return typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v) && !Number.isNaN(Date.parse(v));
}

function createPartnerCore({db, FieldValue, now = () => Date.now(), verifyCertificate = async () => ({found: false})}) {
  async function authenticate(headers) {
    const h = String(headers.authorization || headers.Authorization || "");
    const m = /^Bearer\s+(\S+)$/.exec(h);
    const parsed = m ? parseKey(m[1]) : null;
    if (!parsed) return {error: "missing_or_invalid_key"};
    const snap = await db.collection("partner_api_keys").doc(parsed.keyId).get();
    if (!snap.exists) return {error: "missing_or_invalid_key"};
    const k = snap.data();
    if (!safeEqualHex(k.secretHash, sha256(parsed.secret))) return {error: "missing_or_invalid_key"};
    if (k.active !== true) return {error: "key_revoked"};
    if (k.env !== parsed.env) return {error: "missing_or_invalid_key"};
    return {partnerId: k.partnerId, keyId: parsed.keyId, env: k.env, limit: k.rateLimitPerMinute || DEFAULT_LIMIT_PER_MIN};
  }

  async function takeRateToken(keyId, limit) {
    const bucket = Math.floor(now() / 60000);
    const ref = db.collection("partner_rate").doc(`${keyId}_${bucket}`);
    return db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      const n = s.exists ? (s.data().count || 0) : 0;
      if (n >= limit) return false;
      tx.set(ref, {keyId, bucket, count: n + 1});
      return true;
    });
  }

  async function logUse(auth, route, status, count) {
    try {
      await db.collection("partner_api_log").add({
        partnerId: auth.partnerId, keyId: auth.keyId, env: auth.env, route, status, count: count || 0, at: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // O registro de uso não pode derrubar a resposta.
    }
  }

  function mapSpendError(e, requestId) {
    if (e instanceof spend.SpendError) {
      const status = e.code === "factors_not_validated" ? 503 : e.code === "batch_too_large" ? 413 : 400;
      return fail(status, e.code, e.message, requestId);
    }
    return null;
  }

  // Demonstração pública: sem chave, SEMPRE em sandbox (valores ilustrativos), sem gravar transações nem corpo.
  // Limite por IP (guardamos só o hash do IP, nunca o IP). Serve para a página /bancos/ e para testes iniciais.
  const DEMO_LIMIT_PER_MIN = 20;
  const DEMO_MAX_TX = 50;
  async function handleDemo({method, path, body, ip, requestId}) {
    const ipHash = sha256(String(ip || "sem-ip")).slice(0, 16);
    if (!(await takeRateToken(`demo_${ipHash}`, DEMO_LIMIT_PER_MIN))) {
      return fail(429, "rate_limited", "Muitas chamadas de demonstração. Tente de novo em 1 minuto.", requestId);
    }
    const b = body && typeof body === "object" ? body : {};
    try {
      if (method === "GET" && path === "/v1/demo/methodology") return ok(200, spend.methodology("sandbox"), requestId);
      if (method === "POST" && path === "/v1/demo/statements") {
        if (Array.isArray(b.transactions) && b.transactions.length > DEMO_MAX_TX) {
          return fail(413, "batch_too_large", `Na demonstração, no máximo ${DEMO_MAX_TX} transações.`, requestId);
        }
        const statement = spend.buildStatement(b.transactions, {mode: "sandbox", budgetKg: b.budgetKg == null ? null : b.budgetKg});
        let comparison = null;
        if (b.previousTransactions != null) {
          if (Array.isArray(b.previousTransactions) && b.previousTransactions.length > DEMO_MAX_TX) {
            return fail(413, "batch_too_large", `Na demonstração, no máximo ${DEMO_MAX_TX} transações.`, requestId);
          }
          comparison = spend.compareStatements(statement, spend.buildStatement(b.previousTransactions, {mode: "sandbox"}));
        }
        return ok(200, {demo: true, customerRef: null, period: null, statement, comparison}, requestId);
      }
      return fail(404, "not_found", "Rota inexistente.", requestId);
    } catch (e) {
      return mapSpendError(e, requestId) || fail(500, "internal_error", "Falha interna. Tente de novo.", requestId);
    }
  }

  // req: {method, path, headers, body, query, ip}
  async function handle(req) {
    const requestId = crypto.randomBytes(8).toString("hex");
    const method = String(req.method || "").toUpperCase();
    const path = String(req.path || "").replace(/\/+$/, "");
    const headers = {};
    for (const [k, v] of Object.entries(req.headers || {})) headers[k.toLowerCase()] = v;
    if (!path.startsWith("/v1/") && path !== "/v1") return fail(404, "not_found", "Rota inexistente.", requestId);

    if (path.startsWith("/v1/demo/")) return handleDemo({method, path, body: req.body, ip: req.ip, requestId});

    const auth = await authenticate(headers);
    if (auth.error) return fail(401, auth.error, "Chave de API ausente, inválida ou revogada.", requestId);
    if (!(await takeRateToken(auth.keyId, auth.limit))) {
      const r = fail(429, "rate_limited", "Limite de chamadas por minuto excedido.", requestId);
      await logUse(auth, `${method} ${path}`, 429, 0);
      return r;
    }
    const body = req.body && typeof req.body === "object" ? req.body : {};
    const mode = auth.env;
    let out;
    let count = 0;
    try {
      if (method === "GET" && path === "/v1/methodology") {
        out = ok(200, spend.methodology(mode), requestId);
      } else if (method === "POST" && path === "/v1/estimates") {
        const results = spend.estimateBatch(body.transactions, {mode});
        count = results.length;
        out = ok(200, {results, methodology: spend.methodology(mode)}, requestId);
      } else if (method === "POST" && path === "/v1/statements") {
        if (!validCustomerRef(body.customerRef)) {
          out = fail(400, "invalid_customer_ref", "customerRef deve ser um código opaco (até 64 caracteres), nunca CPF ou CNPJ.", requestId);
        } else if (body.period && (!validDay(body.period.from) || !validDay(body.period.to) || body.period.from > body.period.to)) {
          out = fail(400, "invalid_period", "period deve ter from e to no formato AAAA-MM-DD, com from <= to.", requestId);
        } else {
          const budgetKg = body.budgetKg == null ? null : body.budgetKg;
          const statement = spend.buildStatement(body.transactions, {mode, budgetKg});
          count = statement.includedCount;
          let comparison = null;
          if (body.previousTransactions != null) {
            const previous = spend.buildStatement(body.previousTransactions, {mode});
            comparison = spend.compareStatements(statement, previous);
            count += previous.includedCount;
          }
          out = ok(200, {customerRef: body.customerRef, period: body.period || null, statement, comparison}, requestId);
        }
      } else if (method === "POST" && path === "/v1/offset-requests") {
        out = await createOffsetRequest(auth, headers, body, requestId);
      } else if (method === "GET" && /^\/v1\/offset-requests\/[A-Za-z0-9_-]{1,120}$/.test(path)) {
        out = await getOffsetRequest(auth, path.split("/").pop(), requestId);
      } else if (method === "GET" && /^\/v1\/certificates\/[A-Za-z0-9-]{4,40}$/.test(path)) {
        const res = await verifyCertificate(path.split("/").pop());
        out = res && res.found ?
          ok(200, {code: res.code, recordHash: res.recordHash, record: res.record, integrity: res.integrity}, requestId) :
          fail(404, "not_found", "Certificado não encontrado.", requestId);
      } else {
        out = fail(404, "not_found", "Rota inexistente.", requestId);
      }
    } catch (e) {
      out = mapSpendError(e, requestId) || fail(500, "internal_error", "Falha interna. Tente de novo.", requestId);
    }
    await logUse(auth, `${method} ${path.replace(/\/[A-Za-z0-9_-]{8,}$/, "/:id")}`, out.status, count);
    return out;
  }

  async function createOffsetRequest(auth, headers, body, requestId) {
    const idem = String(headers["idempotency-key"] || "");
    if (!/^[A-Za-z0-9_-]{8,64}$/.test(idem)) {
      return fail(400, "idempotency_key_required", "Envie o cabeçalho Idempotency-Key (8 a 64 caracteres).", requestId);
    }
    if (!validCustomerRef(body.customerRef)) {
      return fail(400, "invalid_customer_ref", "customerRef deve ser um código opaco (até 64 caracteres), nunca CPF ou CNPJ.", requestId);
    }
    const kg = body.quantityKg;
    if (!Number.isInteger(kg) || kg < 1 || kg > MAX_OFFSET_KG) {
      return fail(400, "invalid_quantity", `quantityKg deve ser inteiro entre 1 e ${MAX_OFFSET_KG}.`, requestId);
    }
    const id = `${auth.partnerId}_${idem}`.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 120);
    const ref = db.collection("partner_offset_requests").doc(id);
    const result = await db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      if (s.exists) {
        const d = s.data();
        if (d.customerRef !== body.customerRef || d.quantityKg !== kg) return {conflict: true};
        return {existing: true, data: d};
      }
      const data = {
        partnerId: auth.partnerId, env: auth.env, customerRef: body.customerRef, quantityKg: kg,
        status: "received", certificateCode: "", createdAt: FieldValue.serverTimestamp(),
      };
      tx.set(ref, data);
      return {existing: false, data};
    });
    if (result.conflict) {
      return fail(409, "idempotency_conflict", "Esta Idempotency-Key já foi usada com outros dados.", requestId);
    }
    return ok(result.existing ? 200 : 201, publicOffset(id, result.data, auth.env), requestId);
  }

  function publicOffset(id, d, env) {
    return {
      id, customerRef: d.customerRef, quantityKg: d.quantityKg, status: d.status, certificateCode: d.certificateCode || null,
      environment: env,
      backing: env === "sandbox" ? "sandbox_sem_lastro" : "baixa_manual_pela_equipe_b2y",
      note: env === "sandbox" ?
        "Ambiente de testes: nenhum crédito é reservado nem aposentado." :
        "O pedido entra na fila. A baixa do crédito certificado no registro público e a emissão do certificado são feitas pela equipe B2Y.",
    };
  }

  async function getOffsetRequest(auth, id, requestId) {
    const s = await db.collection("partner_offset_requests").doc(id).get();
    if (!s.exists || s.data().partnerId !== auth.partnerId) return fail(404, "not_found", "Pedido não encontrado.", requestId);
    return ok(200, publicOffset(id, s.data(), s.data().env), requestId);
  }

  // Administração (chamada pelas callables abaixo).
  async function createKey({partnerId, name, env}) {
    if (!/^[a-z0-9_-]{2,40}$/.test(String(partnerId || ""))) throw new HttpsError("invalid-argument", "partnerId inválido (use minúsculas, números, - ou _).");
    if (!ENVS.includes(env)) throw new HttpsError("invalid-argument", "env deve ser sandbox ou production.");
    const k = newKey(env);
    await db.collection("partner_api_keys").doc(k.keyId).set({
      partnerId, name: String(name || "").slice(0, 80), env, secretHash: k.secretHash, active: true,
      rateLimitPerMinute: DEFAULT_LIMIT_PER_MIN, createdAt: FieldValue.serverTimestamp(),
    });
    return {keyId: k.keyId, key: k.key};
  }

  async function revokeKey(keyId) {
    const ref = db.collection("partner_api_keys").doc(String(keyId));
    const s = await ref.get();
    if (!s.exists) throw new HttpsError("not-found", "Chave não encontrada.");
    await ref.update({active: false, revokedAt: FieldValue.serverTimestamp()});
    return {ok: true};
  }

  async function fulfillOffset({requestId, certificateCode}) {
    const ref = db.collection("partner_offset_requests").doc(String(requestId));
    const s = await ref.get();
    if (!s.exists) throw new HttpsError("not-found", "Pedido não encontrado.");
    if (s.data().env !== "production") throw new HttpsError("failed-precondition", "Só pedidos de produção são baixados.");
    const code = String(certificateCode || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    if (code.length !== 10) throw new HttpsError("invalid-argument", "certificateCode deve ter 10 caracteres.");
    const v = await verifyCertificate(code);
    if (!v || !v.found) throw new HttpsError("failed-precondition", "Certificado não encontrado no livro de aposentadorias.");
    await ref.update({status: "retired", certificateCode: v.code, retiredAt: FieldValue.serverTimestamp()});
    return {ok: true, certificateCode: v.code};
  }

  return {handle, authenticate, createKey, revokeKey, fulfillOffset, parseKey};
}

function createPartnerFunctions(deps) {
  const core = createPartnerCore(deps);
  const {db} = deps;
  const region = "southamerica-east1";

  async function requireAdmin(request) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");
    const snap = await db.collection("users").doc(request.auth.uid).get();
    if (!snap.exists || snap.data().isAdmin !== true) throw new HttpsError("permission-denied", "Apenas administradores.");
  }

  return {
    partnerApi: onRequest({region, memory: "256MiB", cors: true, maxInstances: 20}, async (req, res) => {
      // O caminho público é /partnerApi/v1/...; a função vê "/v1/...".
      const out = await core.handle({method: req.method, path: req.path, headers: req.headers, body: req.body, query: req.query, ip: String(req.headers["x-forwarded-for"] || req.ip || "").split(",")[0].trim()});
      res.set("Cache-Control", "no-store");
      res.status(out.status).json(out.body);
    }),
    adminCreatePartnerKey: onCall({region}, async (request) => {
      await requireAdmin(request);
      const d = request.data || {};
      return core.createKey({partnerId: d.partnerId, name: d.name, env: d.env});
    }),
    adminRevokePartnerKey: onCall({region}, async (request) => {
      await requireAdmin(request);
      return core.revokeKey((request.data || {}).keyId);
    }),
    adminFulfillPartnerOffset: onCall({region}, async (request) => {
      await requireAdmin(request);
      const d = request.data || {};
      return core.fulfillOffset({requestId: d.requestId, certificateCode: d.certificateCode});
    }),
  };
}

module.exports = {createPartnerCore, createPartnerFunctions, parseKey, validCustomerRef};
