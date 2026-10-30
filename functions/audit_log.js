// functions/audit_log.js
//
// Escrita na trilha de auditoria encadeada (audit_events + audit_chains).
// Usada pelo inventário e pela gestão de equipe. A cadeia pertence à EMPRESA
// (companyId); cada evento registra QUEM agiu (actorUid e perfil). Nome e e-mail
// da pessoa não entram na trilha, que é imutável: ficam só nos cadastros que
// podem ser corrigidos ou apagados (LGPD).

"use strict";

const chain = require("./inventory_chain");

function cleanText(v, max) {
  return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
}

function createAuditLog(deps) {
  const {db, FieldValue, Timestamp} = deps;

  function chainStateOf(snap) {
    return snap.exists ?
      {lastSeq: snap.data().lastSeq || 0, lastHash: snap.data().lastHash || chain.GENESIS} :
      {lastSeq: 0, lastHash: chain.GENESIS};
  }

  // Precisa receber o estado da cadeia já lido (tx.get antes de qualquer escrita).
  // actor: {uid, role}. Quando quem age não é o dono, o perfil entra nos dados
  // assinados pelo hash.
  function appendEvents(tx, companyId, actor, chainState, events) {
    const who = actor || {uid: companyId, role: "owner"};
    let lastSeq = chainState.lastSeq;
    let lastHash = chainState.lastHash;
    const now = new Date();
    const atIso = now.toISOString();
    events.forEach((ev) => {
      lastSeq += 1;
      const data = who.role === "owner" ? (ev.data || {}) : {...(ev.data || {}), actor: {uid: who.uid, role: who.role}};
      const dataJson = chain.canonical(data);
      const refId = ev.refId || "";
      const hash = chain.eventHash({
        prevHash: lastHash, seq: lastSeq, type: ev.type, actorUid: who.uid, atIso, refId, dataJson,
      });
      tx.set(db.collection("audit_events").doc(chain.eventId(companyId, lastSeq)), {
        companyId,
        seq: lastSeq,
        type: ev.type,
        actorUid: who.uid,
        actorRole: who.role,
        atIso,
        at: Timestamp.fromDate(now),
        year: ev.year === undefined ? null : ev.year,
        refId,
        summary: cleanText(ev.summary, 300),
        dataJson,
        prevHash: lastHash,
        hash,
      });
      lastHash = hash;
    });
    tx.set(db.collection("audit_chains").doc(companyId), {
      companyId, lastSeq, lastHash, updatedAt: FieldValue.serverTimestamp(),
    });
    return {lastSeq, lastHash};
  }

  return {chainStateOf, appendEvents};
}

module.exports = {createAuditLog};
