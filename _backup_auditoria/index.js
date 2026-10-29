// functions/index.js

const {onRequest, onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {setGlobalOptions} = require("firebase-functions/v2");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const corsLib = require("cors");
const admin = require("firebase-admin");
const Stripe = require("stripe");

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

  if (event.type === "checkout.session.completed") {
    const session = event.data.object;
    logger.info("✅ Sessão de checkout concluída:", session.id);
    const userId = session.metadata.firebaseUID;
    const priceId = session.metadata.priceId;

    if (!userId || !priceId) {
      logger.error("ERRO CRÍTICO: userId ou priceId não encontrados na metadata!", session.id);
      response.status(400).send("Dados da metadata ausentes.");
      return;
    }

    try {
      const COIN_PACKAGE_BRONZE_ID = "price_...";
      const COIN_PACKAGE_SILVER_ID = "price_...";
      const COIN_PACKAGE_GOLD_ID = "price_...";
      const CARBON_OFFSET_PRICE_ID = "price_1RnIIc4Ie0XV5ATGhfVx9F8R";

      const userWalletRef = db.collection("wallets").doc(userId);

      switch (priceId) {
        case COIN_PACKAGE_BRONZE_ID:
          await userWalletRef.set({balance: FieldValue.increment(100)}, {merge: true});
          break;
        case COIN_PACKAGE_SILVER_ID:
          await userWalletRef.set({balance: FieldValue.increment(200)}, {merge: true});
          break;
        case COIN_PACKAGE_GOLD_ID:
          await userWalletRef.set({balance: FieldValue.increment(300)}, {merge: true});
          break;
        case CARBON_OFFSET_PRICE_ID: {
          const {co2ToOffset, costBRL} = session.metadata;
          await db.collection("carbon_offsets").add({
            userId: userId,
            offsetAmountKg: parseFloat(co2ToOffset),
            costBRL: parseFloat(costBRL),
            createdAt: FieldValue.serverTimestamp(),
            stripeSessionId: session.id,
          });
          break;
        }
        default:
          logger.warn(`Price ID não reconhecido: ${priceId} para a sessão ${session.id}.`);
      }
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

exports.compensateCo2WithCoins = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {co2ToOffset, tripId} = request.data;
  const coinsNeeded = Number(co2ToOffset);
  if (!coinsNeeded || coinsNeeded <= 0) throw new HttpsError("invalid-argument", "co2ToOffset inválido.");

  const walletRef = db.collection("wallets").doc(userId);

  return db.runTransaction(async (transaction) => {
    const walletSnap = await transaction.get(walletRef);
    if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");
    const balance = Number(walletSnap.data().balance || 0);
    if (balance < coinsNeeded) throw new HttpsError("failed-precondition", "Saldo de B2Y Coins insuficiente.");

    transaction.update(walletRef, {balance: FieldValue.increment(-coinsNeeded)});

    const offsetRef = db.collection("carbon_offsets").doc();
    transaction.set(offsetRef, {
      userId, offsetAmountKg: coinsNeeded, coinsUsed: coinsNeeded,
      method: "b2y_coins", tripId: tripId || null, createdAt: FieldValue.serverTimestamp(),
    });

    const txRef = db.collection("users").doc(userId).collection("transactions").doc();
    transaction.set(txRef, {
      userId, amount: -coinsNeeded, type: "carbon_offset",
      description: `Compensação de ${coinsNeeded.toFixed(2)} kg de CO₂`, createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});

exports.createSellOrder = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {coinsToSell, pricePerCoin} = request.data;
  const coins = Number(coinsToSell);
  const price = Number(pricePerCoin);
  if (!coins || coins <= 0) throw new HttpsError("invalid-argument", "coinsToSell inválido.");
  if (!price || price <= 0) throw new HttpsError("invalid-argument", "pricePerCoin inválido.");

  const walletRef = db.collection("wallets").doc(userId);
  const userSnap = await db.collection("users").doc(userId).get();
  const sellerName = userSnap.exists ? (userSnap.data().fullName || null) : null;

  return db.runTransaction(async (transaction) => {
    const walletSnap = await transaction.get(walletRef);
    if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");
    const data = walletSnap.data();
    const totalBalance = Number(data.balance || 0);
    const lockedBalance = Number(data.locked_balance || 0);
    const available = totalBalance - lockedBalance;
    if (available < coins) throw new HttpsError("failed-precondition", "Saldo disponível insuficiente.");

    transaction.update(walletRef, {locked_balance: FieldValue.increment(coins)});

    const orderRef = db.collection("sell_orders").doc();
    transaction.set(orderRef, {
      sellerId: userId, sellerName, coinsToSell: coins, pricePerCoin: price,
      status: "active", createdAt: FieldValue.serverTimestamp(),
    });

    return {orderId: orderRef.id};
  });
});

// Comprador clica em "Confirmar Recebimento das Coins" — isso NÃO
// transfere nada ainda. Só trava a ordem (pra ninguém mais tentar
// comprar a mesma) e cria um pedido pendente de aprovação manual, no
// mesmo padrão já usado pelo PIX (pix_purchase_requests).
exports.requestP2PPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const buyerId = request.auth.uid;
  const {orderId} = request.data;
  if (!orderId) throw new HttpsError("invalid-argument", "orderId ausente.");

  const orderRef = db.collection("sell_orders").doc(orderId);

  return db.runTransaction(async (transaction) => {
    const orderSnap = await transaction.get(orderRef);
    if (!orderSnap.exists || orderSnap.data().status !== "active") {
      throw new HttpsError("failed-precondition", "Esta ordem não está mais disponível para compra.");
    }
    const order = orderSnap.data();
    if (order.sellerId === buyerId) {
      throw new HttpsError("failed-precondition", "Você não pode comprar sua própria ordem.");
    }

    const pendingRef = db.collection("pending_p2p_purchases").doc();
    transaction.set(pendingRef, {
      orderId,
      sellerId: order.sellerId,
      sellerName: order.sellerName || null,
      buyerId,
      coinsAmount: Number(order.coinsToSell),
      pricePerCoin: Number(order.pricePerCoin),
      status: "pending_admin_approval",
      createdAt: FieldValue.serverTimestamp(),
    });

    // Trava a ordem pra ninguém mais tentar comprar enquanto está
    // pendente de aprovação — se o admin rejeitar, isso volta pra "active".
    transaction.update(orderRef, {status: "pending_purchase", pendingPurchaseId: pendingRef.id});

    return {success: true, pendingId: pendingRef.id};
  });
});

// Só admin chama isso — depois de confirmar, por fora do app, que o
// pagamento combinado entre comprador e vendedor realmente aconteceu.
// É só aqui que a transferência de coin de verdade acontece.
exports.adminConfirmP2PPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");
  const adminDoc = await db.collection("users").doc(request.auth.uid).get();
  if (!adminDoc.exists || adminDoc.data().isAdmin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem confirmar compras P2P.");
  }

  const {pendingId} = request.data;
  if (!pendingId) throw new HttpsError("invalid-argument", "pendingId ausente.");

  const pendingRef = db.collection("pending_p2p_purchases").doc(pendingId);

  return db.runTransaction(async (transaction) => {
    const pendingSnap = await transaction.get(pendingRef);
    if (!pendingSnap.exists || pendingSnap.data().status !== "pending_admin_approval") {
      throw new HttpsError("failed-precondition", "Este pedido não está mais pendente.");
    }
    const pending = pendingSnap.data();
    const {orderId, sellerId, buyerId, coinsAmount} = pending;

    const orderRef = db.collection("sell_orders").doc(orderId);
    const buyerWalletRef = db.collection("wallets").doc(buyerId);
    const sellerWalletRef = db.collection("wallets").doc(sellerId);
    const buyerWalletSnap = await transaction.get(buyerWalletRef);
    const sellerWalletSnap = await transaction.get(sellerWalletRef);
    if (!buyerWalletSnap.exists || !sellerWalletSnap.exists) {
      throw new HttpsError("not-found", "Carteira do comprador ou vendedor não encontrada.");
    }

    transaction.update(orderRef, {status: "completed", buyerId});
    transaction.update(sellerWalletRef, {
      balance: FieldValue.increment(-coinsAmount),
      locked_balance: FieldValue.increment(-coinsAmount),
    });
    transaction.update(buyerWalletRef, {balance: FieldValue.increment(coinsAmount)});
    transaction.update(pendingRef, {
      status: "completed",
      confirmedAt: FieldValue.serverTimestamp(),
      confirmedBy: request.auth.uid,
    });

    const buyerTxRef = db.collection("users").doc(buyerId).collection("transactions").doc();
    const sellerTxRef = db.collection("users").doc(sellerId).collection("transactions").doc();
    transaction.set(buyerTxRef, {
      amount: coinsAmount, type: "p2p_buy",
      description: `Compra de ${coinsAmount} B2Y de ${pending.sellerName || "vendedor"}`,
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(sellerTxRef, {
      amount: -coinsAmount, type: "p2p_sell",
      description: `Venda de ${coinsAmount} B2Y para um usuário`,
      createdAt: FieldValue.serverTimestamp(),
    });

    return {success: true};
  });
});
// Admin rejeita — devolve a ordem pro mercado (status "active" de novo),
// sem mexer em carteira nenhuma, já que a transferência nunca chegou a
// acontecer nessa nova versão do fluxo.
exports.adminRejectP2PPurchase = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");
  const adminDoc = await db.collection("users").doc(request.auth.uid).get();
  if (!adminDoc.exists || adminDoc.data().isAdmin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores podem rejeitar compras P2P.");
  }

  const {pendingId, reason} = request.data;
  if (!pendingId) throw new HttpsError("invalid-argument", "pendingId ausente.");

  const pendingRef = db.collection("pending_p2p_purchases").doc(pendingId);

  return db.runTransaction(async (transaction) => {
    const pendingSnap = await transaction.get(pendingRef);
    if (!pendingSnap.exists || pendingSnap.data().status !== "pending_admin_approval") {
      throw new HttpsError("failed-precondition", "Este pedido não está mais pendente.");
    }
    const {orderId} = pendingSnap.data();
    const orderRef = db.collection("sell_orders").doc(orderId);

    transaction.update(orderRef, {status: "active", pendingPurchaseId: FieldValue.delete()});
    transaction.update(pendingRef, {
      status: "rejected",
      rejectedAt: FieldValue.serverTimestamp(),
      rejectedBy: request.auth.uid,
      rejectionReason: reason || null,
    });

    return {success: true};
  });
});

// =================================================================
// VIAGEM
// =================================================================

const FUEL_FACTORS = {
  gasoline: 2.3, ethanol: 1.5, diesel: 2.7, gnv: 1.9,
};

const COMBUSTION_TABLE = {
  carGasolineSmall: {kmpl: 14.0, fuel: "gasoline"},
  carGasolineMedium: {kmpl: 11.5, fuel: "gasoline"},
  carGasolineLarge: {kmpl: 8.5, fuel: "gasoline"},
  carFlexSmall: {kmpl: 9.8, fuel: "ethanol"},
  carFlexMedium: {kmpl: 8.0, fuel: "ethanol"},
  carFlexLarge: {kmpl: 6.0, fuel: "ethanol"},
  suvGasoline: {kmpl: 9.5, fuel: "gasoline"},
  suvDiesel: {kmpl: 11.0, fuel: "diesel"},
  suvFlex: {kmpl: 8.5, fuel: "ethanol"},
  pickupDiesel: {kmpl: 9.0, fuel: "diesel"},
  motoGasolineLowCc: {kmpl: 40.0, fuel: "gasoline"},
  motoGasolineHighCc: {kmpl: 22.0, fuel: "gasoline"},
  busDieselUrban: {kmpl: 2.8, fuel: "diesel"},
  busDieselRoad: {kmpl: 3.5, fuel: "diesel"},
  lightTruckDiesel: {kmpl: 6.0, fuel: "diesel"},
  heavyTruckDiesel: {kmpl: 2.5, fuel: "diesel"},
  gnv: {kmpl: 13.0, fuel: "gnv"},
  gasoline: {kmpl: 11.5, fuel: "gasoline"},
  alcohol: {kmpl: 8.0, fuel: "ethanol"},
  diesel: {kmpl: 10.0, fuel: "diesel"},
  flex: {kmpl: 10.0, fuel: "ethanol"},
};

const DISTANCE_FACTOR_TABLE = {
  airplaneSingleProp: 0.39,
  airplaneRegionalJet: 1.80,
  airplaneJumboJet: 11.0,
  boatRecreational: 1.7,
  boatYachtDiesel: 20.0,
};

const GRID_EMISSION_FACTOR_BR = 0.075;
const ELECTRIC_TABLE = {
  carElectricCompact: {kwhpkm: 0.13, baseline: "carFlexMedium"},
  electric: {kwhpkm: 0.13, baseline: "carFlexMedium"},
  carElectricSedanSuv: {kwhpkm: 0.18, baseline: "carFlexMedium"},
  suvElectric: {kwhpkm: 0.18, baseline: "carFlexMedium"},
  motoElectric: {kwhpkm: 0.04, baseline: "motoGasolineLowCc"},
  busElectric: {kwhpkm: 1.2, baseline: "busDieselUrban"},
};
const HYBRID_TYPES = ["carHybrid", "suvHybrid"];
const CREDITS_PER_KG_CO2_SAVED = 0.1;

function calculateCombustionEmissionKg(distanceKm, vehicleType) {
  const distEntry = DISTANCE_FACTOR_TABLE[vehicleType];
  if (distEntry) return distanceKm * distEntry;
  const entry = COMBUSTION_TABLE[vehicleType];
  if (!entry) return 0.0;
  return (distanceKm / entry.kmpl) * FUEL_FACTORS[entry.fuel];
}

function calculateTripEmissions(vehicleType, distanceKm) {
  if (HYBRID_TYPES.includes(vehicleType)) {
    const emitted = calculateCombustionEmissionKg(distanceKm, "carGasolineSmall") * 0.5;
    return {co2EmittedKg: emitted, co2SavedKg: 0, creditsEarned: 0, isEmission: true};
  }

  const electricEntry = ELECTRIC_TABLE[vehicleType];
  if (electricEntry) {
    const baselineEmissionKg = calculateCombustionEmissionKg(distanceKm, electricEntry.baseline);
    const actualEmissionKg = distanceKm * electricEntry.kwhpkm * GRID_EMISSION_FACTOR_BR;
    const saved = Math.max(0, baselineEmissionKg - actualEmissionKg);
    const credits = saved * CREDITS_PER_KG_CO2_SAVED;
    return {co2EmittedKg: 0, co2SavedKg: saved, creditsEarned: credits, isEmission: false};
  }

  const emission = calculateCombustionEmissionKg(distanceKm, vehicleType);
  return {co2EmittedKg: emission, co2SavedKg: 0, creditsEarned: 0, isEmission: true};
}

async function resolveCompanyId(userId) {
  const ownDoc = await db.collection("users").doc(userId).get();
  const ownData = ownDoc.exists ? ownDoc.data() : {};
  if (ownData.accountType === "PJ") return userId;
  if (ownData.companyId) return ownData.companyId;
  return null;
}

exports.finalizeTrip = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {
    vehicleId, distanceKm, startTime, endTime, origin, destination,
    plateImageURL, odometerStartImageURL, odometerEndImageURL,
    recognizedPlateText, recognizedOdometerStartText, recognizedOdometerEndText,
  } = request.data;

  if (!vehicleId) throw new HttpsError("invalid-argument", "vehicleId ausente.");
  const distance = Number(distanceKm);
  if (!distance || distance <= 0.01) throw new HttpsError("invalid-argument", "Distância inválida.");
  if (distance > 3000) throw new HttpsError("invalid-argument", "Distância implausível para uma única viagem — verifique o GPS.");

  const vehicleSnap = await db.collection("vehicles").doc(vehicleId).get();
  if (!vehicleSnap.exists) throw new HttpsError("not-found", "Veículo não encontrado.");
  const vehicle = vehicleSnap.data();
  if (vehicle.userId !== userId) {
    throw new HttpsError("permission-denied", "Esse veículo não pertence a você.");
  }

  const registeredPlate = (vehicle.licensePlate || "").replace(/[^A-Z0-9]/gi, "").toUpperCase();
  const ocrPlate = (recognizedPlateText || "").replace(/[^A-Z0-9]/gi, "").toUpperCase();
  if (!registeredPlate || ocrPlate !== registeredPlate) {
    throw new HttpsError("failed-precondition", "A placa fotografada não corresponde à do veículo cadastrado.");
  }

  let vehicleType = vehicle.type || null;
  if (!vehicleType && vehicle.modelId) {
    const modelSnap = await db.collection("vehicle_models").doc(vehicle.modelId).get();
    if (modelSnap.exists) vehicleType = modelSnap.data().type || null;
  }
  if (!vehicleType) {
    throw new HttpsError("failed-precondition", "Não foi possível determinar o tipo do veículo para calcular a emissão.");
  }

  // =================================================================
  // Continuidade de hodômetro — sinaliza (nunca bloqueia) se o hodômetro
  // inicial dessa viagem vier menor que o final da última viagem
  // registrada desse veículo. Tolerância de 50km pra não confundir
  // fraude com erro comum de leitura do OCR. Aparece marcada no
  // histórico da viagem pra revisão do admin, não trava o motorista.
  // =================================================================
  const ODOMETER_REGRESSION_TOLERANCE_KM = 50;
  let flaggedForReview = false;
  let flagReason = null;

  if (recognizedOdometerStartText) {
    const newStartOdometer = parseInt(recognizedOdometerStartText, 10);
    if (!isNaN(newStartOdometer)) {
      try {
        const priorTripsSnap = await db.collection("trips")
            .where("vehicleId", "==", vehicleId)
            .orderBy("endTime", "desc")
            .limit(1)
            .get();
        if (!priorTripsSnap.empty) {
          const priorTrip = priorTripsSnap.docs[0].data();
          const priorEndOdometerText = priorTrip.recognizedOdometerEnd;
          if (priorEndOdometerText) {
            const priorEndOdometer = parseInt(priorEndOdometerText, 10);
            if (!isNaN(priorEndOdometer) &&
                newStartOdometer < priorEndOdometer - ODOMETER_REGRESSION_TOLERANCE_KM) {
              flaggedForReview = true;
              flagReason = `Hodômetro inicial (${newStartOdometer}) menor que o final da viagem anterior (${priorEndOdometer}).`;
              logger.warn(`finalizeTrip: viagem sinalizada pra revisão — ${flagReason} (veículo ${vehicleId})`);
            }
          }
        }
      } catch (e) {
        // Falha na checagem de continuidade nunca deve travar a viagem —
        // só loga pra investigação (ex: índice do Firestore ainda não criado).
        logger.error(`finalizeTrip: falha ao checar continuidade de hodômetro: ${e}`);
      }
    }
  }

  const results = calculateTripEmissions(vehicleType, distance);

  const tripRef = db.collection("trips").doc();
  const tripStart = startTime ? new Date(startTime) : new Date();
  const tripEnd = endTime ? new Date(endTime) : new Date();
  const companyId = await resolveCompanyId(userId);

  await db.runTransaction(async (transaction) => {
    transaction.set(tripRef, {
      userId, vehicleId, vehicleType, distanceKm: distance,
      startTime: tripStart, endTime: tripEnd,
      durationMinutes: Math.round((tripEnd - tripStart) / 60000),
      origin: origin || "Origem desconhecida",
      destination: destination || "Destino desconhecido",
      co2EmittedKg: results.co2EmittedKg,
      co2SavedKg: results.co2SavedKg,
      creditsEarned: results.creditsEarned,
      createdAt: FieldValue.serverTimestamp(),
      ...(companyId ? {companyId} : {}),
      calculationMethod: "gps_server_verified",
      plateImageURL: plateImageURL || null,
      odometerStartImageURL: odometerStartImageURL || null,
      odometerEndImageURL: odometerEndImageURL || null,
      recognizedPlate: recognizedPlateText || null,
      recognizedOdometerStart: recognizedOdometerStartText || null,
      recognizedOdometerEnd: recognizedOdometerEndText || null,
      flaggedForReview,
      flagReason,
    });

    if (results.creditsEarned > 0) {
      const walletRef = db.collection("wallets").doc(userId);
      transaction.update(walletRef, {balance: FieldValue.increment(results.creditsEarned)});
      const txRef = db.collection("users").doc(userId).collection("transactions").doc();
      transaction.set(txRef, {
        userId, amount: results.creditsEarned, type: "credit_earned",
        description: "Créditos por viagem sustentável",
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });

  return {tripId: tripRef.id, ...results, flaggedForReview};
});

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
  if (vehicle.userId !== userId) {
    throw new HttpsError("permission-denied", "Esse veículo não pertence a você.");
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

const GENERIC_TYPE_BY_FUEL = {
  gasoline: "gasoline",
  alcohol: "alcohol",
  diesel: "diesel",
  flex: "flex",
  electric: "electric",
  gnv: "gnv",
  hybrid: "carHybrid",
};

exports.ensureFipeVehicleModel = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const {make, model, year, category, fuelKey} = request.data;

  if (!make || !model || !year || !category || !fuelKey) {
    throw new HttpsError("invalid-argument", "Dados do veículo incompletos.");
  }
  const type = GENERIC_TYPE_BY_FUEL[fuelKey];
  if (!type) {
    throw new HttpsError("invalid-argument", "Combustível não reconhecido.");
  }

  const makeNorm = String(make).trim();
  const modelNorm = String(model).trim();
  const yearNum = Number(year);
  if (!Number.isFinite(yearNum)) {
    throw new HttpsError("invalid-argument", "Ano inválido.");
  }

  const existingSnap = await db.collection("vehicle_models")
      .where("make", "==", makeNorm)
      .where("model", "==", modelNorm)
      .where("year", "==", yearNum)
      .where("category", "==", category)
      .limit(1)
      .get();

  if (!existingSnap.empty) {
    return {modelId: existingSnap.docs[0].id, wasCreated: false};
  }

  const newModelRef = db.collection("vehicle_models").doc();
  await newModelRef.set({
    make: makeNorm,
    model: modelNorm,
    year: yearNum,
    category,
    fuel: fuelKey,
    type,
    source: "fipe_auto",
    createdAt: FieldValue.serverTimestamp(),
  });

  return {modelId: newModelRef.id, wasCreated: true};
});

// =================================================================
// CADASTRO DE VEÍCULO — checa placa duplicada e grava numa transação só,
// no servidor. Evita o app precisar ler veículos de outros usuários
// (bloqueado pelas regras de segurança) e fecha a brecha de corrida.
// =================================================================

exports.registerVehicle = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const userId = request.auth.uid;
  const {modelId, licensePlate, year, category, nickname} = request.data;

  if (!modelId) throw new HttpsError("invalid-argument", "modelId ausente.");
  if (!licensePlate || typeof licensePlate !== "string") {
    throw new HttpsError("invalid-argument", "Placa ausente.");
  }
  const normalizedPlate = licensePlate.trim().toUpperCase();
  if (normalizedPlate.length < 7) {
    throw new HttpsError("invalid-argument", "Placa inválida.");
  }
  const yearNum = Number(year);
  if (!Number.isFinite(yearNum) || yearNum <= 0) {
    throw new HttpsError("invalid-argument", "Ano inválido.");
  }

  const vehiclesRef = db.collection("vehicles");

  return db.runTransaction(async (transaction) => {
    const duplicateSnap = await transaction.get(
        vehiclesRef.where("licensePlate", "==", normalizedPlate).limit(1));
    if (!duplicateSnap.empty) {
      throw new HttpsError("already-exists", "Essa placa já está cadastrada no sistema.");
    }

    const ownDocRef = db.collection("users").doc(userId);
    const ownDoc = await transaction.get(ownDocRef);
    const ownData = ownDoc.exists ? ownDoc.data() : {};
    let companyId = null;
    if (ownData.accountType === "PJ") {
      companyId = userId;
    } else if (ownData.companyId) {
      companyId = ownData.companyId;
    }

    const newVehicleRef = vehiclesRef.doc();
    transaction.set(newVehicleRef, {
      userId,
      modelId,
      licensePlate: normalizedPlate,
      year: yearNum,
      nickname: nickname || null,
      category: category || null,
      createdAt: FieldValue.serverTimestamp(),
      ...(companyId ? {companyId} : {}),
    });

    return {vehicleId: newVehicleRef.id};
  });
});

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
// SELO VERDE
// =================================================================

const GREEN_SEAL_MIN_CO2_KG = 10000;
const GREEN_SEAL_MIN_MONITORED_DAYS = 90;

exports.checkGreenSealEligibility = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
  const {companyId} = request.data;
  const targetCompanyId = companyId || request.auth.uid;

  if (targetCompanyId !== request.auth.uid && request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Sem permissão pra consultar essa empresa.");
  }

  const offsetsSnap = await db.collection("carbon_offsets").where("userId", "==", targetCompanyId).get();
  let totalCo2Kg = 0;
  offsetsSnap.forEach((doc) => {
    totalCo2Kg += Number(doc.data().offsetAmountKg || 0);
  });
  const meetsCo2Criteria = totalCo2Kg >= GREEN_SEAL_MIN_CO2_KG;

  const areasSnap = await db.collection("forest_areas").where("companyId", "==", targetCompanyId).get();
  let hasQualifyingArea = false;
  let qualifyingAreaName = null;
  const now = Date.now();
  areasSnap.forEach((doc) => {
    const area = doc.data();
    if (area.totalAlertsFound === 0 && area.lastCheckedAt && area.createdAt) {
      const ageDays = (now - area.createdAt.toMillis()) / (24 * 3600 * 1000);
      if (ageDays >= GREEN_SEAL_MIN_MONITORED_DAYS) {
        hasQualifyingArea = true;
        qualifyingAreaName = area.name;
      }
    }
  });

  return {
    isEligible: meetsCo2Criteria && hasQualifyingArea,
    totalCo2Kg,
    meetsCo2Criteria,
    co2ThresholdKg: GREEN_SEAL_MIN_CO2_KG,
    hasQualifyingArea,
    qualifyingAreaName,
    monitoredDaysThreshold: GREEN_SEAL_MIN_MONITORED_DAYS,
  };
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

const COMPANY_TREE_KG_PER_TREE = 22.0;

exports.getCompanyImpactRanking = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");

  const companiesSnap = await db.collection("users").where("accountType", "==", "PJ").get();
  if (companiesSnap.empty) return {ranking: []};

  const companyIds = companiesSnap.docs.map((d) => d.id);
  const companyNames = {};
  companiesSnap.forEach((doc) => {
    companyNames[doc.id] = doc.data().fullName || "Empresa";
  });

  const impactByCompany = {};
  companyIds.forEach((id) => {
    impactByCompany[id] = {co2SavedKg: 0, offsetKg: 0};
  });

  // Impacto de frota — soma co2SavedKg de todas as viagens de cada empresa.
  // Firestore não permite "where in" com mais de 30 valores; processa em
  // lotes se a base de empresas crescer além disso.
  for (let i = 0; i < companyIds.length; i += 30) {
    const batch = companyIds.slice(i, i + 30);
    const tripsSnap = await db.collection("trips")
        .where("companyId", "in", batch)
        .get();
    tripsSnap.forEach((doc) => {
      const data = doc.data();
      const cid = data.companyId;
      if (impactByCompany[cid]) {
        impactByCompany[cid].co2SavedKg += Number(data.co2SavedKg || 0);
      }
    });
  }

  // Impacto de compensação direta — empresa sem frota (ou além da frota)
  // que compra coin e compensa CO2 diretamente pela plataforma.
  for (let i = 0; i < companyIds.length; i += 30) {
    const batch = companyIds.slice(i, i + 30);
    const offsetsSnap = await db.collection("carbon_offsets")
        .where("userId", "in", batch)
        .get();
    offsetsSnap.forEach((doc) => {
      const data = doc.data();
      const uid = data.userId;
      if (impactByCompany[uid]) {
        impactByCompany[uid].offsetKg += Number(data.offsetAmountKg || 0);
      }
    });
  }

  // Elegibilidade ao Selo Verde, reaproveitando o mesmo critério de
  // checkGreenSealEligibility — inline aqui pra não precisar de N
  // chamadas separadas de função pra montar o ranking inteiro.
  const areasSnap = await db.collection("forest_areas").get();
  const hasQualifyingAreaByCompany = {};
  const now = Date.now();
  areasSnap.forEach((doc) => {
    const area = doc.data();
    const cid = area.companyId;
    if (!cid || !impactByCompany[cid]) return;
    if (area.totalAlertsFound === 0 && area.lastCheckedAt && area.createdAt) {
      const ageDays = (now - area.createdAt.toMillis()) / (24 * 3600 * 1000);
      if (ageDays >= GREEN_SEAL_MIN_MONITORED_DAYS) {
        hasQualifyingAreaByCompany[cid] = true;
      }
    }
  });

  const ranking = companyIds.map((id) => {
    const impact = impactByCompany[id];
    const totalCo2Kg = impact.co2SavedKg + impact.offsetKg;
    const hasGreenSeal = totalCo2Kg >= GREEN_SEAL_MIN_CO2_KG &&
        !!hasQualifyingAreaByCompany[id];
    return {
      companyId: id,
      companyName: companyNames[id],
      totalCo2Kg,
      treesEquivalent: Math.floor(totalCo2Kg / COMPANY_TREE_KG_PER_TREE),
      hasGreenSeal,
    };
  }).filter((c) => c.totalCo2Kg > 0)
      .sort((a, b) => b.totalCo2Kg - a.totalCo2Kg)
      .slice(0, 20);

  return {ranking};
});

Object.assign(exports, require("./construction"));

Object.assign(exports, require("./segments"));
Object.assign(exports, require("./aviation"));
