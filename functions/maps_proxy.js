// functions/maps_proxy.js
//
// Rota e cidade para o app (celular e Web), como funções "callable".
// Por que: o pacote nativo de geocodificação não existe na Web e as URLs fixas
// das funções HTTP mudam quando o projeto muda. Callable resolve pelo nome e
// região, sem URL no app, e só atende usuário logado.
//
// A lógica fica em createMapsHandlers(deps) (testável com fetch falso);
// createMapsFunctions só embrulha cada handler em onCall.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");

const OPTS = {
  region: "southamerica-east1",
  memory: "256MiB",
  timeoutSeconds: 30,
  secrets: ["GOOGLE_API_KEY_FROM_ENV"],
};

function createMapsHandlers(deps = {}) {
  const log = deps.logger || {warn() {}, error() {}, info() {}};
  const doFetch = deps.fetch || ((...a) => fetch(...a));
  const getKey = deps.getKey || (() => process.env.GOOGLE_API_KEY_FROM_ENV);

  function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    return request.auth.uid;
  }

  function cleanPlace(v, label) {
    const s = String(v || "").trim().replace(/\s+/g, " ");
    if (s.length < 2) throw new HttpsError("invalid-argument", `Informe ${label}.`);
    if (s.length > 160) throw new HttpsError("invalid-argument", `${label} muito longo.`);
    return s;
  }

  function key() {
    const k = getKey();
    if (!k) {
      log.error("maps_proxy: chave do Google não configurada.");
      throw new HttpsError("failed-precondition", "Mapa indisponível no servidor.");
    }
    return k;
  }

  async function callGoogle(url) {
    try {
      const res = await doFetch(url);
      return await res.json();
    } catch (e) {
      log.error(`maps_proxy: falha ao chamar o Google: ${e && e.message}`);
      throw new HttpsError("unavailable", "Não foi possível consultar o mapa agora. Tente novamente.");
    }
  }

  // Distância de carro entre duas cidades/endereços (texto livre, ex.: "Campinas, SP").
  async function getRouteDistance(request) {
    requireAuth(request);
    const d = request.data || {};
    const origin = cleanPlace(d.origin, "a origem");
    const destination = cleanPlace(d.destination, "o destino");
    const url = "https://maps.googleapis.com/maps/api/directions/json" +
      `?origin=${encodeURIComponent(origin)}&destination=${encodeURIComponent(destination)}` +
      `&region=br&language=pt-BR&key=${key()}`;
    const data = await callGoogle(url);
    const status = data && data.status;
    if (status === "OK" && Array.isArray(data.routes) && data.routes.length) {
      const leg = data.routes[0].legs && data.routes[0].legs[0];
      const meters = leg && leg.distance && leg.distance.value;
      if (typeof meters === "number" && meters > 0) {
        return {
          ok: true,
          distanceKm: Math.round(meters / 100) / 10,
          durationText: (leg.duration && leg.duration.text) || null,
          originAddress: leg.start_address || origin,
          destinationAddress: leg.end_address || destination,
        };
      }
    }
    if (status === "NOT_FOUND" || status === "ZERO_RESULTS") {
      return {ok: false, reason: "not_found"};
    }
    log.warn(`maps_proxy: Directions respondeu ${status} ${(data && data.error_message) || ""}`);
    return {ok: false, reason: "unavailable", status: status || "UNKNOWN"};
  }

  // Nome da cidade a partir de coordenadas.
  async function reverseGeocodeCity(request) {
    requireAuth(request);
    const d = request.data || {};
    const lat = Number(d.lat);
    const lng = Number(d.lng);
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
      throw new HttpsError("invalid-argument", "Coordenadas inválidas.");
    }
    const url = "https://maps.googleapis.com/maps/api/geocode/json" +
      `?latlng=${lat},${lng}&language=pt-BR&key=${key()}`;
    const data = await callGoogle(url);
    if (!data || data.status !== "OK" || !Array.isArray(data.results)) {
      return {ok: false, status: (data && data.status) || "UNKNOWN"};
    }
    const prefer = ["locality", "administrative_area_level_2", "administrative_area_level_1"];
    for (const type of prefer) {
      for (const r of data.results) {
        const comp = (r.address_components || []).find((c) => (c.types || []).includes(type));
        if (comp && comp.long_name) return {ok: true, city: comp.long_name};
      }
    }
    return {ok: false, status: "NO_CITY"};
  }

  return {getRouteDistance, reverseGeocodeCity};
}

function createMapsFunctions(deps = {}) {
  const h = createMapsHandlers(deps);
  return {
    getRouteDistance: onCall(OPTS, (req) => h.getRouteDistance(req)),
    reverseGeocodeCity: onCall(OPTS, (req) => h.reverseGeocodeCity(req)),
  };
}

module.exports = {createMapsHandlers, createMapsFunctions};
