// functions/product_assurance.js
//
// Verificação independente registrada (somente admin) e exportação PACT (empresa dona).
// A B2Y não verifica: apenas registra a referência do relatório de um verificador
// acreditado e a amarra ao conteúdo (hash) da declaração. Ver assurance_core.js.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {normalizeCode, formatCode, publicBase} = require("./product_footprint");
const {sanitizeVerification, declarationHash, buildPactFootprints} = require("./assurance_core");

function createAssuranceHandlers(deps) {
  const {db} = deps;
  const nowFn = deps.now || (() => Date.now());

  async function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const snap = await db.collection("users").doc(request.auth.uid).get();
    return {uid: request.auth.uid, user: snap.exists ? snap.data() : {}};
  }

  async function requireAdmin(request) {
    const a = await requireAuth(request);
    if (a.user.isAdmin !== true) throw new HttpsError("permission-denied", "Apenas administradores.");
    return a;
  }

  async function loadDeclaration(rawCode) {
    const id = normalizeCode(rawCode);
    if (id.length !== 12) throw new HttpsError("not-found", "Declaração não encontrada.");
    const ref = db.collection("product_declarations").doc(id);
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Declaração não encontrada.");
    return {id, ref, decl: snap.data()};
  }

  async function registerVerification(request) {
    const {uid} = await requireAdmin(request);
    const {id, ref, decl} = await loadDeclaration(request.data && request.data.code);
    if (decl.status !== "active") throw new HttpsError("failed-precondition", "A declaração está revogada.");
    const nowIso = new Date(nowFn()).toISOString();
    let clean;
    try {
      clean = sanitizeVerification(request.data, nowIso.slice(0, 10));
    } catch (e) {
      if (e.code === "invalid-argument") throw new HttpsError("invalid-argument", e.message);
      throw e;
    }
    const verification = {...clean, declarationHash: declarationHash(publicBase(decl)), registeredAtIso: nowIso, registeredBy: uid};
    await ref.update({verification});
    await db.collection("declaration_verifications").doc(`${id}_${nowFn()}`).set({declarationCode: id, action: "registered", at: nowIso, by: uid, verification});
    return {ok: true, code: formatCode(id)};
  }

  async function revokeVerification(request) {
    const {uid} = await requireAdmin(request);
    const {id, ref, decl} = await loadDeclaration(request.data && request.data.code);
    const reason = String((request.data && request.data.reason) || "").trim().slice(0, 300);
    if (reason.length < 3) throw new HttpsError("invalid-argument", "Informe o motivo.");
    if (!decl.verification) return {ok: true};
    const nowIso = new Date(nowFn()).toISOString();
    await ref.update({verification: null});
    await db.collection("declaration_verifications").doc(`${id}_${nowFn()}`).set({declarationCode: id, action: "revoked", at: nowIso, by: uid, reason, verification: decl.verification});
    return {ok: true};
  }

  // Exportação PACT (rascunho) da declaração: só a empresa dona.
  async function exportPactFootprint(request) {
    const {uid} = await requireAuth(request);
    const {id, decl} = await loadDeclaration(request.data && request.data.code);
    if (decl.companyId !== uid) throw new HttpsError("not-found", "Declaração não encontrada.");
    const batches = [];
    for (const it of decl.items || []) {
      const s = await db.collection("production_batches").doc(it.batchId).get();
      if (s.exists && s.data().companyId === uid) batches.push({id: s.id, ...s.data()});
    }
    const day = decl.issuedDay || String(decl.issuedAtIso).slice(0, 10);
    const out = buildPactFootprints({code: formatCode(id), decl, batches, referencePeriod: {start: `${day}T00:00:00Z`, end: `${day}T23:59:59Z`}});
    return {code: formatCode(id), ...out};
  }

  return {registerVerification, revokeVerification, exportPactFootprint};
}

function createAssuranceFunctions(deps) {
  const h = createAssuranceHandlers(deps);
  const opts = {region: "southamerica-east1", memory: "256MiB"};
  return {
    registerVerification: onCall(opts, (r) => h.registerVerification(r)),
    revokeVerification: onCall(opts, (r) => h.revokeVerification(r)),
    exportPactFootprint: onCall(opts, (r) => h.exportPactFootprint(r)),
  };
}

module.exports = {createAssuranceHandlers, createAssuranceFunctions};
