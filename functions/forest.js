// functions/forest.js
//
// Anexos da área de mata (escritura/posse e fotos de atualização).
// O arquivo vai para o Storage pelo app; o vínculo com a área é gravado aqui,
// depois de conferir o dono, porque forest_areas não aceita escrita do cliente.
// A escritura NÃO valida a área sozinha: fica "pending_review" para análise humana.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");

function storageUrlBelongsTo(url, folder, uid) {
  if (typeof url !== "string" || url.length > 2000) return false;
  const prefix = "https://firebasestorage.googleapis.com/v0/b/";
  if (!url.startsWith(prefix)) return false;
  return url.includes(`/o/${folder}%2F${uid}%2F`);
}

function createForestHandlers(deps) {
  const {db, FieldValue} = deps;

  async function loadAreaForMember(request, areaId) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    if (!areaId || typeof areaId !== "string") throw new HttpsError("invalid-argument", "areaId ausente.");
    const uid = request.auth.uid;
    const ref = db.collection("forest_areas").doc(areaId);
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Área não encontrada.");
    const area = snap.data();
    let allowed = area.userId === uid || area.companyId === uid;
    if (!allowed && area.companyId) {
      const me = await db.collection("users").doc(uid).get();
      allowed = me.exists && me.data().companyId === area.companyId;
    }
    if (!allowed) throw new HttpsError("permission-denied", "Essa área não pertence a você.");
    return {ref, area};
  }

  async function attachForestAreaDocument(request) {
    const d = request.data || {};
    const {ref} = await loadAreaForMember(request, d.areaId);
    if (!storageUrlBelongsTo(d.documentUrl, "forest_area_documents", request.auth.uid)) {
      throw new HttpsError("invalid-argument", "Arquivo inválido.");
    }
    await ref.update({
      documentUrl: d.documentUrl,
      documentStatus: "pending_review",
      documentUploadedAt: FieldValue.serverTimestamp(),
    });
    return {ok: true};
  }

  async function addForestAreaUpdatePhoto(request) {
    const d = request.data || {};
    const {ref} = await loadAreaForMember(request, d.areaId);
    if (!storageUrlBelongsTo(d.photoUrl, "forest_area_update_photos", request.auth.uid)) {
      throw new HttpsError("invalid-argument", "Arquivo inválido.");
    }
    await ref.update({
      lastUpdatePhotoUrl: d.photoUrl,
      lastUpdatePhotoAt: FieldValue.serverTimestamp(),
    });
    await ref.collection("update_photos").add({
      photoUrl: d.photoUrl,
      uploadedAt: FieldValue.serverTimestamp(),
      uploadedBy: request.auth.uid,
    });
    return {ok: true};
  }

  return {attachForestAreaDocument, addForestAreaUpdatePhoto};
}

function createForestFunctions(deps) {
  const h = createForestHandlers(deps);
  const opts = {region: "southamerica-east1"};
  return {
    attachForestAreaDocument: onCall(opts, (req) => h.attachForestAreaDocument(req)),
    addForestAreaUpdatePhoto: onCall(opts, (req) => h.addForestAreaUpdatePhoto(req)),
  };
}

module.exports = {createForestHandlers, createForestFunctions, storageUrlBelongsTo};
