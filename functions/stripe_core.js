// functions/stripe_core.js
//
// Pagamentos por cartão (Stripe): criação da sessão de compra de um produto do
// marketplace e a baixa do pagamento confirmado.
//
// Regras:
//  - O cliente só pode comprar um price que pertence a um produto ATIVO do
//    marketplace (o servidor confere; o app não define preço).
//  - Cada pagamento é baixado UMA vez, mesmo que o Stripe reenvie o evento
//    (marcador em stripe_sessions/{sessionId} gravado na mesma transação).
//  - Pagamento que ainda não foi pago (ex.: boleto) não libera nada; o
//    crédito acontece em checkout.session.async_payment_succeeded.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");

const APP_BASE_URL = "https://b2y-carbon-app.web.app";
const CARBON_OFFSET_PRICE_ID = "price_1RnIIc4Ie0XV5ATGhfVx9F8R";
// price_id -> quantidade de B2Y Coins. Preencher quando os pacotes existirem no Stripe.
const COIN_PACKAGES = {};

function createStripeCore(deps) {
  const {db, FieldValue} = deps;
  const log = deps.logger || {warn() {}, error() {}, info() {}};
  const stripeClient = deps.stripe;

  async function createStripeProductCheckout(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const uid = request.auth.uid;
    const priceId = String((request.data || {}).priceId || "").trim();
    if (!/^price_[A-Za-z0-9]+$/.test(priceId)) {
      throw new HttpsError("invalid-argument", "Produto sem preço de cartão configurado.");
    }
    const found = await db.collection("products").where("stripePriceId", "==", priceId).limit(1).get();
    if (found.empty) throw new HttpsError("not-found", "Produto não encontrado.");
    const productDoc = found.docs[0];
    const product = productDoc.data();
    if (product.isActive === false) throw new HttpsError("failed-precondition", "Produto indisponível.");

    try {
      const session = await stripeClient().checkout.sessions.create({
        payment_method_types: ["card"],
        mode: "payment",
        success_url: `${APP_BASE_URL}/payment-success`,
        cancel_url: `${APP_BASE_URL}/payment-cancel`,
        line_items: [{price: priceId, quantity: 1}],
        client_reference_id: uid,
        metadata: {firebaseUID: uid, priceId, kind: "product", productId: productDoc.id},
        expires_at: Math.floor(Date.now() / 1000) + 3600 * 24,
      });
      return {url: session.url};
    } catch (error) {
      log.error(`Stripe: falha ao criar checkout do produto para ${uid}`, error);
      throw new HttpsError("internal", "Não foi possível criar a sessão de pagamento.");
    }
  }

  // Retorna {status}: applied | duplicate | unpaid | bad-metadata | unknown-price
  async function handleCheckoutPaid(session, options = {}) {
    const meta = session.metadata || {};
    const userId = meta.firebaseUID;
    const priceId = meta.priceId;
    if (!userId || !priceId) {
      log.error("Stripe: metadata sem firebaseUID/priceId", session.id);
      return {status: "bad-metadata"};
    }
    // Boleto: o "completed" chega antes do pagamento. Só libera quando estiver pago.
    if (session.payment_status !== "paid" && !options.asyncSucceeded) {
      return {status: "unpaid"};
    }

    const markerRef = db.collection("stripe_sessions").doc(session.id);
    return db.runTransaction(async (tx) => {
      const marker = await tx.get(markerRef);
      if (marker.exists) return {status: "duplicate"};

      let kind = "";
      if (meta.kind === "product") {
        const productRef = db.collection("products").doc(String(meta.productId || "_"));
        const productSnap = await tx.get(productRef);
        const productName = productSnap.exists ? productSnap.data().name || "" : "";
        tx.set(db.collection("purchases").doc(`stripe_${session.id}`), {
          userId, productId: meta.productId || "", productName, coinsSpent: 0,
          paidBRL: Math.round(Number(session.amount_total || 0)) / 100,
          paymentMethod: "stripe", stripeSessionId: session.id, createdAt: FieldValue.serverTimestamp(),
        });
        kind = "product";
      } else if (priceId === CARBON_OFFSET_PRICE_ID) {
        tx.set(db.collection("carbon_offsets").doc(`stripe_${session.id}`), {
          userId, offsetAmountKg: parseFloat(meta.co2ToOffset), costBRL: parseFloat(meta.costBRL),
          createdAt: FieldValue.serverTimestamp(), stripeSessionId: session.id,
        });
        kind = "carbon_offset";
      } else if (COIN_PACKAGES[priceId]) {
        tx.set(db.collection("wallets").doc(userId), {balance: FieldValue.increment(COIN_PACKAGES[priceId])}, {merge: true});
        kind = "coin_package";
      } else {
        log.warn(`Stripe: price ${priceId} não reconhecido (sessão ${session.id}).`);
        return {status: "unknown-price"};
      }
      tx.set(markerRef, {userId, priceId, kind, at: FieldValue.serverTimestamp()});
      return {status: "applied", kind};
    });
  }

  return {createStripeProductCheckout, handleCheckoutPaid};
}

function createStripeFunctions(deps) {
  const core = createStripeCore(deps);
  return {
    createStripeProductCheckout: onCall(
        {region: "southamerica-east1", secrets: ["STRIPE_SECRET_KEY"]}, (req) => core.createStripeProductCheckout(req)),
  };
}

module.exports = {createStripeCore, createStripeFunctions, CARBON_OFFSET_PRICE_ID};
