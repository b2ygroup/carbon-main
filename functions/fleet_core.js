// functions/fleet_core.js
//
// Regras puras da frota (sem Firebase): acesso a veículo, validações da
// viagem, cruzamento GPS x hodômetro, rota reduzida e agregação do cockpit.
// Fica separado de fleet.js justamente para ser testado sem emulador.

"use strict";

// Brasil não tem horário de verão desde 2019; Brasília = UTC-3 o ano todo.
const BR_OFFSET_MS = -3 * 3600 * 1000;
const DAY_MS = 24 * 3600 * 1000;
const STALE_PING_MS = 15 * 60 * 1000; // sem sinal há 15 min
const ABANDONED_MS = 12 * 3600 * 1000; // sem sinal há 12 h = viagem abandonada
const CLOCK_TOLERANCE_MS = 15 * 60 * 1000;
const MAX_ROUTE_POINTS = 250;
const DRIVER_TYPES = ["own", "third_party"];
// Equivalência em árvores: estimativa pública (~22 kg de CO₂ por árvore adulta ao
// ano), a mesma usada no ranking e no feed de engajamento. Não é medição por árvore.
const KG_PER_TREE = 22;

// Placas do piloto: sem foto/validação de placa e hodômetro. Para encerrar o
// piloto, esvazie esta lista e publique de novo (viagens antigas ficam marcadas
// com pilotMode: true).
const PILOT_PLATES = new Set(["JHA5665", "EVC0B27"]);

function normPlate(p) {
  return String(p || "").replace(/[^A-Z0-9]/gi, "").toUpperCase();
}

function isPilotPlate(p) {
  return PILOT_PLATES.has(normPlate(p));
}

function toMs(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (v instanceof Date) return v.getTime();
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v.seconds === "number") return v.seconds * 1000 + Math.floor((v.nanoseconds || 0) / 1e6);
  if (typeof v === "string") {
    const str = v.trim();
    // Data e hora SEM fuso ("2026-10-24T12:21:04.123"): versões antigas do app
    // mandavam a hora local do celular assim, e o servidor lia como UTC (3 h a
    // mais no Brasil, o que marcava toda viagem como "horário difere 180 min").
    // O app é do Brasil: sem fuso, vale o horário de Brasília. O "Z" explícito
    // evita que o Node leia a string no fuso da máquina (resultado igual em
    // qualquer computador).
    if (/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?$/.test(str)) {
      const asUtc = Date.parse(str.replace(" ", "T") + "Z");
      return Number.isNaN(asUtc) ? null : asUtc - BR_OFFSET_MS;
    }
    const t = Date.parse(str);
    return Number.isNaN(t) ? null : t;
  }
  return null;
}

// Veículo da empresa = cadastrado pela conta PJ (userId == companyId).
function isCompanyOwned(vehicle) {
  return !!(vehicle && vehicle.companyId && vehicle.userId === vehicle.companyId);
}

// Quem pode dirigir qual veículo:
//  - o dono do veículo (motorista que cadastrou o próprio caminhão/carro);
//  - qualquer motorista da empresa (próprio ou terceiro) em veículo da empresa.
// Veículo particular de um motorista nunca é liberado para outro motorista.
function canUseVehicle(vehicle, userId, userCompanyId) {
  if (!vehicle) return {allowed: false, reason: "not_found"};
  if (vehicle.userId === userId) return {allowed: true, via: "owner"};
  if (isCompanyOwned(vehicle) && userCompanyId && vehicle.companyId === userCompanyId) {
    return {allowed: true, via: "company_fleet"};
  }
  return {allowed: false, reason: "not_yours"};
}

// Crédito de viagem elétrica vai para quem é dono do veículo: em veículo da
// empresa dirigido por motorista (principalmente terceiro), o crédito é da empresa.
function creditRecipient(vehicle, userId) {
  return isCompanyOwned(vehicle) ? vehicle.companyId : userId;
}

function parseOdometer(text) {
  if (text === null || text === undefined) return null;
  const digits = String(text).replace(/\D/g, "");
  if (!digits || digits.length > 8) return null;
  return parseInt(digits, 10);
}

// Cruza a distância do GPS com a diferença de hodômetro. Nunca bloqueia: só
// devolve o motivo para a viagem ir marcada para revisão do gestor.
function crossCheckOdometer({gpsKm, startText, endText}) {
  const startKm = parseOdometer(startText);
  const endKm = parseOdometer(endText);
  if (startKm === null || endKm === null) {
    return {startKm, endKm, odometerKm: null, reason: null};
  }
  const odometerKm = endKm - startKm;
  if (odometerKm <= 0) {
    return {
      startKm, endKm, odometerKm,
      reason: `Hodômetro final (${endKm}) não é maior que o inicial (${startKm}).`,
    };
  }
  if (odometerKm > 3000) {
    return {
      startKm, endKm, odometerKm,
      reason: `Diferença de hodômetro implausível para uma viagem (${odometerKm} km).`,
    };
  }
  const diff = Math.abs(odometerKm - gpsKm);
  if (diff > Math.max(5, odometerKm * 0.25)) {
    return {
      startKm, endKm, odometerKm,
      reason: `Distância do GPS (${gpsKm.toFixed(1)} km) diverge do hodômetro (${odometerKm} km).`,
    };
  }
  return {startKm, endKm, odometerKm, reason: null};
}

// Hodômetro inicial menor que o final da viagem anterior (tolerância de 50 km).
function odometerContinuityReason(newStartText, priorEndText, toleranceKm = 50) {
  const s = parseOdometer(newStartText);
  const e = parseOdometer(priorEndText);
  if (s === null || e === null) return null;
  if (s < e - toleranceKm) {
    return `Hodômetro inicial (${s}) menor que o final da viagem anterior (${e}).`;
  }
  return null;
}

function clockSkewReason(clientEndMs, serverNowMs, toleranceMs = CLOCK_TOLERANCE_MS) {
  if (clientEndMs === null || clientEndMs === undefined) return null;
  const skew = Math.abs(serverNowMs - clientEndMs);
  if (skew > toleranceMs) {
    return `Horário do celular difere do servidor em ${Math.round(skew / 60000)} min.`;
  }
  return null;
}

function joinReasons(list) {
  const r = list.filter(Boolean);
  return r.length ? r.join(" | ") : null;
}

// Aceita [[lat,lng],...] ou [{lat,lng},...]; descarta lixo; reduz para no máximo
// `max` pontos mantendo primeiro e último. Coordenadas com 5 casas (~1 m).
function downsampleRoute(points, max = MAX_ROUTE_POINTS) {
  if (!Array.isArray(points)) return [];
  const clean = [];
  for (const p of points) {
    let lat;
    let lng;
    if (Array.isArray(p)) {
      lat = Number(p[0]);
      lng = Number(p[1]);
    } else if (p && typeof p === "object") {
      lat = Number(p.lat);
      lng = Number(p.lng);
    } else {
      continue;
    }
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) continue;
    clean.push([Math.round(lat * 1e5) / 1e5, Math.round(lng * 1e5) / 1e5]);
  }
  if (clean.length <= max) return clean;
  const out = [];
  const step = (clean.length - 1) / (max - 1);
  for (let i = 0; i < max; i++) out.push(clean[Math.round(i * step)]);
  return out;
}

// Number(null) é 0 e Number("") é 0: sem este filtro, "sem coordenada" viraria a ilha (0,0).
function numOrNaN(v) {
  if (v === null || v === undefined || typeof v === "boolean") return NaN;
  if (typeof v === "string" && v.trim() === "") return NaN;
  return Number(v);
}

function validCoord(lat, lng) {
  const a = numOrNaN(lat);
  const b = numOrNaN(lng);
  return Number.isFinite(a) && Number.isFinite(b) && a >= -90 && a <= 90 && b >= -180 && b <= 180 &&
    !(a === 0 && b === 0);
}

// ---------- Datas no fuso de Brasília ----------

function brParts(ms) {
  const d = new Date(ms + BR_OFFSET_MS);
  return {y: d.getUTCFullYear(), m: d.getUTCMonth(), d: d.getUTCDate(), dow: d.getUTCDay()};
}

function startOfDay(ms) {
  const p = brParts(ms);
  return Date.UTC(p.y, p.m, p.d) - BR_OFFSET_MS;
}

function dayKey(ms) {
  const p = brParts(ms);
  return `${p.y}-${String(p.m + 1).padStart(2, "0")}-${String(p.d).padStart(2, "0")}`;
}

// Hoje, semana (começa na segunda) e mês, sempre em horário de Brasília.
function periodBounds(now) {
  const p = brParts(now);
  const sod = startOfDay(now);
  // "Semana" = últimos 7 dias (hoje + 6 anteriores). A semana de calendário
  // (a partir de segunda) deixava a lista vazia toda segunda-feira, que é
  // justamente quando o gestor confere a semana que passou.
  return {
    day: sod,
    week: sod - 6 * DAY_MS,
    month: Date.UTC(p.y, p.m, 1) - BR_OFFSET_MS,
  };
}

// ---------- Aprovação de viagens ----------
// Viagem de motorista de empresa só entra nos indicadores (e gera crédito)
// depois que o gestor aprova. Viagem antiga, sem o campo, vale como aprovada.
const APPROVAL_STATUSES = ["pending", "approved", "rejected"];

function approvalOf(t) {
  const s = t && t.approvalStatus;
  return APPROVAL_STATUSES.includes(s) ? s : "approved";
}

function isApproved(t) {
  return approvalOf(t) === "approved";
}

// Precisa de atenção do gestor: alerta automático ou evidência incompleta
// (placa/hodômetro sem foto). A viagem-piloto não exige foto.
function tripNeedsAttention(t) {
  if (!t) return false;
  if (t.flaggedForReview === true) return true;
  if (t.pilotMode === true) return false;
  return !(t.plateImageURL && t.odometerStartImageURL && t.odometerEndImageURL);
}

// Motorista de empresa (não é a própria conta PJ) tem a viagem avaliada pelo gestor.
function requiresApproval(userId, companyId) {
  return !!(companyId && companyId !== userId);
}


// ---------- Rastreabilidade do dado (o que é registrado, calculado, validado e comprovado) ----------
// Alimenta o relatório da empresa: separa o que foi REGISTRADO (km, fotos, GPS),
// o que foi CALCULADO (emissão estimada pelo fator do combustível), o que foi
// VALIDADO (aprovação do gestor) e o que tem COMPROVAÇÃO (fotos, registro de
// aposentadoria). Estimativa nunca é apresentada como medição nem como compensação.
function fuelInfo(vehicleType, tables) {
  const t = tables || {};
  const comb = t.COMBUSTION_TABLE && t.COMBUSTION_TABLE[vehicleType];
  if (comb) {
    const f = t.FUEL_FACTORS ? t.FUEL_FACTORS[comb.fuel] : null;
    return {fuel: comb.fuel, basis: f ? `${f} kg CO₂ por litro, ${comb.kmpl} km/l` : `${comb.kmpl} km/l`};
  }
  if (t.ELECTRIC_TABLE && t.ELECTRIC_TABLE[vehicleType]) {
    const e = t.ELECTRIC_TABLE[vehicleType];
    return {fuel: "eletricidade", basis: `${e.kwhpkm} kWh/km, rede elétrica do Brasil; evitado vs. ${e.baseline}`};
  }
  if (t.HYBRID_TYPES && t.HYBRID_TYPES.includes(vehicleType)) {
    return {fuel: "híbrido", basis: "50% do fator de um carro a gasolina pequeno"};
  }
  return {fuel: "outro", basis: "fator por km da categoria"};
}

function buildTraceability({trips = [], offsets = [], certified = [], tables = null, now, issuedBy = ""}) {
  const list = trips.map((t) => ({raw: t, n: normalizeTrip(t)})).filter((x) => x.n.endMs !== null);
  const counts = {total: list.length, approved: 0, pending: 0, rejected: 0, complete: 0, incomplete: 0};
  let kmRegistered = 0;
  let kmComplete = 0;
  let kmOdometer = 0;
  const fuels = new Map();
  for (const {raw, n} of list) {
    counts[n.approval]++;
    if (n.approval === "rejected") continue;
    // completa = GPS do servidor + fotos (ou placa-piloto) e sem alerta
    const gps = raw.calculationMethod === "gps_server_verified";
    const complete = gps && !tripNeedsAttention(raw);
    if (complete) counts.complete++; else counts.incomplete++;
    if (n.approval !== "approved") continue;
    kmRegistered += n.km;
    if (complete) kmComplete += n.km;
    if (Number(raw.odometerKm) > 0) kmOdometer += n.km;
    const key = raw.vehicleType || "desconhecido";
    const f = fuels.get(key) || {vehicleType: key, ...fuelInfo(key, tables), trips: 0, km: 0, co2EmittedKg: 0, co2SavedKg: 0};
    f.trips++;
    f.km += n.km;
    f.co2EmittedKg += n.co2Kg;
    f.co2SavedKg += n.co2SavedKg;
    fuels.set(key, f);
  }
  const fuelRows = [...fuels.values()].map((f) => ({
    ...f,
    km: round(f.km, 1),
    co2EmittedKg: round(f.co2EmittedKg, 2),
    co2SavedKg: round(f.co2SavedKg, 2),
    factorKgPerKm: f.km > 0 ? round(f.co2EmittedKg / f.km, 3) : 0,
  })).sort((a, b) => b.km - a.km);
  const orders = Array.isArray(certified) ? certified : [];
  const tonnesOf = (o) => Number(o.tonnes) || 0;
  const acquired = orders.filter((o) => o.status === "paid" || o.status === "retired");
  const retired = orders.filter((o) => o.status === "retired");
  const retiredT = retired.reduce((a, o) => a + (Number(o.retirement && o.retirement.quantity) || tonnesOf(o)), 0);
  const estimatedKg = fuelRows.reduce((a, f) => a + f.co2EmittedKg, 0);
  return {
    issuedAtMs: now,
    km: {
      registered: round(kmRegistered, 1),
      withFullProof: round(kmComplete, 1),
      withOdometerCheck: round(kmOdometer, 1),
      source: "GPS da viagem, conferido no servidor, e fotos da placa e do hodômetro",
    },
    trips: counts,
    fuels: fuelRows,
    estimatedCo2Kg: round(estimatedKg, 2),
    method: "Estimativa: km registrados × fator de emissão do combustível da categoria do veículo. " +
      "Não é medição direta nem compensação efetivada.",
    credits: {
      b2yCoinOffsetKg: round(offsets.reduce((a, o) => a + (Number(o.offsetAmountKg) || 0), 0), 2),
      certifiedAcquiredTonnes: round(acquired.reduce((a, o) => a + tonnesOf(o), 0), 3),
      certifiedRetiredTonnes: round(retiredT, 3),
      certifiedRetiredOrders: retired.length,
      certifiedRetiredWithEvidence: retired.filter((o) => o.retirement && (o.retirement.retirementUrl ||
        o.retirement.certificateUrl || (o.retirement.serials && String(o.retirement.serials).length))).length,
    },
    validation: {validatedBy: issuedBy, approvedTrips: counts.approved, issuedAtMs: now},
  };
}

// ---------- Agregação do cockpit ----------

function emptyStats() {
  return {trips: 0, km: 0, co2Kg: 0, co2SavedKg: 0, flagged: 0};
}

function round(n, d = 2) {
  const f = Math.pow(10, d);
  return Math.round((Number(n) || 0) * f) / f;
}

function roundStats(s) {
  return {
    ...s,
    km: round(s.km, 1),
    co2Kg: round(s.co2Kg, 2),
    co2SavedKg: round(s.co2SavedKg, 2),
  };
}

function normalizeTrip(t) {
  return {
    id: t.id,
    userId: t.userId,
    vehicleId: t.vehicleId,
    startMs: toMs(t.startTime),
    endMs: toMs(t.endTime) ?? toMs(t.createdAt),
    km: Number(t.distanceKm) || 0,
    co2Kg: Number(t.co2EmittedKg) || 0,
    co2SavedKg: Number(t.co2SavedKg) || 0,
    credits: Number(t.creditsEarned) || 0,
    flagged: t.flaggedForReview === true,
    approval: approvalOf(t),
    attention: tripNeedsAttention(t),
  };
}

function normalizeActive(a, now) {
  const startMs = toMs(a.startTime);
  const lastPingMs = toMs(a.lastPingAt) ?? startMs;
  const sincePing = now - (lastPingMs ?? now);
  return {
    userId: a.userId,
    driverName: a.driverName || "Motorista",
    driverType: a.driverType || "own",
    vehicleId: a.vehicleId,
    plate: a.licensePlate || "",
    vehicleName: a.vehicleName || "",
    origin: a.origin || "",
    startMs,
    lastPingMs,
    distanceKm: round(a.distanceKm, 2),
    lastLat: a.lastLat ?? a.startLat ?? null,
    lastLng: a.lastLng ?? a.startLng ?? null,
    minutesElapsed: startMs ? Math.max(0, Math.round((now - startMs) / 60000)) : 0,
    stale: sincePing > STALE_PING_MS,
    abandoned: sincePing > ABANDONED_MS,
  };
}

/*
 * Parâmetros (input):
 *  trips      viagens finalizadas (documentos já em objeto simples)
 *  active     viagens em andamento
 *  vehicles   [{id, licensePlate, name, ...}]
 *  drivers    [{id, fullName, driverType, driverActive, thirdPartyCompany}]
 *  offsets    [{offsetAmountKg, createdAt}]
 *  now       ms
 *  range     'day' | 'week' | 'month' (período das tabelas por motorista/veículo)
 */
function buildCockpit({trips = [], pendingTrips = [], active = [], vehicles = [], drivers = [], offsets = [], now, range = "month"}) {
  const bounds = periodBounds(now);
  const rangeStart = bounds[range] ?? bounds.month;
  const allTrips = trips.map(normalizeTrip).filter((t) => t.endMs !== null);
  // Só viagem aprovada entra nos indicadores, na compensação, nos selos e no ranking.
  const nTrips = allTrips.filter((t) => t.approval === "approved");
  const pendingMap = new Map();
  for (const t of [...allTrips, ...pendingTrips.map(normalizeTrip).filter((x) => x.endMs !== null)]) {
    if (t.approval === "pending" && t.id) pendingMap.set(t.id, t);
  }
  const pendingList = [...pendingMap.values()];
  const nActive = active.map((a) => normalizeActive(a, now));
  const live = nActive.filter((a) => !a.abandoned);
  const abandoned = nActive.filter((a) => a.abandoned);

  const periods = {};
  for (const key of ["day", "week", "month"]) {
    const start = bounds[key];
    const s = emptyStats();
    let started = 0;
    let finished = 0;
    for (const t of nTrips) {
      if (t.endMs >= start) {
        s.trips++;
        s.km += t.km;
        s.co2Kg += t.co2Kg;
        s.co2SavedKg += t.co2SavedKg;
        if (t.flagged) s.flagged++;
        finished++;
      }
      if (t.startMs !== null && t.startMs >= start) started++;
    }
    for (const a of live) if (a.startMs !== null && a.startMs >= start) started++;
    let offsetKg = 0;
    for (const o of offsets) {
      const ms = toMs(o.createdAt);
      if (ms !== null && ms >= start) offsetKg += Number(o.offsetAmountKg) || 0;
    }
    const rs = roundStats(s);
    periods[key] = {
      ...rs,
      started,
      finished,
      offsetKg: round(offsetKg, 2),
      netCo2Kg: round(s.co2Kg - offsetKg, 2),
      co2PerKm: s.km > 0 ? round(s.co2Kg / s.km, 3) : 0,
      treesEquivalent: round(s.co2SavedKg / KG_PER_TREE, 2),
    };
  }

  // Saldo em aberto da empresa (todo o histórico): emissão das viagens APROVADAS
  // (motoristas + gestor) menos tudo o que já foi compensado. É o "a compensar".
  const lifeStats = emptyStats();
  for (const t of nTrips) {
    lifeStats.trips++;
    lifeStats.km += t.km;
    lifeStats.co2Kg += t.co2Kg;
    lifeStats.co2SavedKg += t.co2SavedKg;
  }
  const lifeOffsetKg = offsets.reduce((a, o) => a + (Number(o.offsetAmountKg) || 0), 0);
  const balance = {
    ...roundStats(lifeStats),
    offsetKg: round(lifeOffsetKg, 2),
    toOffsetKg: Math.max(0, round(lifeStats.co2Kg - lifeOffsetKg, 2)),
  };

  // Benefícios da frota (todo o histórico aprovado): o que os veículos limpos
  // (elétricos etc.) evitaram, mais o que a empresa já compensou. É o que o
  // cockpit mostra para o gestor, já que o veículo elétrico emite ~0 e, sem isso,
  // a contribuição dele ficaria invisível.
  const cleanTrips = nTrips.filter((t) => t.co2SavedKg > 0);
  const avoidedKg = cleanTrips.reduce((a, t) => a + t.co2SavedKg, 0);
  const benefits = {
    co2AvoidedKg: round(avoidedKg, 2),
    cleanTrips: cleanTrips.length,
    cleanKm: round(cleanTrips.reduce((a, t) => a + t.km, 0), 1),
    coinsEarned: round(cleanTrips.reduce((a, t) => a + t.credits, 0), 2),
    offsetKg: round(lifeOffsetKg, 2),
    totalImpactKg: round(avoidedKg + lifeOffsetKg, 2),
    treesEquivalent: round((avoidedKg + lifeOffsetKg) / KG_PER_TREE, 2),
    kgPerTree: KG_PER_TREE,
  };

  // Tabelas do período escolhido
  const driverRows = new Map();
  const ensureDriver = (id) => {
    if (!driverRows.has(id)) driverRows.set(id, {userId: id, ...emptyStats(), pending: 0, lastTripMs: null, inRoute: false});
    return driverRows.get(id);
  };
  const vehicleRows = new Map();
  const ensureVehicle = (id) => {
    if (!vehicleRows.has(id)) vehicleRows.set(id, {vehicleId: id, ...emptyStats(), lastTripMs: null, inRoute: false});
    return vehicleRows.get(id);
  };
  for (const d of drivers) ensureDriver(d.id);
  for (const v of vehicles) ensureVehicle(v.id);
  for (const t of nTrips) {
    const lastKey = (row) => {
      if (row.lastTripMs === null || t.endMs > row.lastTripMs) row.lastTripMs = t.endMs;
    };
    if (t.userId) lastKey(ensureDriver(t.userId));
    if (t.vehicleId) lastKey(ensureVehicle(t.vehicleId));
    if (t.endMs < rangeStart) continue;
    for (const row of [t.userId ? ensureDriver(t.userId) : null, t.vehicleId ? ensureVehicle(t.vehicleId) : null]) {
      if (!row) continue;
      row.trips++;
      row.km += t.km;
      row.co2Kg += t.co2Kg;
      row.co2SavedKg += t.co2SavedKg;
      if (t.flagged) row.flagged++;
    }
  }
  for (const t of pendingList) {
    if (t.userId) ensureDriver(t.userId).pending++;
  }
  for (const a of live) {
    if (a.userId) ensureDriver(a.userId).inRoute = true;
    if (a.vehicleId) ensureVehicle(a.vehicleId).inRoute = true;
  }

  const driverInfo = new Map(drivers.map((d) => [d.id, d]));
  const byDriver = [...driverRows.values()].map((r) => {
    const info = driverInfo.get(r.userId) || {};
    return {
      ...roundStats(r),
      name: info.fullName || info.name || "Motorista",
      driverType: info.driverType || "own",
      thirdPartyCompany: info.thirdPartyCompany || null,
      active: info.driverActive !== false,
    };
  }).sort((a, b) => b.co2Kg - a.co2Kg || b.km - a.km);

  const vehicleInfo = new Map(vehicles.map((v) => [v.id, v]));
  const byVehicle = [...vehicleRows.values()].map((r) => {
    const info = vehicleInfo.get(r.vehicleId) || {};
    return {
      ...roundStats(r),
      plate: info.licensePlate || "",
      name: info.name || "",
      type: info.type || null,
    };
  }).sort((a, b) => b.co2Kg - a.co2Kg || b.km - a.km);

  // Série diária (14 dias) para o gráfico de barras
  const daily = [];
  const todayStart = bounds.day;
  const idxByKey = new Map();
  for (let i = 13; i >= 0; i--) {
    const ms = todayStart - i * DAY_MS;
    const key = dayKey(ms + 12 * 3600 * 1000);
    idxByKey.set(key, daily.length);
    daily.push({date: key, trips: 0, km: 0, co2Kg: 0});
  }
  for (const t of nTrips) {
    const k = dayKey(t.endMs);
    if (!idxByKey.has(k)) continue;
    const row = daily[idxByKey.get(k)];
    row.trips++;
    row.km += t.km;
    row.co2Kg += t.co2Kg;
  }
  for (const row of daily) {
    row.km = round(row.km, 1);
    row.co2Kg = round(row.co2Kg, 2);
  }

  const activeDrivers = drivers.filter((d) => d.driverActive !== false);
  const totals = {
    vehicles: vehicles.length,
    vehiclesInRoute: new Set(live.map((a) => a.vehicleId)).size,
    drivers: drivers.length,
    driversActive: activeDrivers.length,
    driversInactive: drivers.length - activeDrivers.length,
    driversOwn: drivers.filter((d) => (d.driverType || "own") === "own").length,
    driversThirdParty: drivers.filter((d) => d.driverType === "third_party").length,
    driversInRoute: new Set(live.map((a) => a.userId)).size,
    inRoute: live.length,
    abandoned: abandoned.length,
  };
  totals.vehiclesIdle = Math.max(0, totals.vehicles - totals.vehiclesInRoute);

  const pending = {
    trips: pendingList.length,
    km: round(pendingList.reduce((a, t) => a + t.km, 0), 1),
    co2Kg: round(pendingList.reduce((a, t) => a + t.co2Kg, 0), 2),
    co2SavedKg: round(pendingList.reduce((a, t) => a + t.co2SavedKg, 0), 2),
    needAttention: pendingList.filter((t) => t.attention).length,
    oldestMs: pendingList.length ? Math.min(...pendingList.map((t) => t.endMs)) : null,
  };
  const rejectedMonth = allTrips.filter((t) => t.approval === "rejected" && t.endMs >= bounds.month).length;

  return {
    generatedAt: now,
    range,
    totals,
    pending,
    rejectedMonth,
    balance,
    benefits,
    periods,
    active: [...live, ...abandoned].sort((a, b) => (a.startMs || 0) - (b.startMs || 0)),
    byDriver,
    byVehicle,
    daily,
  };
}

module.exports = {
  BR_OFFSET_MS, DAY_MS, STALE_PING_MS, ABANDONED_MS, CLOCK_TOLERANCE_MS, MAX_ROUTE_POINTS, DRIVER_TYPES,
  KG_PER_TREE, PILOT_PLATES, isPilotPlate, normPlate, toMs, isCompanyOwned, canUseVehicle, creditRecipient, parseOdometer,
  crossCheckOdometer, odometerContinuityReason, clockSkewReason, joinReasons,
  downsampleRoute, validCoord, brParts, startOfDay, dayKey, periodBounds, buildCockpit, normalizeTrip,
  APPROVAL_STATUSES, approvalOf, isApproved, tripNeedsAttention, requiresApproval, buildTraceability,
};
