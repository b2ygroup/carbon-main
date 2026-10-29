// functions/plate_lookup.js
//
// Consulta de veículo pela PLACA DIGITADA (sem foto). A chave da SimplesAPI
// fica só no servidor. Cada consulta custa R$ 0,10, então:
//  - resultado fica em cache (plate_lookups/{placa}) por 30 dias;
//  - cada usuário tem um teto de consultas por hora;
//  - placa inválida nem chega na API.
// A foto da placa continua existindo, mas só na hora da viagem.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");

const PLATE_RE = /^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$/;
const CACHE_MS = 30 * 24 * 3600 * 1000;
const HOUR_MS = 3600 * 1000;
const MAX_PER_HOUR = 40;
const ENDPOINT = "https://api.simplesapi.com.br/v1/vehicle/plate";

function normalizePlate(raw) {
  return String(raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function toMs(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === "number") return v;
  if (v instanceof Date) return v.getTime();
  if (typeof v.toMillis === "function") return v.toMillis();
  return null;
}

function mapVehicle(info) {
  if (!info || typeof info !== "object") return null;
  const s = (v) => (v === undefined || v === null || v === "" ? null : String(v));
  const n = (v) => {
    const x = Number(v);
    return Number.isFinite(x) && x > 0 ? Math.trunc(x) : null;
  };
  const out = {
    brand: s(info.brand), model: s(info.model), version: s(info.version),
    year: n(info.year), modelYear: n(info.model_year),
    color: s(info.color), fuel: s(info.fuel),
    vehicleType: s(info.vehicle_type), species: s(info.species),
    city: s(info.city), state: s(info.state),
  };
  return out.brand || out.model ? out : null;
}

function createPlateHandlers(deps) {
  const {db, FieldValue} = deps;
  const doFetch = deps.fetch || ((...a) => fetch(...a));
  const getKey = deps.getApiKey || (() => process.env.SIMPLESAPI_KEY);
  const nowFn = deps.now || (() => Date.now());
  const log = deps.logger || console;

  async function takeQuota(uid) {
    const ref = db.collection("plate_lookup_usage").doc(uid);
    const now = nowFn();
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const d = snap.exists ? snap.data() : {};
      const start = Number(d.windowStart) || 0;
      const fresh = now - start >= HOUR_MS;
      const count = fresh ? 0 : Number(d.count) || 0;
      if (count >= MAX_PER_HOUR) {
        throw new HttpsError("resource-exhausted", "Muitas consultas de placa seguidas. Aguarde alguns minutos ou preencha manualmente.");
      }
      tx.set(ref, {windowStart: fresh ? now : start, count: count + 1});
    });
  }

  async function alreadyRegistered(plate) {
    const snap = await db.collection("vehicles").where("licensePlate", "==", plate).limit(1).get();
    return !snap.empty;
  }

  async function lookupPlate(request) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const plate = normalizePlate((request.data || {}).plate);
    if (!PLATE_RE.test(plate)) {
      throw new HttpsError("invalid-argument", "Placa inválida. Use o formato ABC1D23 ou ABC1234.");
    }
    const registered = await alreadyRegistered(plate);
    const cacheRef = db.collection("plate_lookups").doc(plate);
    const cached = await cacheRef.get();
    if (cached.exists) {
      const c = cached.data();
      const at = toMs(c.fetchedAt);
      if (at !== null && nowFn() - at < CACHE_MS) {
        return {found: !!c.found, plate, vehicle: c.vehicle || null, alreadyRegistered: registered, cached: true};
      }
    }

    const apiKey = getKey();
    if (!apiKey) throw new HttpsError("failed-precondition", "Consulta de placa indisponível no momento. Preencha manualmente.");
    await takeQuota(request.auth.uid);

    let res;
    let body = null;
    try {
      res = await doFetch(ENDPOINT, {
        method: "POST",
        headers: {"Authorization": `Bearer ${apiKey}`, "Content-Type": "application/json"},
        body: JSON.stringify({plate}),
      });
      try {
        body = await res.json();
      } catch (_) {
        body = null;
      }
    } catch (e) {
      log.error(`lookupPlate: falha de rede: ${e && e.message}`);
      throw new HttpsError("unavailable", "Não foi possível consultar a placa agora. Preencha manualmente.");
    }

    if (res.status === 404 || res.status === 422) {
      return {found: false, plate, vehicle: null, alreadyRegistered: registered, cached: false};
    }
    if (!res.ok) {
      log.error(`lookupPlate: SimplesAPI respondeu ${res.status}`);
      throw new HttpsError("unavailable", "Não foi possível consultar a placa agora. Preencha manualmente.");
    }

    const vehicle = mapVehicle(body && body.vehicle_info);
    await cacheRef.set({found: !!vehicle, vehicle, fetchedAt: FieldValue.serverTimestamp()});
    return {found: !!vehicle, plate, vehicle, alreadyRegistered: registered, cached: false};
  }

  return {lookupPlate};
}

function createPlateFunctions(deps) {
  const h = createPlateHandlers(deps);
  return {
    lookupPlate: onCall({region: "southamerica-east1", secrets: ["SIMPLESAPI_KEY"]}, (req) => h.lookupPlate(req)),
  };
}

module.exports = {createPlateHandlers, createPlateFunctions, normalizePlate, mapVehicle, MAX_PER_HOUR};
