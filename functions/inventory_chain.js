// functions/inventory_chain.js
//
// Utilitários da trilha de auditoria: JSON canônico, SHA-256 e verificação
// da cadeia de eventos (cada evento guarda o hash do anterior).

const crypto = require("crypto");

const GENESIS = "GENESIS";

function sha256(text) {
  return crypto.createHash("sha256").update(text, "utf8").digest("hex");
}

// JSON com chaves ordenadas, para o mesmo conteúdo gerar sempre o mesmo texto.
function canonical(value) {
  if (value === null || value === undefined) return "null";
  if (typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]";
  const keys = Object.keys(value).filter((k) => value[k] !== undefined).sort();
  return "{" + keys.map((k) => JSON.stringify(k) + ":" + canonical(value[k])).join(",") + "}";
}

function eventHash({prevHash, seq, type, actorUid, atIso, refId, dataJson}) {
  return sha256([prevHash, seq, type, actorUid, atIso, refId || "", dataJson].join("|"));
}

function eventId(uid, seq) {
  return `${uid}_${String(seq).padStart(8, "0")}`;
}

// events: lista em ordem crescente de seq. head: {lastSeq, lastHash} ou null.
function verifyChain(events, head) {
  let expectedPrev = GENESIS;
  for (let i = 0; i < events.length; i++) {
    const ev = events[i];
    if (ev.seq !== i + 1) {
      return {ok: false, count: events.length, brokenAt: i + 1, reason: "sequência interrompida"};
    }
    if (ev.prevHash !== expectedPrev) {
      return {ok: false, count: events.length, brokenAt: ev.seq, reason: "encadeamento alterado"};
    }
    const recomputed = eventHash({
      prevHash: ev.prevHash,
      seq: ev.seq,
      type: ev.type,
      actorUid: ev.actorUid,
      atIso: ev.atIso,
      refId: ev.refId,
      dataJson: ev.dataJson,
    });
    if (recomputed !== ev.hash) {
      return {ok: false, count: events.length, brokenAt: ev.seq, reason: "conteúdo do evento alterado"};
    }
    expectedPrev = ev.hash;
  }
  const lastSeq = events.length;
  const lastHash = events.length ? events[events.length - 1].hash : GENESIS;
  if (head && (head.lastSeq !== lastSeq || head.lastHash !== lastHash)) {
    return {ok: false, count: events.length, brokenAt: lastSeq, reason: "final da cadeia não confere"};
  }
  return {ok: true, count: events.length, headSeq: lastSeq, headHash: lastHash};
}

module.exports = {GENESIS, sha256, canonical, eventHash, eventId, verifyChain};
