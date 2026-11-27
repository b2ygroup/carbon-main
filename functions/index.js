// functions/index.js

const {onRequest, onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {setGlobalOptions} = require("firebase-functions/v2");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const corsLib = require("cors");
const admin = require("firebase-admin");
const Stripe = require("stripe");
const fleetCore = require("./fleet_core");

admin.initializeApp();

Object.assign(exports, require("./pricing"));
const db = getFirestore();

const allowedOrigins = [
  "https://carbono-tracker-app.web.app",
  "https://b2y-carbon-app.web.app",
  "http://localhost:58265",
  "http://localhost:63284",
  "http://localhost:50709",
  "http://localhost:62965",
  "http://localhost:56802",
  "http://localhost:53664",
];
// Middleware de CORS reservado pra uso futuro caso alguma função HTTP
// precise ser chamada direto do navegador (web) — hoje nenhuma usa,
// mantido aqui só como referência de origens permitidas.
// eslint-disable-next-line no-unused-vars
const cors = corsLib({
  origin: (origin, callback) => {
    if (!origin || allowedOrigins.includes(origin)) {
      callback(null, true);
    } else {
      callback(new Error(`A origem ${origin} não é permitida pelo CORS.`));
    }
  },
});

setGlobalOptions({region: "us-central1"});

// =================================================================
// FUNÇÕES HTTP (GOOGLE MAPS)
// =================================================================

const googleApiOptions = {
  secrets: ["GOOGLE_API_KEY_FROM_ENV"],
  cors: true,
};

exports.getPlaceAutocomplete = onRequest(googleApiOptions, async (request, response) => {
  const GOOGLE_API_KEY = process.env.GOOGLE_API_KEY_FROM_ENV;
  if (!GOOGLE_API_KEY) {
    logger.error("getPlaceAutocomplete: Chave de API do Google não disponível.");
    response.status(500).send({error: "Configuração do servidor incompleta."});
    return;
  }
  const inputText = request.query.input;
  if (!inputText) {
    response.status(400).send({error: "Parâmetro 'input' ausente."});
    return;
  }
  const apiUrl = `https://maps.googleapis.com/maps/api/place/autocomplete/json?input=${encodeURIComponent(inputText)}&types=(cities)&language=pt-BR&components=country:BR&key=${GOOGLE_API_KEY}`;
  try {
    const apiResponse = await fetch(apiUrl);
    const apiData = await apiResponse.json();
    response.status(200).send(apiData);
  } catch (error) {
    logger.error("getPlaceAutocomplete - Exceção:", error);
    response.status(500).send({error: "Falha ao chamar a API do Google."});
  }
});

exports.getDirections = onRequest(googleApiOptions, async (request, response) => {
  const GOOGLE_API_KEY = process.env.GOOGLE_API_KEY_FROM_ENV;
  if (!GOOGLE_API_KEY) {
    logger.error("getDirections: Chave de API do Google não disponível.");
    response.status(500).send({error: "Configuração do servidor incompleta."});
    return;
  }
  const origin = request.query.origin;
  const destination = request.query.destination;
  if (!origin || !destination) {
    response.status(400).send({error: "Parâmetros 'origin' ou 'destination' ausentes."});
    return;
  }
  const apiUrl = `https://maps.googleapis.com/maps/api/directions/json?origin=${encodeURIComponent(origin)}&destination=${encodeURIComponent(destination)}&key=${GOOGLE_API_KEY}&language=pt-BR`;
  try {
    const apiResponse = await fetch(apiUrl);
    const apiData = await apiResponse.json();
    response.status(200).send(apiData);
  } catch (error) {
    logger.error("getDirections - Exceção:", error);
    response.status(500).send({error: "Falha ao chamar a API do Google."});
  }
});

exports.getCityFromCoordinates = onRequest(googleApiOptions, async (request, response) => {
  const GOOGLE_API_KEY = process.env.GOOGLE_API_KEY_FROM_ENV;
  if (!GOOGLE_API_KEY) {
    logger.error("getCityFromCoordinates: Chave de API do Google não disponível.");
    response.status(500).send({error: "Configuração do servidor incompleta."});
    return;
  }
  const lat = request.query.lat;
  const lng = request.query.lng;
  if (!lat || !lng) {
    response.status(400).send({error: "Parâmetros 'lat' ou 'lng' ausentes."});
    return;
  }
  const apiUrl = `https://maps.googleapis.com/maps/api/geocode/json?latlng=${lat},${lng}&key=${GOOGLE_API_KEY}&language=pt-BR&result_type=locality`;
  try {
    const apiResponse = await fetch(apiUrl);
    const apiData = await apiResponse.json();
    response.status(200).send(apiData);
  } catch (error) {
    logger.error("getCityFromCoordinates - Exceção:", error);
    response.status(500).send({error: "Falha ao chamar a API do Google."});
  }
});

// =================================================================
// STRIPE
// =================================================================

exports.createStripeCheckout = onCall({
  region: "southamerica-east1",
  secrets: ["STRIPE_SECRET_KEY"],
}, async (request) => {
  const stripe = new Stripe(process.env.STRIPE_SECRET_KEY, {
    apiVersion: "2024-06-20",
  });
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  }
  const userId = request.auth.uid;
  const {priceId, costBRL, co2ToOffset, payment_method_types} = request.data;

  if (!priceId) {
    throw new HttpsError("invalid-argument", "O 'priceId' não foi fornecido.");
  }

  try {
    const appBaseUrl = "https://b2y-carbon-app.web.app";
    const metadata = {
      firebaseUID: userId,
      priceId: priceId,
      ...(co2ToOffset && {co2ToOffset: co2ToOffset.toString()}),
      ...(costBRL && {costBRL: costBRL.toString()}),
    };

    let lineItems;
    if (costBRL) {
      const quantityInCents = Math.round(costBRL * 100);
      lineItems = [{price: priceId, quantity: quantityInCents}];
    } else {
      lineItems = [{price: priceId, quantity: 1}];
    }

    const session = await stripe.checkout.sessions.create({
      payment_method_types: payment_method_types || ["card", "boleto"],
      mode: "payment",
      success_url: `${appBaseUrl}/payment-success`,
      cancel_url: `${appBaseUrl}/payment-cancel`,
      line_items: lineItems,
      client_reference_id: userId,
      metadata: metadata,
      expires_at: Math.floor(Date.now() / 1000) + (3600 * 24),
    });
    return {url: session.url};
  } catch (error) {
    logger.error(`Erro ao criar a sessão de checkout para ${userId}:`, error);
    throw new HttpsError("internal", "Não foi possível criar a sessão de pagamento.");
  }
});

const stripeCore = require("./stripe_core").createStripeCore({db, FieldValue, logger});
Object.assign(exports, require("./stripe_core").createStripeFunctions({
  db, FieldValue, logger, stripe: () => new Stripe(process.env.STRIPE_SECRET_KEY, {apiVersion: "2024-06-20"}),
}));

exports.stripeWebhook = onRequest({
  region: "southamerica-east1",
  secrets: ["STRIPE_SECRET_KEY", "STRIPE_WEBHOOK_SECRET"],
}, async (request, response) => {
  const stripe = new Stripe(process.env.STRIPE_SECRET_KEY);
  const webhookSecret = process.env.STRIPE_WEBHOOK_SECRET;

  let event;
  try {
    const signature = request.headers["stripe-signature"];
    event = stripe.webhooks.constructEvent(request.rawBody, signature, webhookSecret);
  } catch (err) {
    logger.error("⚠️ Erro na verificação da assinatura do Webhook:", err.message);
    response.status(400).send(`Webhook Error: ${err.message}`);
    return;
  }

  if (event.type === "checkout.session.completed" || event.type === "checkout.session.async_payment_succeeded") {
    const session = event.data.object;
    logger.info(`Stripe: ${event.type}`, session.id);
    try {
      const result = await stripeCore.handleCheckoutPaid(session, {asyncSucceeded: event.type === "checkout.session.async_payment_succeeded"});
      if (result.status === "bad-metadata") {
        response.status(400).send("Dados da metadata ausentes.");
        return;
      }
      logger.info(`Stripe: sessão ${session.id} -> ${result.status}`);
    } catch (error) {
      logger.error(`Erro ao executar a lógica de negócio para a sessão ${session.id}:`, error);
      response.status(500).send("Erro interno ao processar o pagamento.");
      return;
    }
  }

  response.status(200).send({received: true});
});

// =================================================================
// ADMINISTRAÇÃO
// =================================================================

exports.cleanupDuplicateVehicleModels = onCall({secrets: []}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Você precisa ser um administrador para executar esta operação.");
  }
  const collectionRef = admin.firestore().collection("vehicle_models");
  const snapshot = await collectionRef.get();
  if (snapshot.empty) {
    return {deletedCount: 0, keptCount: 0, message: "Coleção de modelos está vazia."};
  }
  const uniqueKeys = new Map();
  const docsToDelete = [];
  snapshot.forEach((doc) => {
    const data = doc.data();
    const key = `${data.make}-${data.model}`.toLowerCase().trim();
    if (uniqueKeys.has(key)) {
      docsToDelete.push(doc.ref);
    } else {
      uniqueKeys.set(key, doc.id);
    }
  });
  if (docsToDelete.length === 0) {
    return {deletedCount: 0, keptCount: uniqueKeys.size, message: "Nenhuma duplicata encontrada."};
  }
  const batch = admin.firestore().batch();
  docsToDelete.forEach((ref) => batch.delete(ref));
  await batch.commit();
  return {
    deletedCount: docsToDelete.length,
    keptCount: uniqueKeys.size,
    message: `Limpeza concluída. ${docsToDelete.length} duplicatas removidas.`,
  };
});

exports.grantAdminRole = onCall(async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores existentes podem conceder acesso de administrador.");
  }
  const userEmail = request.data.email;
  if (!userEmail) {
    throw new HttpsError("invalid-argument", "O e-mail não foi fornecido.");
  }
  try {
    const user = await admin.auth().getUserByEmail(userEmail);
    await admin.auth().setCustomUserClaims(user.uid, {admin: true});
    return {message: `Sucesso! ${userEmail} agora é um administrador.`};
  } catch (error) {
    throw new HttpsError("internal", `Erro ao processar a solicitação: ${error.message}`);
  }
});

// =================================================================
// CARTEIRA
// =================================================================

exports.initializeWallet = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const callerId = request.auth.uid;
  const {userId} = request.data;
  if (!userId) throw new HttpsError("invalid-argument", "userId ausente.");

  if (callerId !== userId) {
    const targetUserSnap = await db.collection("users").doc(userId).get();
    const companyId = targetUserSnap.exists ? targetUserSnap.data().companyId : null;
    if (companyId !== callerId) {
      throw new HttpsError("permission-denied", "Você só pode inicializar sua própria carteira.");
    }
  }

  const walletRef = db.collection("wallets").doc(userId);
  const existing = await walletRef.get();
  if (existing.exists) {
    return {success: true, alreadyExisted: true};
  }

  await walletRef.set({
    balance: 0.0,
    locked_balance: 0.0,
    userId,
    createdAt: FieldValue.serverTimestamp(),
  });

  return {success: true, alreadyExisted: false};
});

exports.purchaseProduct = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {productId} = request.data;
  if (!productId) throw new HttpsError("invalid-argument", "productId ausente.");

  const productRef = db.collection("products").doc(productId);
  const walletRef = db.collection("wallets").doc(userId);

  return db.runTransaction(async (transaction) => {
    const productSnap = await transaction.get(productRef);
    const walletSnap = await transaction.get(walletRef);
    if (!productSnap.exists) throw new HttpsError("not-found", "Produto não encontrado.");
    const product = productSnap.data();
    if (product.isActive === false) throw new HttpsError("failed-precondition", "Produto indisponível.");
    if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");

    const coinsNeeded = Number(product.priceCoins || 0);
    const balance = Number(walletSnap.data().balance || 0);
    if (balance < coinsNeeded) throw new HttpsError("failed-precondition", "Saldo de B2Y Coins insuficiente.");

    transaction.update(walletRef, {balance: FieldValue.increment(-coinsNeeded)});

    const purchaseRef = db.collection("purchases").doc();
    transaction.set(purchaseRef, {
      userId, productId, productName: product.name,
      coinsSpent: coinsNeeded, createdAt: FieldValue.serverTimestamp(),
    });

    const txRef = db.collection("users").doc(userId).collection("transactions").doc();
    transaction.set(txRef, {
      userId, amount: -coinsNeeded, type: "marketplace_purchase",
      description: `Compra de "${product.name}"`, createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});

// Mercado P2P (Trade): ver functions/p2p.js
Object.assign(exports, require("./p2p").createP2PFunctions({db, FieldValue, logger}));

// =================================================================
// VIAGEM
// =================================================================

const {calculateTripEmissions} = require("./emissions");

async function resolveCompanyId(userId) {
  const ownDoc = await db.collection("users").doc(userId).get();
  const ownData = ownDoc.exists ? ownDoc.data() : {};
  if (ownData.accountType === "PJ") return userId;
  if (ownData.companyId) return ownData.companyId;
  return null;
}

// =================================================================
// ESPERA / BOMBEAMENTO
// =================================================================

const IDLE_DIESEL_LITERS_PER_HOUR = 4.0;
const DIESEL_CO2_PER_LITER = 2.7;
const MAX_IDLE_SESSION_HOURS = 12;

exports.finalizeIdleSession = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {
    vehicleId, mode, startTime, endTime, location,
    startImageURL, endImageURL, recognizedPlateText,
  } = request.data;

  if (!vehicleId) throw new HttpsError("invalid-argument", "vehicleId ausente.");
  if (mode !== "aguardando" && mode !== "bombeando") {
    throw new HttpsError("invalid-argument", "mode deve ser 'aguardando' ou 'bombeando'.");
  }
  if (!startTime || !endTime) throw new HttpsError("invalid-argument", "startTime/endTime ausentes.");

  const start = new Date(startTime);
  const end = new Date(endTime);
  const hoursElapsed = (end - start) / 3600000;
  if (!hoursElapsed || hoursElapsed <= 0) {
    throw new HttpsError("invalid-argument", "Duração inválida.");
  }
  if (hoursElapsed > MAX_IDLE_SESSION_HOURS) {
    throw new HttpsError("invalid-argument", `Sessão implausível (mais de ${MAX_IDLE_SESSION_HOURS}h) — verifique os horários.`);
  }

  const vehicleSnap = await db.collection("vehicles").doc(vehicleId).get();
  if (!vehicleSnap.exists) throw new HttpsError("not-found", "Veículo não encontrado.");
  const vehicle = vehicleSnap.data();
  const idleUser = await db.collection("users").doc(userId).get();
  const idleData = idleUser.exists ? idleUser.data() : {};
  if (idleData.driverActive === false) {
    throw new HttpsError("permission-denied", "Seu acesso como motorista foi desativado pela empresa.");
  }
  const idleCompanyId = idleData.accountType === "PJ" ? userId : (idleData.companyId || null);
  if (!fleetCore.canUseVehicle(vehicle, userId, idleCompanyId).allowed) {
    throw new HttpsError("permission-denied", "Esse veículo não pertence a você nem à frota da sua empresa.");
  }

  const registeredPlate = (vehicle.licensePlate || "").replace(/[^A-Z0-9]/gi, "").toUpperCase();
  const ocrPlate = (recognizedPlateText || "").replace(/[^A-Z0-9]/gi, "").toUpperCase();
  if (!registeredPlate || ocrPlate !== registeredPlate) {
    throw new HttpsError("failed-precondition", "A placa fotografada não corresponde à do veículo cadastrado.");
  }

  const litersConsumed = hoursElapsed * IDLE_DIESEL_LITERS_PER_HOUR;
  const co2EmittedKg = litersConsumed * DIESEL_CO2_PER_LITER;

  const companyId = await resolveCompanyId(userId);
  const sessionRef = db.collection("idle_sessions").doc();

  await sessionRef.set({
    userId, vehicleId, mode,
    startTime: start, endTime: end,
    hoursElapsed, litersConsumed, co2EmittedKg,
    location: location || null,
    startImageURL: startImageURL || null,
    endImageURL: endImageURL || null,
    recognizedPlate: recognizedPlateText || null,
    createdAt: FieldValue.serverTimestamp(),
    ...(companyId ? {companyId} : {}),
    isEstimate: true,
  });

  return {sessionId: sessionRef.id, hoursElapsed, co2EmittedKg, mode};
});

// =================================================================
// ÁREA DE MATA
// =================================================================

const EARTH_RADIUS_M = 6371000;

function polygonAreaHectares(points) {
  if (points.length < 3) return 0;
  const lat0 = points.reduce((sum, p) => sum + p.lat, 0) / points.length;
  const lat0Rad = (lat0 * Math.PI) / 180;

  const xy = points.map((p) => {
    const latRad = (p.lat * Math.PI) / 180;
    const lngRad = (p.lng * Math.PI) / 180;
    return {
      x: EARTH_RADIUS_M * lngRad * Math.cos(lat0Rad),
      y: EARTH_RADIUS_M * latRad,
    };
  });

  let area = 0;
  for (let i = 0; i < xy.length; i++) {
    const j = (i + 1) % xy.length;
    area += xy[i].x * xy[j].y - xy[j].x * xy[i].y;
  }
  return Math.abs(area) / 2 / 10000;
}

const BIOME_FACTORS = {
  amazonia: 450.0,
  cerrado: 116.0,
  mataAtlantica: 478.0,
  caatinga: 60.0,
  pantanal: 90.0,
  pampa: 35.0,
};

exports.createForestArea = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
    const {name, biome, points, carNumber} = request.data;

  if (!name || typeof name !== "string" || !name.trim()) {
    throw new HttpsError("invalid-argument", "Nome da área é obrigatório.");
  }
  if (!biome || !BIOME_FACTORS[biome]) {
    throw new HttpsError("invalid-argument", "Bioma inválido.");
  }
  if (!Array.isArray(points) || points.length < 3) {
    throw new HttpsError("invalid-argument", "É preciso pelo menos 3 pontos de GPS pra formar uma área.");
  }
  for (const p of points) {
    if (typeof p.lat !== "number" || typeof p.lng !== "number") {
      throw new HttpsError("invalid-argument", "Ponto de GPS inválido.");
    }
  }

  const areaHectares = polygonAreaHectares(points);
  if (areaHectares <= 0 || areaHectares > 50000) {
    throw new HttpsError("invalid-argument", "Área calculada parece inválida — confira os pontos marcados.");
  }

  const co2EquivalentTons = areaHectares * BIOME_FACTORS[biome];
  const companyId = await resolveCompanyId(userId);

    const areaRef = db.collection("forest_areas").doc();
  await areaRef.set({
    userId,
    carNumber: (carNumber && typeof carNumber === "string") ? carNumber.trim() : null,
    carVerifiedStatus: (carNumber && typeof carNumber === "string" && carNumber.trim()) ? "pending_review" : null,
    ...(companyId ? {companyId} : {}),
    name: name.trim(),
    biome,
    points,
    areaHectares,
    co2EquivalentTons,
    createdAt: FieldValue.serverTimestamp(),
    lastCheckedAt: null,
    lastCheckStatus: "never_checked",
    totalAlertsFound: 0,
  });

  return {areaId: areaRef.id, areaHectares, co2EquivalentTons};
});

async function runSatelliteCheckForArea(areaRef, area) {
  const GFW_API_KEY = process.env.GFW_API_KEY;
  if (!GFW_API_KEY) {
    throw new Error("Checagem por satélite não configurada no servidor (GFW_API_KEY ausente).");
  }

  const ring = area.points.map((p) => [p.lng, p.lat]);
  ring.push(ring[0]);

  const sinceDate = area.lastCheckedAt ?
    area.lastCheckedAt.toDate().toISOString().split("T")[0] :
    new Date(Date.now() - 90 * 24 * 3600 * 1000).toISOString().split("T")[0];

  const gfwResponse = await fetch(
    "https://data-api.globalforestwatch.org/dataset/gfw_integrated_alerts/latest/query/json",
    {
      method: "POST",
      headers: {
        "x-api-key": GFW_API_KEY,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        sql: `SELECT latitude, longitude, gfw_integrated_alerts__date FROM results WHERE gfw_integrated_alerts__date >= '${sinceDate}'`,
        geometry: {type: "Polygon", coordinates: [ring]},
      }),
    }
  );

  if (!gfwResponse.ok) {
    throw new Error(`GFW respondeu ${gfwResponse.status}`);
  }

  const gfwData = await gfwResponse.json();
  const rows = gfwData.data || [];
  const alertsFound = rows.length;
  const alertDates = rows.slice(0, 20).map((r) => r.gfw_integrated_alerts__date);
  const status = alertsFound > 0 ? "alert" : "ok";

  const checkRef = areaRef.collection("satellite_checks").doc();
  await db.runTransaction(async (transaction) => {
    transaction.set(checkRef, {
      checkedAt: FieldValue.serverTimestamp(),
      alertsFound,
      alertDates,
      status,
      sinceDate,
    });
    transaction.update(areaRef, {
      lastCheckedAt: FieldValue.serverTimestamp(),
      lastCheckStatus: status,
      totalAlertsFound: FieldValue.increment(alertsFound),
    });
  });

  return {status, alertsFound, alertDates};
}
/**
 * Histórico retroativo de alerta, sem mexer no contador incremental
 * (totalAlertsFound) nem no lastCheckedAt — é só leitura/relatório,
 * pra não contar o mesmo alerta duas vezes com a checagem semanal normal.
 */
exports.getForestAreaHistoricalAlerts = onCall({
  region: "southamerica-east1",
  secrets: ["GFW_API_KEY"],
}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {areaId, yearsBack} = request.data;
  if (!areaId) throw new HttpsError("invalid-argument", "areaId ausente.");

  const areaRef = db.collection("forest_areas").doc(areaId);
  const areaSnap = await areaRef.get();
  if (!areaSnap.exists) throw new HttpsError("not-found", "Área não encontrada.");
  const area = areaSnap.data();

  const companyId = await resolveCompanyId(userId);
  const isOwner = area.userId === userId;
  const isCompanyMember = area.companyId && companyId && area.companyId === companyId;
  if (!isOwner && !isCompanyMember) {
    throw new HttpsError("permission-denied", "Essa área não pertence a você.");
  }

  const GFW_API_KEY = process.env.GFW_API_KEY;
  if (!GFW_API_KEY) {
    throw new HttpsError("failed-precondition", "Checagem por satélite não configurada no servidor.");
  }

  const years = Number(yearsBack) > 0 ? Number(yearsBack) : 5;
  const sinceDate = new Date(Date.now() - years * 365 * 24 * 3600 * 1000)
      .toISOString().split("T")[0];

  const ring = area.points.map((p) => [p.lng, p.lat]);
  ring.push(ring[0]);

  const gfwResponse = await fetch(
      "https://data-api.globalforestwatch.org/dataset/gfw_integrated_alerts/latest/query/json",
      {
        method: "POST",
        headers: {
          "x-api-key": GFW_API_KEY,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          sql: `SELECT latitude, longitude, gfw_integrated_alerts__date FROM results WHERE gfw_integrated_alerts__date >= '${sinceDate}'`,
          geometry: {type: "Polygon", coordinates: [ring]},
        }),
      }
  );

  if (!gfwResponse.ok) {
    throw new HttpsError("unavailable", `GFW respondeu ${gfwResponse.status}`);
  }

  const gfwData = await gfwResponse.json();
  const rows = gfwData.data || [];

  return {
    sinceDate,
    yearsBack: years,
    totalAlerts: rows.length,
    alertDates: rows.slice(0, 100).map((r) => r.gfw_integrated_alerts__date),
  };
});
exports.checkForestAreaSatellite = onCall({
  region: "southamerica-east1",
  secrets: ["GFW_API_KEY"],
}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {areaId} = request.data;
  if (!areaId) throw new HttpsError("invalid-argument", "areaId ausente.");

  const areaRef = db.collection("forest_areas").doc(areaId);
  const areaSnap = await areaRef.get();
  if (!areaSnap.exists) throw new HttpsError("not-found", "Área não encontrada.");
  const area = areaSnap.data();

  const companyId = await resolveCompanyId(userId);
  const isOwner = area.userId === userId;
  const isCompanyMember = area.companyId && companyId && area.companyId === companyId;
  if (!isOwner && !isCompanyMember) {
    throw new HttpsError("permission-denied", "Essa área não pertence a você.");
  }

  try {
    return await runSatelliteCheckForArea(areaRef, area);
  } catch (error) {
    logger.error(`Erro ao consultar GFW pra área ${areaId}:`, error);
    throw new HttpsError("unavailable", "Não foi possível consultar o satélite agora. Tente de novo em alguns minutos.");
  }
});

exports.scheduledForestAreaCheck = onSchedule({
  schedule: "0 3 * * 1",
  timeZone: "America/Sao_Paulo",
  region: "southamerica-east1",
  secrets: ["GFW_API_KEY"],
}, async (event) => {
  const snapshot = await db.collection("forest_areas").get();
  if (snapshot.empty) {
    logger.info("scheduledForestAreaCheck: nenhuma área cadastrada ainda.");
    return;
  }

  let checked = 0;
  let alertsRaised = 0;
  let failed = 0;

  for (const doc of snapshot.docs) {
    try {
      const result = await runSatelliteCheckForArea(doc.ref, doc.data());
      checked++;
      if (result.status === "alert") alertsRaised++;
    } catch (error) {
      failed++;
      logger.error(`scheduledForestAreaCheck: falha na área ${doc.id}:`, error);
    }
  }

  logger.info(`scheduledForestAreaCheck concluído: ${checked} verificadas, ${alertsRaised} com alerta, ${failed} falharam.`);
});

// =================================================================
// FIPE
// =================================================================

// =================================================================
// CADASTRO DE VEÍCULO — checa placa duplicada e grava numa transação só,
// no servidor. Evita o app precisar ler veículos de outros usuários
// (bloqueado pelas regras de segurança) e fecha a brecha de corrida.
// =================================================================

// =================================================================
// PREÇOS DO TRADE
// =================================================================

const DEFAULT_TRADE_CONFIG = {
  basePricePerCoin: 0.25,
  tiers: [
    {min: 0, max: 999, discount: 0},
    {min: 1000, max: 4999, discount: 0.05},
    {min: 5000, max: 19999, discount: 0.10},
    {min: 20000, max: 999999999, discount: 0.15},
  ],
};

async function getTradeConfig() {
  const doc = await db.collection("admin_config").doc("trade_pricing").get();
  if (!doc.exists) return DEFAULT_TRADE_CONFIG;
  const data = doc.data();
  return {
    basePricePerCoin: Number(data.basePricePerCoin) || DEFAULT_TRADE_CONFIG.basePricePerCoin,
    tiers: Array.isArray(data.tiers) && data.tiers.length > 0 ? data.tiers : DEFAULT_TRADE_CONFIG.tiers,
  };
}

async function calculateBulkPriceDynamic(coins) {
  const config = await getTradeConfig();
  const tier = config.tiers.find((t) => coins >= t.min && coins <= t.max) || config.tiers[config.tiers.length - 1];
  const pricePerCoin = config.basePricePerCoin * (1 - tier.discount);
  const totalPriceBRL = coins * pricePerCoin;
  return {pricePerCoin, discount: tier.discount, totalPriceBRL};
}

exports.getTradePricingConfig = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  return await getTradeConfig();
});

exports.updateTradePricingConfig = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem alterar preços.");
  }
  const {basePricePerCoin, tiers} = request.data;
  const base = Number(basePricePerCoin);
  if (!base || base <= 0) throw new HttpsError("invalid-argument", "Preço base inválido.");
  if (!Array.isArray(tiers) || tiers.length === 0) throw new HttpsError("invalid-argument", "Faixas inválidas.");
  for (const t of tiers) {
    if (typeof t.min !== "number" || typeof t.max !== "number" || typeof t.discount !== "number") {
      throw new HttpsError("invalid-argument", "Cada faixa precisa de min, max e discount numéricos.");
    }
    if (t.discount < 0 || t.discount > 0.9) {
      throw new HttpsError("invalid-argument", "Desconto precisa estar entre 0% e 90%.");
    }
  }

  await db.collection("admin_config").doc("trade_pricing").set({
    basePricePerCoin: base,
    tiers,
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: request.auth.uid,
  });

  return {success: true};
});

exports.requestBulkPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {coinsRequested} = request.data;
  const coins = Number(coinsRequested);
  if (!coins || coins <= 0) throw new HttpsError("invalid-argument", "Quantidade inválida.");

  const userSnap = await db.collection("users").doc(userId).get();
  const userData = userSnap.exists ? userSnap.data() : null;
  if (!userData || userData.accountType !== "PJ") {
    throw new HttpsError("permission-denied", "Compra corporativa em volume é exclusiva para contas empresariais.");
  }

  const {pricePerCoin, discount, totalPriceBRL} = await calculateBulkPriceDynamic(coins);

  const requestRef = db.collection("corporate_bulk_purchases").doc();
  await requestRef.set({
    companyId: userId,
    companyName: userData.fullName || null,
    coinsRequested: coins,
    pricePerCoin,
    discountApplied: discount,
    totalPriceBRL,
    status: "pending_confirmation",
    createdAt: FieldValue.serverTimestamp(),
    confirmedAt: null,
    confirmedBy: null,
  });

  return {requestId: requestRef.id, pricePerCoin, discount, totalPriceBRL};
});

exports.confirmBulkPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem confirmar compras corporativas.");
  }
  const {requestId} = request.data;
  if (!requestId) throw new HttpsError("invalid-argument", "requestId ausente.");

  const requestRef = db.collection("corporate_bulk_purchases").doc(requestId);

  return db.runTransaction(async (transaction) => {
    const requestSnap = await transaction.get(requestRef);
    if (!requestSnap.exists) throw new HttpsError("not-found", "Solicitação não encontrada.");
    const data = requestSnap.data();
    if (data.status !== "pending_confirmation") {
      throw new HttpsError("failed-precondition", "Essa solicitação já foi processada.");
    }

    const walletRef = db.collection("wallets").doc(data.companyId);
    transaction.update(walletRef, {balance: FieldValue.increment(data.coinsRequested)});
    transaction.update(requestRef, {
      status: "confirmed",
      confirmedAt: FieldValue.serverTimestamp(),
      confirmedBy: request.auth.uid,
    });

    const txRef = db.collection("users").doc(data.companyId).collection("transactions").doc();
    transaction.set(txRef, {
      userId: data.companyId, amount: data.coinsRequested, type: "corporate_bulk_purchase",
      description: `Compra corporativa em volume — ${data.coinsRequested} B2Y Coins`,
      createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});

// =================================================================
// PIX — confirmação manual pelo admin.
// =================================================================

exports.confirmPixPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem confirmar pagamentos PIX.");
  }
  const {requestId} = request.data;
  if (!requestId) throw new HttpsError("invalid-argument", "requestId ausente.");

  const requestRef = db.collection("pix_purchase_requests").doc(requestId);

  return db.runTransaction(async (transaction) => {
    const requestSnap = await transaction.get(requestRef);
    if (!requestSnap.exists) throw new HttpsError("not-found", "Solicitação não encontrada.");
    const data = requestSnap.data();
    if (data.status !== "pendente") {
      throw new HttpsError("failed-precondition", "Essa solicitação já foi processada.");
    }

    const walletRef = db.collection("wallets").doc(data.userId);
    transaction.update(walletRef, {balance: FieldValue.increment(data.coinsRequested)});
    transaction.update(requestRef, {
      status: "confirmado",
      confirmedAt: FieldValue.serverTimestamp(),
      confirmedBy: request.auth.uid,
    });

    const txRef = db.collection("users").doc(data.userId).collection("transactions").doc();
    transaction.set(txRef, {
      userId: data.userId, amount: data.coinsRequested, type: "pix_purchase",
      description: `Compra via PIX — ${data.packageName || (data.coinsRequested + " B2Y Coins")}`,
      createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});

// =================================================================
// PAINEL FINANCEIRO
// =================================================================

exports.getFinancialSummary = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem ver o painel financeiro.");
  }

  const [pixConfirmedSnap, pixPendingSnap, bulkConfirmedSnap, bulkPendingSnap, walletsSnap] = await Promise.all([
    db.collection("pix_purchase_requests").where("status", "==", "confirmado").get(),
    db.collection("pix_purchase_requests").where("status", "==", "pendente").get(),
    db.collection("corporate_bulk_purchases").where("status", "==", "confirmed").get(),
    db.collection("corporate_bulk_purchases").where("status", "==", "pending_confirmation").get(),
    db.collection("wallets").get(),
  ]);

  let pixRevenueBRL = 0;
  pixConfirmedSnap.forEach((doc) => {
    pixRevenueBRL += Number(doc.data().amountBRL || 0);
  });

  let bulkRevenueBRL = 0;
  bulkConfirmedSnap.forEach((doc) => {
    bulkRevenueBRL += Number(doc.data().totalPriceBRL || 0);
  });

  let totalCoinsInCirculation = 0;
  walletsSnap.forEach((doc) => {
    totalCoinsInCirculation += Number(doc.data().balance || 0);
  });

  return {
    totalRevenueBRL: pixRevenueBRL + bulkRevenueBRL,
    bySource: {
      pixIndividual: {
        revenueBRL: pixRevenueBRL,
        confirmedCount: pixConfirmedSnap.size,
        pendingCount: pixPendingSnap.size,
      },
      corporateBulk: {
        revenueBRL: bulkRevenueBRL,
        confirmedCount: bulkConfirmedSnap.size,
        pendingCount: bulkPendingSnap.size,
      },
    },
    totalCoinsInCirculation,
    totalWallets: walletsSnap.size,
  };
});

// =================================================================
// CORREÇÃO DE OPERAÇÕES
// =================================================================

exports.adminAdjustWalletBalance = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem ajustar saldo.");
  }
  const {targetUserId, amount, reason} = request.data;
  const adjustAmount = Number(amount);
  if (!targetUserId) throw new HttpsError("invalid-argument", "targetUserId ausente.");
  if (!adjustAmount || adjustAmount === 0) throw new HttpsError("invalid-argument", "Valor de ajuste inválido.");
  if (!reason || typeof reason !== "string" || reason.trim().length < 5) {
    throw new HttpsError("invalid-argument", "Descreva o motivo do ajuste (mínimo 5 caracteres).");
  }

  const walletRef = db.collection("wallets").doc(targetUserId);

  return db.runTransaction(async (transaction) => {
    const walletSnap = await transaction.get(walletRef);
    if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");
    const balanceBefore = Number(walletSnap.data().balance || 0);
    const balanceAfter = balanceBefore + adjustAmount;
    if (balanceAfter < 0) {
      throw new HttpsError("failed-precondition", "Esse ajuste deixaria o saldo negativo.");
    }

    transaction.update(walletRef, {balance: FieldValue.increment(adjustAmount)});

    const adjustmentRef = db.collection("admin_adjustments").doc();
    transaction.set(adjustmentRef, {
      type: "manual_adjustment",
      adminId: request.auth.uid,
      targetUserId,
      amount: adjustAmount,
      reason: reason.trim(),
      balanceBefore,
      balanceAfter,
      createdAt: FieldValue.serverTimestamp(),
    });

    const txRef = db.collection("users").doc(targetUserId).collection("transactions").doc();
    transaction.set(txRef, {
      userId: targetUserId, amount: adjustAmount, type: "admin_adjustment",
      description: `Ajuste administrativo: ${reason.trim()}`,
      createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true, balanceBefore, balanceAfter};
  });
});

exports.adminCancelSellOrder = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem cancelar ordens.");
  }
  const {orderId, reason} = request.data;
  if (!orderId) throw new HttpsError("invalid-argument", "orderId ausente.");
  if (!reason || typeof reason !== "string" || reason.trim().length < 5) {
    throw new HttpsError("invalid-argument", "Descreva o motivo do cancelamento (mínimo 5 caracteres).");
  }

  const orderRef = db.collection("sell_orders").doc(orderId);

  return db.runTransaction(async (transaction) => {
    const orderSnap = await transaction.get(orderRef);
    if (!orderSnap.exists) throw new HttpsError("not-found", "Ordem não encontrada.");
    const order = orderSnap.data();
    if (order.status !== "active") {
      throw new HttpsError("failed-precondition", "Só é possível cancelar ordens ativas.");
    }

    const coinsAmount = Number(order.coinsToSell);
    const sellerWalletRef = db.collection("wallets").doc(order.sellerId);

    transaction.update(sellerWalletRef, {locked_balance: FieldValue.increment(-coinsAmount)});
    transaction.update(orderRef, {status: "cancelled_by_admin"});

    const adjustmentRef = db.collection("admin_adjustments").doc();
    transaction.set(adjustmentRef, {
      type: "cancel_sell_order",
      adminId: request.auth.uid,
      targetUserId: order.sellerId,
      orderId,
      coinsUnlocked: coinsAmount,
      reason: reason.trim(),
      createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});

// =================================================================
// VERIFICAÇÃO DE PLACA POR API EXTERNA (SimplesAPI) — chamada só pelo
// servidor, chave nunca exposta no app. Devolve o JSON bruto por
// enquanto, até confirmarmos o formato real da resposta com um teste.
// =================================================================

exports.verifyPlateExternal = onCall({
  region: "southamerica-east1",
  secrets: ["SIMPLESAPI_KEY"],
}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const {imageBase64} = request.data;
  if (!imageBase64) throw new HttpsError("invalid-argument", "imageBase64 ausente.");

  const apiKey = process.env.SIMPLESAPI_KEY;
  if (!apiKey) {
    throw new HttpsError("failed-precondition", "Chave da simples-api não configurada no servidor.");
  }

  try {
        const response = await fetch("https://api.simplesapi.com.br/v1/ocr/plate", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        image: `data:image/jpeg;base64,${imageBase64}`,
        include_vehicle_info: true,
      }),
    });

    const data = await response.json();

    if (!response.ok) {
      // 422 = OCR não conseguiu ler a placa (imagem ruim, ângulo, etc.)
      // — trata como falha recuperável, não como erro de sistema.
      if (response.status === 422) {
        return {plates: [], detectionMethod: null};
      }
      logger.error(`simples-api respondeu ${response.status}:`, JSON.stringify(data));
      throw new HttpsError("internal", data.message || `Falha na verificação (${response.status}).`);
    }

    const plates = (data.plates || []).map((p) => ({
      plate: p.plate,
      confidence: p.confidence,
      plateType: p.plate_type,
      vehicleInfo: p.vehicle_info ? {
        brand: p.vehicle_info.brand,
        model: p.vehicle_info.model,
        year: p.vehicle_info.year,
        modelYear: p.vehicle_info.model_year,
        color: p.vehicle_info.color,
        fuel: p.vehicle_info.fuel,
        city: p.vehicle_info.city,
        state: p.vehicle_info.state,
      } : null,
    }));

    return {plates, detectionMethod: data.detection_method};
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error("Erro ao chamar simples-api:", error);
    throw new HttpsError("internal", `Falha ao verificar placa: ${error.message}`);
  }
});

exports.recognizeText = onCall({
  region: "southamerica-east1",
  secrets: ["GOOGLE_API_KEY_FROM_ENV"],
}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const {imageBase64} = request.data;
  if (!imageBase64) throw new HttpsError("invalid-argument", "imageBase64 ausente.");

  const GOOGLE_API_KEY = process.env.GOOGLE_API_KEY_FROM_ENV;
  if (!GOOGLE_API_KEY) {
    throw new HttpsError("failed-precondition", "Chave de API do Google não configurada no servidor.");
  }

  const url = `https://vision.googleapis.com/v1/images:annotate?key=${GOOGLE_API_KEY}`;
  const requestBody = {
    requests: [
      {
        image: {content: imageBase64},
        features: [{type: "TEXT_DETECTION"}],
      },
    ],
  };

  try {
    const response = await fetch(url, {
      method: "POST",
      headers: {"Content-Type": "application/json"},
      body: JSON.stringify(requestBody),
    });
    const data = await response.json();
    const responses = data && data.responses;
    const firstResponse = responses && responses[0];
    const fullText = (firstResponse && firstResponse.fullTextAnnotation &&
        firstResponse.fullTextAnnotation.text) || "";
    return {fullText};
  } catch (error) {
    logger.error("Erro ao chamar Cloud Vision:", error);
    throw new HttpsError("internal", "Falha ao processar OCR.");
  }
});

// =================================================================
// RANKING GLOBAL DE EMPRESAS — soma impacto de frota (viagens elétricas)
// + compensação direta (carbon_offsets), cobrindo tanto empresa com
// frota quanto sem (ex: química que só compra e compensa). Calculado no
// servidor de propósito — soma dado de todas as empresas, que as regras
// de segurança do cliente corretamente não deixariam ler direto.
// =================================================================

Object.assign(exports, require("./construction"));

Object.assign(exports, require("./segments"));
Object.assign(exports, require("./inventory_audit").createInventoryFunctions({
  db, FieldValue, Timestamp: admin.firestore.Timestamp, FieldPath: admin.firestore.FieldPath,
}));
Object.assign(exports, require("./company_access").createAccessFunctions({
  db, FieldValue, Timestamp: admin.firestore.Timestamp,
}));
Object.assign(exports, require("./certified_offsets"));
Object.assign(exports, require("./retirement_ledger").createRetirementFunctions({
  db, FieldValue, Timestamp: admin.firestore.Timestamp,
}));
Object.assign(exports, require("./engagement"));
Object.assign(exports, require("./aviation"));
Object.assign(exports, require("./fleet").createFleetFunctions({db, FieldValue, calculateTripEmissions, logger, auth: () => admin.auth()}));
Object.assign(exports, require("./maps_proxy").createMapsFunctions({logger}));
Object.assign(exports, require("./recycling").createRecyclingFunctions({db, FieldValue}));
Object.assign(exports, require("./forest").createForestFunctions({db, FieldValue}));
Object.assign(exports, require("./vehicles").createVehicleFunctions({db, FieldValue}));
Object.assign(exports, require("./company_impact").createImpactFunctions({db, FieldValue}));
Object.assign(exports, require("./plate_lookup").createPlateFunctions({db, FieldValue, logger}));
Object.assign(exports, require("./incentives").createIncentiveFunctions({db, FieldValue}));
Object.assign(exports, require("./carbon_projects").createProjectFunctions({db, FieldValue}));
Object.assign(exports, require("./account_deletion").createAccountDeletionFunctions({db, FieldValue}));
Object.assign(exports, require("./product_footprint").createProductFunctions({db, FieldValue}));
Object.assign(exports, require("./product_assurance").createAssuranceFunctions({db, FieldValue}));
Object.assign(exports, require("./jogo_cidades").createJogoFunctions({db, FieldValue, logger}));
Object.assign(exports, require("./partner_api").createPartnerFunctions({
  db, FieldValue,
  verifyCertificate: (code) => require("./retirement_ledger").createRetirementCore({db, FieldValue, Timestamp: admin.firestore.Timestamp}).verify(code),
}));
