// functions/recycling.js
//
// Análise manual dos registros de reciclagem (recycling_registrations).
// O usuário envia o comprovante de destinação (status pending_review); o admin
// aprova ou recusa aqui. Aprovar NÃO gera crédito nem B2Y Coin: apenas confirma
// que o documento foi conferido. Qualquer crédito exige regra própria validada.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");

const DECISIONS = {approved: "approved", rejected: "rejected"};

function createRecyclingHandlers(deps) {
  const {db, FieldValue} = deps;

  async function reviewRecyclingRegistration(request) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Faça login para continuar.");
    if (request.auth.token?.admin !== true) {
      throw new HttpsError("permission-denied", "Apenas administradores podem analisar registros.");
    }
    const d = request.data || {};
    const id = String(d.registrationId || "").trim();
    const decision = DECISIONS[d.decision];
    const note = String(d.note || "").trim().slice(0, 500);
    if (!id) throw new HttpsError("invalid-argument", "registrationId ausente.");
    if (!decision) throw new HttpsError("invalid-argument", "Decisão inválida (approved ou rejected).");
    if (decision === "rejected" && note.length < 3) {
      throw new HttpsError("invalid-argument", "Informe o motivo da recusa para o usuário.");
    }

    const ref = db.collection("recycling_registrations").doc(id);
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Registro não encontrado.");
      const status = snap.data().status;
      if (status !== "pending_review") {
        throw new HttpsError("failed-precondition", "Esse registro já foi analisado.");
      }
      tx.update(ref, {
        status: decision,
        reviewNote: note,
        reviewedBy: request.auth.uid,
        reviewedAt: FieldValue.serverTimestamp(),
      });
    });
    return {ok: true, status: decision};
  }

  return {reviewRecyclingRegistration};
}

function createRecyclingFunctions(deps) {
  const h = createRecyclingHandlers(deps);
  return {
    reviewRecyclingRegistration: onCall({region: "southamerica-east1"}, (req) => h.reviewRecyclingRegistration(req)),
  };
}

module.exports = {createRecyclingHandlers, createRecyclingFunctions};
