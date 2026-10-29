// functions/aviation.js
//
// Módulo de voos: o passageiro lê o cartão de embarque (código IATA BCBP) ou informa o voo
// manualmente; o servidor valida, calcula a emissão e registra. Cada cartão de embarque conta
// uma única vez em toda a plataforma (o ID do documento é um hash do voo).
//
// A compensação usa o mesmo B2Y Coin dos outros módulos (1 coin = 1 kg) e fica REGISTRADA na
// plataforma. A aposentadoria de crédito certificado fica "pending_supplier" até existir
// contrato com um fornecedor de crédito certificado.
//
// Coleção: flight_records/{hash}. Leitura e escrita só por estas funções.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {logger} = require("firebase-functions");
const admin = require("firebase-admin");
const core = require("./aviation_core");

if (!admin.apps.length) {
  admin.initializeApp();
}
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;
const Timestamp = admin.firestore.Timestamp;

const REGION = "southamerica-east1";
const MAX_FLIGHTS_LISTED = 200;
const VALID_CABINS = ["economy", "premium", "business", "first"];

function requireAuth(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Faça login para continuar.");
  }
  return request.auth.uid;
}

function toHttpsError(error) {
  if (error instanceof HttpsError) return error;
  if (error instanceof core.AviationError) {
    return new HttpsError(error.code, error.message);
  }
  logger.error("aviation: erro inesperado", error);
  return new HttpsError("internal", "Não foi possível concluir. Tente de novo.");
}

function isoDate(date) {
  return date.toISOString().slice(0, 10);
}

function serialize(id, data) {
  const flightDate = data.flightDate && data.flightDate.toDate ? data.flightDate.toDate() : null;
  const offset = data.offset || {};
  return {
    id,
    origin: data.origin,
    destination: data.destination,
    originCity: data.originCity || "",
    destinationCity: data.destinationCity || "",
    carrier: data.carrier || "",
    flightNumber: data.flightNumber || "",
    flightDate: flightDate ? isoDate(flightDate) : null,
    distanceKm: data.distanceKm || 0,
    cabin: data.cabin || "economy",
    cabinSource: data.cabinSource || "manual",
    co2Kg: data.co2Kg || 0,
    evidence: data.evidence || "manual",
    status: data.status || "seed_to_validate",
    flaggedForReview: !!data.flaggedForReview,
    offsetStatus: offset.status || "none",
    retirementStatus: (data.retirement && data.retirement.status) || "none",
  };
}

// ---------------------------------------------------------------------------
// submitFlight
//  - {raw: "<texto do código de barras>", cabin?: "economy|premium|business|first"}
//  - {manual: {origin, destination, date: "AAAA-MM-DD", flightNumber?, cabin?}}
// ---------------------------------------------------------------------------
exports.submitFlight = onCall({region: REGION}, async (request) => {
  const uid = requireAuth(request);
  const data = request.data || {};

  try {
    let docId;
    let record;
    const now = new Date();
    const userSnap = await db.collection("users").doc(uid).get();
    const fullName = userSnap.exists ? userSnap.data().fullName : null;

    if (typeof data.raw === "string" && data.raw.trim()) {
      const leg = core.parseBoardingPass(data.raw);
      const flightDate = core.resolveFlightDate(leg.julian, now);
      const requestedCabin = VALID_CABINS.includes(data.cabin) ? data.cabin : null;
      const cabin = requestedCabin || core.cabinFromCompartment(leg.compartment);
      const emission = core.computeEmission(leg.origin, leg.destination, cabin);
      const nameMatch = core.nameMatchesAccount(leg.passengerName, fullName);

      docId = core.boardingPassKey(leg);
      record = {
        ...emission,
        carrier: leg.carrier,
        flightNumber: leg.flightNumber,
        flightDate: Timestamp.fromDate(flightDate),
        cabinSource: requestedCabin ? "user" : "inferred_from_pass",
        evidence: "boarding_pass",
        nameMatchesAccount: nameMatch,
        flaggedForReview: nameMatch === false,
        flagReason: nameMatch === false ?
          "O nome do cartão de embarque não confere com o nome da conta." : null,
      };
    } else if (data.manual && typeof data.manual === "object") {
      const m = data.manual;
      const origin = String(m.origin || "").trim().toUpperCase();
      const destination = String(m.destination || "").trim().toUpperCase();
      const dateText = String(m.date || "").trim();
      if (!/^\d{4}-\d{2}-\d{2}$/.test(dateText)) {
        throw new HttpsError("invalid-argument", "Informe a data do voo.");
      }
      const flightDate = new Date(`${dateText}T00:00:00Z`);
      if (Number.isNaN(flightDate.getTime())) {
        throw new HttpsError("invalid-argument", "Data do voo inválida.");
      }
      const diffDays = Math.round((flightDate - now) / (24 * 60 * 60 * 1000));
      if (diffDays < -365 || diffDays > 30) {
        throw new HttpsError("invalid-argument",
            "A data do voo precisa estar entre 12 meses atrás e 30 dias à frente.");
      }
      const requestedCabin = VALID_CABINS.includes(m.cabin) ? m.cabin : "economy";
      const emission = core.computeEmission(origin, destination, requestedCabin);
      const flightNumber = String(m.flightNumber || "").trim().toUpperCase().slice(0, 8);

      docId = core.manualKey(uid, emission.origin, emission.destination, dateText, flightNumber);
      record = {
        ...emission,
        carrier: "",
        flightNumber,
        flightDate: Timestamp.fromDate(flightDate),
        cabinSource: "user",
        evidence: "manual",
        nameMatchesAccount: null,
        flaggedForReview: false,
        flagReason: null,
      };
    } else {
      throw new HttpsError("invalid-argument", "Envie o código do cartão de embarque ou os dados do voo.");
    }

    const ref = db.collection("flight_records").doc(docId);
    await db.runTransaction(async (tx) => {
      const existing = await tx.get(ref);
      if (existing.exists) {
        throw new HttpsError("already-exists",
            "Este voo já foi registrado. Cada cartão de embarque conta uma única vez.");
      }
      tx.set(ref, {
        ...record,
        userId: uid,
        status: "seed_to_validate",
        offset: {status: "none"},
        retirement: {status: "none"},
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    return {flight: serialize(docId, {...record, userId: uid})};
  } catch (error) {
    throw toHttpsError(error);
  }
});

// ---------------------------------------------------------------------------
// listMyFlights
// ---------------------------------------------------------------------------
exports.listMyFlights = onCall({region: REGION}, async (request) => {
  const uid = requireAuth(request);
  try {
    const snap = await db.collection("flight_records").where("userId", "==", uid).get();
    const flights = snap.docs
        .map((doc) => ({doc, time: doc.data().flightDate ? doc.data().flightDate.toMillis() : 0}))
        .sort((a, b) => b.time - a.time)
        .slice(0, MAX_FLIGHTS_LISTED)
        .map(({doc}) => serialize(doc.id, doc.data()));

    let totalKg = 0;
    let offsetKg = 0;
    flights.forEach((flight) => {
      totalKg += flight.co2Kg;
      if (flight.offsetStatus === "recorded") offsetKg += flight.co2Kg;
    });
    const round = (n) => Math.round(n * 100) / 100;
    return {
      flights,
      totals: {
        flights: flights.length,
        totalKg: round(totalKg),
        offsetKg: round(offsetKg),
        pendingKg: round(totalKg - offsetKg),
      },
    };
  } catch (error) {
    throw toHttpsError(error);
  }
});

// ---------------------------------------------------------------------------
// compensateFlight — usa B2Y Coin (1 coin = 1 kg, igual ao restante da plataforma).
// ---------------------------------------------------------------------------
exports.compensateFlight = onCall({region: REGION}, async (request) => {
  const uid = requireAuth(request);
  const flightId = request.data && request.data.flightId;
  if (typeof flightId !== "string" || !flightId) {
    throw new HttpsError("invalid-argument", "Voo não informado.");
  }

  const flightRef = db.collection("flight_records").doc(flightId);
  const walletRef = db.collection("wallets").doc(uid);

  try {
    return await db.runTransaction(async (tx) => {
      const flightSnap = await tx.get(flightRef);
      if (!flightSnap.exists) {
        throw new HttpsError("not-found", "Voo não encontrado.");
      }
      const flight = flightSnap.data();
      if (flight.userId !== uid) {
        throw new HttpsError("permission-denied", "Este voo não pertence a você.");
      }
      if (flight.offset && flight.offset.status === "recorded") {
        throw new HttpsError("failed-precondition", "Este voo já foi compensado.");
      }
      if (flight.flaggedForReview) {
        throw new HttpsError("failed-precondition",
            "Este voo está em revisão. A compensação fica disponível depois da conferência.");
      }

      const coins = Math.round(Number(flight.co2Kg || 0) * 100) / 100;
      if (!(coins > 0)) {
        throw new HttpsError("failed-precondition", "Emissão do voo inválida.");
      }

      const walletSnap = await tx.get(walletRef);
      if (!walletSnap.exists) {
        throw new HttpsError("not-found", "Carteira não encontrada.");
      }
      const balance = Number(walletSnap.data().balance || 0);
      if (balance < coins) {
        throw new HttpsError("failed-precondition", "Saldo de B2Y Coins insuficiente.");
      }

      tx.update(walletRef, {balance: FieldValue.increment(-coins)});

      const offsetRef = db.collection("carbon_offsets").doc();
      tx.set(offsetRef, {
        userId: uid,
        offsetAmountKg: coins,
        coinsUsed: coins,
        method: "b2y_coins",
        flightId,
        source: "flight",
        createdAt: FieldValue.serverTimestamp(),
      });

      const txRef = db.collection("users").doc(uid).collection("transactions").doc();
      tx.set(txRef, {
        userId: uid,
        amount: -coins,
        type: "carbon_offset",
        description: `Compensação do voo ${flight.origin}→${flight.destination} (${coins.toFixed(2)} kg de CO₂)`,
        createdAt: FieldValue.serverTimestamp(),
      });

      tx.update(flightRef, {
        offset: {status: "recorded", offsetId: offsetRef.id, coins, at: FieldValue.serverTimestamp()},
        retirement: {status: "pending_supplier"},
      });

      return {success: true, coins, offsetId: offsetRef.id};
    });
  } catch (error) {
    throw toHttpsError(error);
  }
});
