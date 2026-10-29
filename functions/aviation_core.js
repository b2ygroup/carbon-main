// functions/aviation_core.js
//
// Lógica pura de voos (sem Firebase): leitura do cartão de embarque no padrão IATA BCBP,
// distância entre aeroportos e cálculo de emissão por passageiro.
//
// ATENÇÃO — os fatores de emissão abaixo são VALORES INICIAIS (ordem de grandeza de
// metodologias públicas) e estão marcados como "seed_to_validate". Devem ser conferidos
// por um especialista antes de qualquer crédito ou relatório oficial.

const crypto = require("crypto");
const AIRPORTS = require("./data/airports.json");

const METHODOLOGY_VERSION = "voos-v0.1-seed";
const EARTH_RADIUS_KM = 6371;

// Rota real é mais longa que a linha reta (desvios, filas de pouso).
const ROUTING_UPLIFT = 1.08;

// kgCO2e por passageiro-km, classe econômica, sem efeito de altitude (forçante radiativa).
const FACTOR_BANDS = [
  {maxKm: 1500, factor: 0.145, label: "curta"},
  {maxKm: 4000, factor: 0.115, label: "média"},
  {maxKm: Infinity, factor: 0.095, label: "longa"},
];

const CABIN_MULTIPLIER = {
  economy: 1.0,
  premium: 1.6,
  business: 2.9,
  first: 4.0,
};

const MIN_DISTANCE_KM = 50;
const MAX_DISTANCE_KM = 20000;
const MAX_DAYS_IN_PAST = 365;
const MAX_DAYS_IN_FUTURE = 30;

class AviationError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

function stripAccents(text) {
  return String(text || "")
      .normalize("NFD")
      .replace(/[̀-ͯ]/g, "");
}

function sha256(text) {
  return crypto.createHash("sha256").update(text).digest("hex");
}

// Dia do ano (1-366) + ano -> Date UTC.
function dateFromJulian(year, julian) {
  const date = new Date(Date.UTC(year, 0, 1));
  date.setUTCDate(julian);
  return date;
}

// O código BCBP traz só o dia do ano. Escolhe o ano que deixa a data dentro da janela aceita.
function resolveFlightDate(julian, now) {
  const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  const dayMs = 24 * 60 * 60 * 1000;
  const candidates = [now.getUTCFullYear() - 1, now.getUTCFullYear(), now.getUTCFullYear() + 1]
      .map((year) => dateFromJulian(year, julian))
      .filter((date) => {
        const diffDays = Math.round((date - today) / dayMs);
        return diffDays >= -MAX_DAYS_IN_PAST && diffDays <= MAX_DAYS_IN_FUTURE;
      });
  if (candidates.length === 0) {
    throw new AviationError("out-of-range",
        "A data deste voo está fora do período aceito (até 12 meses atrás ou 30 dias à frente).");
  }
  // Se mais de uma data servir, usa a mais próxima de hoje.
  candidates.sort((a, b) => Math.abs(a - today) - Math.abs(b - today));
  return candidates[0];
}

// Código de compartimento do BCBP -> classe de cabine (inferência; pode ser trocada pelo usuário).
function cabinFromCompartment(code) {
  const c = String(code || "").toUpperCase();
  if ("FAP".includes(c) && c) return "first";
  if ("JCDIZR".includes(c) && c) return "business";
  if (c === "W") return "premium";
  return "economy";
}

// Lê a primeira perna de um cartão de embarque IATA BCBP (resolução 792).
function parseBoardingPass(raw) {
  const s = String(raw || "").replace(/[\r\n]/g, "");
  if (s.length < 58 || s[0] !== "M") {
    throw new AviationError("invalid-argument",
        "Código não reconhecido como cartão de embarque. Tente outra foto ou preencha manualmente.");
  }
  const legs = parseInt(s[1], 10);
  if (!(legs >= 1 && legs <= 9)) {
    throw new AviationError("invalid-argument", "Cartão de embarque com formato inesperado.");
  }
  const leg = {
    passengerName: s.substr(2, 20).trim(),
    pnr: s.substr(23, 7).trim(),
    origin: s.substr(30, 3).toUpperCase(),
    destination: s.substr(33, 3).toUpperCase(),
    carrier: s.substr(36, 3).trim().toUpperCase(),
    flightNumber: s.substr(39, 5).trim().toUpperCase(),
    julian: parseInt(s.substr(44, 3), 10),
    compartment: s.substr(47, 1).toUpperCase(),
  };
  if (!/^[A-Z]{3}$/.test(leg.origin) || !/^[A-Z]{3}$/.test(leg.destination)) {
    throw new AviationError("invalid-argument", "Aeroportos do cartão de embarque inválidos.");
  }
  if (!(leg.julian >= 1 && leg.julian <= 366)) {
    throw new AviationError("invalid-argument", "Data do cartão de embarque inválida.");
  }
  leg.legsInPass = legs;
  return leg;
}

function haversineKm(a, b) {
  const rad = (deg) => deg * Math.PI / 180;
  const dLat = rad(b[0] - a[0]);
  const dLon = rad(b[1] - a[1]);
  const h = Math.sin(dLat / 2) ** 2 +
    Math.cos(rad(a[0])) * Math.cos(rad(b[0])) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS_KM * Math.asin(Math.min(1, Math.sqrt(h)));
}

function airport(code) {
  const entry = AIRPORTS[String(code || "").toUpperCase()];
  if (!entry) {
    throw new AviationError("not-found", `Aeroporto ${String(code || "").toUpperCase()} não encontrado na base.`);
  }
  return {code: String(code).toUpperCase(), lat: entry[0], lon: entry[1], city: entry[2]};
}

function computeEmission(originCode, destinationCode, cabin) {
  const a = airport(originCode);
  const b = airport(destinationCode);
  const greatCircleKm = haversineKm([a.lat, a.lon], [b.lat, b.lon]);
  if (greatCircleKm < MIN_DISTANCE_KM) {
    throw new AviationError("invalid-argument", "Origem e destino estão muito próximos para um voo.");
  }
  const distanceKm = greatCircleKm * ROUTING_UPLIFT;
  if (distanceKm > MAX_DISTANCE_KM) {
    throw new AviationError("invalid-argument", "Distância implausível para um voo.");
  }
  const band = FACTOR_BANDS.find((item) => distanceKm <= item.maxKm);
  const cabinKey = Object.prototype.hasOwnProperty.call(CABIN_MULTIPLIER, cabin) ? cabin : "economy";
  const co2Kg = distanceKm * band.factor * CABIN_MULTIPLIER[cabinKey];
  return {
    origin: a.code,
    destination: b.code,
    originCity: a.city,
    destinationCity: b.city,
    greatCircleKm: Math.round(greatCircleKm),
    distanceKm: Math.round(distanceKm),
    haul: band.label,
    factorKgPerPaxKm: band.factor,
    cabin: cabinKey,
    cabinMultiplier: CABIN_MULTIPLIER[cabinKey],
    co2Kg: Math.round(co2Kg * 100) / 100,
    methodologyVersion: METHODOLOGY_VERSION,
  };
}

// Chave única do voo, igual em toda a plataforma: o mesmo cartão de embarque conta uma vez só.
// Não guarda nome nem localizador — só o hash.
function boardingPassKey(leg) {
  return sha256([
    "bcbp",
    stripAccents(leg.passengerName).toUpperCase(),
    leg.pnr,
    leg.origin,
    leg.destination,
    leg.carrier,
    leg.flightNumber,
    leg.julian,
  ].join("|"));
}

function manualKey(uid, origin, destination, dateIso, flightNumber) {
  return sha256(["manual", uid, origin, destination, dateIso, flightNumber || ""].join("|"));
}

// Compara o nome do cartão (SOBRENOME/NOME) com o nome da conta. null = não deu para comparar.
function nameMatchesAccount(passengerName, fullName) {
  if (!fullName || !passengerName) return null;
  const parts = stripAccents(passengerName).toUpperCase().split("/");
  const surname = (parts[0] || "").trim();
  const given = ((parts[1] || "").trim().split(/\s+/)[0] || "").replace(/(MR|MRS|MS|MISS|MSTR)$/, "");
  const account = stripAccents(fullName).toUpperCase();
  if (!surname) return null;
  const surnameOk = surname.split(/\s+/).every((token) => account.includes(token));
  const givenOk = given.length < 2 || account.includes(given.slice(0, Math.min(given.length, 6)));
  return surnameOk && givenOk;
}

module.exports = {
  AviationError,
  METHODOLOGY_VERSION,
  parseBoardingPass,
  resolveFlightDate,
  cabinFromCompartment,
  computeEmission,
  boardingPassKey,
  manualKey,
  nameMatchesAccount,
  haversineKm,
};
