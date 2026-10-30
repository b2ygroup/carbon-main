// functions/retirement_ledger.js
//
// Aposentadoria de crédito de carbono com rastreio e prova de integridade.
// Responde a duas cobranças das boas práticas do IOSCO para mercados voluntários:
//   - "um crédito só tem sentido se for contado uma vez" (dupla contagem): cada faixa de
//     números de série aposentada entra num LIVRO; uma faixa que se sobrepõe a outra já
//     aposentada, para qualquer cliente, é recusada;
//   - transparência do uso e da aposentadoria: o registro é estruturado (padrão, projeto,
//     safra, redução ou remoção, ajuste correspondente, beneficiário, séries, link do
//     registro), tem hash SHA-256, é selado na trilha de auditoria da empresa e pode ser
//     conferido por qualquer pessoa com o código de verificação.
//
// O crédito continua sendo do registro externo (Verra, Gold Standard...). Aqui não há
// token nem segundo livro de propriedade: o hash prova QUE aquele registro existia
// naquele momento e não foi alterado; quem vale como fonte do crédito é o registro.

"use strict";

const crypto = require("crypto");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const chain = require("./inventory_chain");
const {createAuditLog} = require("./audit_log");

const STANDARDS = {
  "Verra (VCS)": "vcs",
  "Gold Standard": "gs",
  "Outro": "other",
};
const CREDIT_TYPES = ["reduction", "removal"];
const CREDIT_KINDS = ["nature", "technology", "other"];
const ADJUSTMENTS = ["none", "authorized", "unknown"]; // ajuste correspondente / ITMO
const MAX_RANGES = 200;
const MAX_RANGE_SIZE = 10000000;
const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const RECORD_VERSION = 1;

function text(v, max) {
  return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
}

function isHttps(url) {
  return /^https:\/\/[^\s]+$/.test(url);
}

function normalizeCode(raw) {
  return String(raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function oneOf(v, list, fallback, label) {
  const s = text(v, 40);
  if (!s && fallback !== undefined) return fallback;
  if (!list.includes(s)) throw new HttpsError("invalid-argument", `Valor inválido em ${label}.`);
  return s;
}

// ---------------------------------------------------------------------------
// Números de série
// ---------------------------------------------------------------------------

// Aceita, uma por linha (ou separadas por ";"):
//   10883-410427329-410428328-VCS-VCU-1008-VER-BR-14-1920-01012019-31122019-0   (lote-início-fim-resto)
//   SERIE-A: 100-250                                                            (série: início-fim)
//   SERIE-A: 100                                                                (uma unidade)
//   100-250                                                                     (sem série)
function parseSerialLine(line) {
  const raw = line.trim();
  if (!raw) return null;
  const tokens = raw.split("-");
  if (tokens.length >= 4 && /^\d+$/.test(tokens[0]) && /^\d+$/.test(tokens[1]) && /^\d+$/.test(tokens[2])) {
    return {series: tokens.slice(3).join("-").toUpperCase(), from: Number(tokens[1]), to: Number(tokens[2])};
  }
  const m = raw.match(/^(?:(.+?)\s*[:|]\s*)?(\d+)\s*(?:-|–|\.\.)\s*(\d+)$/);
  if (m) return {series: (m[1] || "").trim().toUpperCase(), from: Number(m[2]), to: Number(m[3])};
  const one = raw.match(/^(?:(.+?)\s*[:|]\s*)?(\d+)$/);
  if (one) return {series: (one[1] || "").trim().toUpperCase(), from: Number(one[2]), to: Number(one[2])};
  return null;
}

function parseSerials(rawText) {
  const lines = String(rawText || "").split(/[\n;]+/).map((l) => l.trim()).filter(Boolean);
  const out = [];
  for (const line of lines) {
    const r = parseSerialLine(line);
    if (!r) {
      throw new HttpsError("invalid-argument",
          `Não reconheci o formato desta série: "${line.slice(0, 60)}". Use "lote-início-fim-..." ou "série: início-fim".`);
    }
    out.push(r);
  }
  return out;
}

function normalizeRanges(list) {
  if (!Array.isArray(list) || list.length === 0) {
    throw new HttpsError("invalid-argument", "Informe os números de série aposentados.");
  }
  if (list.length > MAX_RANGES) {
    throw new HttpsError("invalid-argument", `No máximo ${MAX_RANGES} faixas por aposentadoria.`);
  }
  const ranges = list.map((r) => {
    const from = Number(r.from);
    const to = Number(r.to);
    if (!Number.isSafeInteger(from) || !Number.isSafeInteger(to) || from < 0 || to < from) {
      throw new HttpsError("invalid-argument", "Faixa de série inválida: o fim precisa ser maior ou igual ao início.");
    }
    if (to - from + 1 > MAX_RANGE_SIZE) {
      throw new HttpsError("invalid-argument", "Faixa de série grande demais. Confira os números.");
    }
    return {series: text(r.series, 120).toUpperCase(), from, to};
  });
  ranges.sort((a, b) => (a.series < b.series ? -1 : a.series > b.series ? 1 : a.from - b.from));
  for (let i = 1; i < ranges.length; i++) {
    const p = ranges[i - 1];
    const c = ranges[i];
    if (p.series === c.series && c.from <= p.to) {
      throw new HttpsError("invalid-argument", "Há faixas de série que se repetem ou se sobrepõem na mesma aposentadoria.");
    }
  }
  return ranges;
}

function countOf(ranges) {
  return ranges.reduce((s, r) => s + (r.to - r.from + 1), 0);
}

function overlaps(a, b) {
  return a.series === b.series && a.from <= b.to && b.from <= a.to;
}

function rangeDocId(registryKey, r) {
  const h = crypto.createHash("sha256").update(`${registryKey}|${r.series}|${r.from}|${r.to}`).digest("hex").slice(0, 24);
  return `${registryKey}_${h}`;
}

// ---------------------------------------------------------------------------
// Registro da aposentadoria
// ---------------------------------------------------------------------------

function makeVerificationCode(recordHash) {
  const bytes = Buffer.from(recordHash, "hex");
  let s = "";
  for (let i = 0; i < 10; i++) s += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
  return `${s.slice(0, 5)}-${s.slice(5)}`;
}

// Só campos públicos entram no que é assinado: qualquer pessoa confere o hash.
function publicRecordFrom(prepared) {
  return JSON.parse(prepared.recordJson);
}

function prepareRetirement(order, input, nowMs) {
  const quote = order.quote || {};
  const standard = text(quote.standard, 80);
  if (!Object.prototype.hasOwnProperty.call(STANDARDS, standard)) {
    throw new HttpsError("failed-precondition", "A cotação do pedido não tem um padrão de certificação reconhecido.");
  }
  const registry = text(input.registry, 120);
  if (!registry) throw new HttpsError("invalid-argument", "Informe o registro onde o crédito foi aposentado.");

  const ranges = normalizeRanges(Array.isArray(input.serialRanges) && input.serialRanges.length ?
    input.serialRanges : parseSerials(input.serials));
  const quantity = countOf(ranges);
  if (input.quantity !== undefined && input.quantity !== null && input.quantity !== "" && Number(input.quantity) !== quantity) {
    throw new HttpsError("invalid-argument",
        `A quantidade informada (${input.quantity}) não bate com as séries (${quantity} créditos).`);
  }
  const expected = Math.ceil(Number(order.tonnes));
  if (quantity !== expected) {
    throw new HttpsError("invalid-argument",
        `As séries somam ${quantity} créditos e o pedido é de ${order.tonnes} tCO2e (${expected} créditos). Confira as faixas.`);
  }

  const retirementUrl = text(input.retirementUrl, 500);
  const certificateUrl = text(input.certificateUrl, 500);
  const retirementReference = text(input.retirementReference, 300);
  if (retirementUrl && !isHttps(retirementUrl)) {
    throw new HttpsError("invalid-argument", "O link do registro deve começar com https://");
  }
  if (certificateUrl && !isHttps(certificateUrl)) {
    throw new HttpsError("invalid-argument", "O link do certificado deve começar com https://");
  }
  if (!retirementUrl && !retirementReference) {
    throw new HttpsError("invalid-argument",
        "Informe o link público da aposentadoria no registro ou a referência dela (conta e ID da transação).");
  }

  // Sem padrão: o registro é público e não pode levar nome de pessoa por omissão.
  const beneficiary = text(input.beneficiary, 200);
  if (!beneficiary) throw new HttpsError("invalid-argument", "Informe em nome de quem o crédito foi aposentado (razão social).");
  const project = text(quote.project, 200);

  const record = {
    version: RECORD_VERSION,
    issuer: "B2Y Carbon",
    standard,
    registry,
    project,
    projectId: text(input.projectId, 80),
    vintage: text(quote.vintage, 20),
    creditType: oneOf(input.creditType, CREDIT_TYPES, undefined, "tipo do crédito (redução ou remoção)"),
    creditKind: oneOf(input.creditKind, CREDIT_KINDS, "other", "natureza do crédito"),
    country: text(input.country, 60),
    correspondingAdjustment: oneOf(input.correspondingAdjustment, ADJUSTMENTS, "unknown", "ajuste correspondente"),
    beneficiary,
    purpose: text(input.purpose, 200) || text(order.purpose, 200),
    serialRanges: ranges,
    quantity,
    retirementUrl,
    retirementReference,
    certificateUrl,
    retiredAtIso: new Date(nowMs).toISOString(),
  };
  const recordJson = chain.canonical(record);
  const recordHash = chain.sha256(recordJson);
  return {
    record, recordJson, recordHash, ranges, quantity, registryKey: STANDARDS[standard] === "other" ?
      `other:${registry.toLowerCase().replace(/[^a-z0-9]/g, "")}` : STANDARDS[standard],
    code: makeVerificationCode(recordHash),
  };
}

function createRetirementCore(deps) {
  const {db, FieldValue, Timestamp} = deps;
  const now = deps.now || (() => Date.now());
  const audit = createAuditLog({db, FieldValue, Timestamp});

  // Dentro da transação, ANTES de qualquer escrita: confere o livro, grava as faixas,
  // o certificado público e sela o fato na trilha de auditoria da empresa.
  async function commit(tx, {orderId, order, input, actorUid}) {
    const prepared = prepareRetirement(order, input, now());
    const certRef = db.collection("retirement_certificates").doc(normalizeCode(prepared.code));
    const keys = [...new Set(prepared.ranges.map((r) => r.series))];
    const existingBySeries = {};
    for (const series of keys) {
      const snap = await tx.get(db.collection("retired_serials")
          .where("registryKey", "==", prepared.registryKey).where("series", "==", series));
      existingBySeries[series] = snap.docs.map((d) => ({id: d.id, ...d.data()}));
    }
    const certSnap = await tx.get(certRef);
    const chainSnap = await tx.get(db.collection("audit_chains").doc(order.companyId));

    for (const r of prepared.ranges) {
      const hit = existingBySeries[r.series].find((e) => overlaps(e, r));
      if (hit) {
        throw new HttpsError("already-exists",
            `As séries ${r.series ? `${r.series}: ` : ""}${r.from}-${r.to} já foram aposentadas ` +
            `(${hit.from}-${hit.to}) em outro pedido. O crédito só pode ser contado uma vez.`);
      }
    }
    if (certSnap.exists) throw new HttpsError("internal", "Conflito de código de verificação. Tente de novo.");

    const t = now();
    prepared.ranges.forEach((r) => {
      tx.set(db.collection("retired_serials").doc(rangeDocId(prepared.registryKey, r)), {
        registryKey: prepared.registryKey, series: r.series, from: r.from, to: r.to, count: r.to - r.from + 1,
        orderId, companyId: order.companyId, recordHash: prepared.recordHash,
        retiredAt: FieldValue.serverTimestamp(),
      });
    });
    const state = audit.chainStateOf(chainSnap);
    const result = audit.appendEvents(tx, order.companyId, {uid: actorUid, role: "b2y"}, state, [{
      type: "offset_retired", year: null, refId: orderId,
      summary: `Compensação certificada aposentada: ${prepared.quantity} tCO2e (${prepared.record.standard})`,
      data: {orderId, recordHash: prepared.recordHash, verificationCode: prepared.code, quantity: prepared.quantity},
    }]);
    tx.set(certRef, {
      code: prepared.code, orderId, companyId: order.companyId, recordJson: prepared.recordJson,
      recordHash: prepared.recordHash, chainSeq: result.lastSeq, createdAtMs: t,
      createdAt: FieldValue.serverTimestamp(),
    });
    return {
      retirement: {
        registry: prepared.record.registry,
        serials: prepared.ranges.map((r) => `${r.series ? `${r.series}: ` : ""}${r.from}-${r.to}`).join("; "),
        retirementUrl: prepared.record.retirementUrl,
        retirementReference: prepared.record.retirementReference,
        certificateUrl: prepared.record.certificateUrl,
        quantity: prepared.quantity,
        beneficiary: prepared.record.beneficiary,
        creditType: prepared.record.creditType,
        creditKind: prepared.record.creditKind,
        country: prepared.record.country,
        correspondingAdjustment: prepared.record.correspondingAdjustment,
        projectId: prepared.record.projectId,
        recordHash: prepared.recordHash,
        verificationCode: prepared.code,
        chainSeq: result.lastSeq,
        retiredAt: FieldValue.serverTimestamp(),
      },
      code: prepared.code,
      recordHash: prepared.recordHash,
    };
  }

  // Confere um certificado pelo código. Público: devolve só o que o próprio registro assinado contém.
  async function verify(code) {
    const id = normalizeCode(code);
    if (id.length !== 10) return {found: false};
    const snap = await db.collection("retirement_certificates").doc(id).get();
    if (!snap.exists) return {found: false};
    const c = snap.data();
    const recomputed = chain.sha256(c.recordJson);
    const recordOk = recomputed === c.recordHash;
    let record = null;
    try {
      record = JSON.parse(c.recordJson);
    } catch (e) {
      record = null;
    }
    let trailOk = false;
    const ev = await db.collection("audit_events").doc(chain.eventId(c.companyId, c.chainSeq)).get();
    if (ev.exists) {
      try {
        const data = JSON.parse(ev.data().dataJson);
        trailOk = ev.data().type === "offset_retired" && data.recordHash === c.recordHash && data.verificationCode === c.code;
      } catch (e) {
        trailOk = false;
      }
    }
    return {
      found: true,
      code: c.code,
      recordHash: c.recordHash,
      recordJson: c.recordJson,
      record,
      integrity: {recordOk, trailOk},
      note: "O hash é o SHA-256 do registro mostrado (recordJson). Confira também a aposentadoria no link do registro oficial.",
    };
  }

  return {commit, verify, prepare: (order, input) => prepareRetirement(order, input, now())};
}

function createRetirementFunctions(deps) {
  const core = createRetirementCore(deps);
  return {
    verifyRetirementCertificate: onCall({region: "southamerica-east1", memory: "256MiB"},
        async (request) => core.verify((request.data || {}).code)),
  };
}

module.exports = {
  createRetirementCore, createRetirementFunctions, prepareRetirement, parseSerials, parseSerialLine,
  normalizeRanges, countOf, overlaps, makeVerificationCode, publicRecordFrom,
  STANDARDS, CREDIT_TYPES, CREDIT_KINDS, ADJUSTMENTS,
};
