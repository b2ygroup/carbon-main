// functions/p2p.js
//
// Mercado P2P de B2Y Coins (Trade). Fluxo:
//   1. Vendedor cria a oferta -> as coins ficam BLOQUEADAS na carteira dele.
//   2. Comprador pede a compra -> a oferta sai do mercado ("pending_purchase")
//      e entra na fila do admin. Nada é transferido ainda.
//   3. O acerto em reais acontece por fora. O admin confirma o pagamento ->
//      só aí as coins mudam de dono.
//   4. Admin rejeita, ou o comprador desiste -> a oferta volta ao mercado.
//   5. Vendedor pode cancelar a própria oferta enquanto ela está à venda.
// Toda escrita de saldo acontece aqui, em transação.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");

const MAX_ACTIVE_ORDERS_PER_SELLER = 20;
const MAX_COINS_PER_ORDER = 10000000;
const MAX_PRICE_PER_COIN = 100000;
// Pedido de compra que ninguém confirmou: volta ao mercado depois disso.
const PENDING_MAX_AGE_MS = 72 * 3600 * 1000;

function createP2PHandlers(deps) {
  const {db, FieldValue} = deps;
  const log = deps.logger || {warn() {}, error() {}, info() {}};

  function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    return request.auth.uid;
  }

  async function requireAdmin(request, action) {
    const uid = requireAuth(request);
    // Vale o claim "admin" do login ou o campo isAdmin do perfil (os dois são usados no projeto).
    if (request.auth.token && request.auth.token.admin === true) return uid;
    const snap = await db.collection("users").doc(uid).get();
    if (!snap.exists || snap.data().isAdmin !== true) {
      throw new HttpsError("permission-denied", `Apenas administradores podem ${action}.`);
    }
    return uid;
  }

  const round2 = (n) => Math.round(n * 100) / 100;

  // ------------------------------------------------------------- vendedor

  async function createSellOrder(request) {
    const userId = requireAuth(request);
    const d = request.data || {};
    const coins = Number(d.coinsToSell);
    const price = round2(Number(d.pricePerCoin));
    if (!Number.isInteger(coins) || coins <= 0) {
      throw new HttpsError("invalid-argument", "Informe uma quantidade inteira de coins maior que zero.");
    }
    if (coins > MAX_COINS_PER_ORDER) throw new HttpsError("invalid-argument", "Quantidade acima do limite por oferta.");
    if (!(price > 0)) throw new HttpsError("invalid-argument", "Informe um preço por coin maior que zero.");
    if (price > MAX_PRICE_PER_COIN) throw new HttpsError("invalid-argument", "Preço por coin acima do limite.");

    const userSnap = await db.collection("users").doc(userId).get();
    const sellerName = userSnap.exists ? (userSnap.data().fullName || userSnap.data().tradeName || null) : null;

    const open = await db.collection("sell_orders").where("sellerId", "==", userId).where("status", "==", "active").get();
    if (open.size >= MAX_ACTIVE_ORDERS_PER_SELLER) {
      throw new HttpsError("failed-precondition",
          `Você já tem ${MAX_ACTIVE_ORDERS_PER_SELLER} ofertas ativas. Cancele alguma para criar outra.`);
    }

    const walletRef = db.collection("wallets").doc(userId);
    return db.runTransaction(async (tx) => {
      const walletSnap = await tx.get(walletRef);
      if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");
      const w = walletSnap.data();
      const available = Number(w.balance || 0) - Number(w.locked_balance || 0);
      if (available < coins) {
        throw new HttpsError("failed-precondition",
            `Saldo disponível insuficiente: você tem ${Math.floor(Math.max(available, 0))} B2Y Coins livres.`);
      }
      tx.update(walletRef, {locked_balance: FieldValue.increment(coins)});
      const orderRef = db.collection("sell_orders").doc();
      tx.set(orderRef, {
        sellerId: userId, sellerName, coinsToSell: coins, pricePerCoin: price,
        status: "active", createdAt: FieldValue.serverTimestamp(),
      });
      return {orderId: orderRef.id};
    });
  }

  // O vendedor desiste da oferta enquanto ela ainda está à venda: libera as coins.
  async function cancelSellOrder(request) {
    const userId = requireAuth(request);
    const orderId = (request.data || {}).orderId;
    if (!orderId) throw new HttpsError("invalid-argument", "orderId ausente.");
    const orderRef = db.collection("sell_orders").doc(String(orderId));
    return db.runTransaction(async (tx) => {
      const snap = await tx.get(orderRef);
      if (!snap.exists) throw new HttpsError("not-found", "Oferta não encontrada.");
      const o = snap.data();
      if (o.sellerId !== userId) throw new HttpsError("permission-denied", "Essa oferta não é sua.");
      if (o.status === "pending_purchase") {
        throw new HttpsError("failed-precondition",
            "Há um comprador com pagamento em confirmação nessa oferta. Aguarde a equipe B2Y concluir.");
      }
      if (o.status !== "active") throw new HttpsError("failed-precondition", "Essa oferta não está mais à venda.");
      tx.update(db.collection("wallets").doc(userId), {locked_balance: FieldValue.increment(-Number(o.coinsToSell))});
      tx.update(orderRef, {status: "cancelled_by_seller", cancelledAt: FieldValue.serverTimestamp()});
      return {success: true, coinsUnlocked: Number(o.coinsToSell)};
    });
  }

  // ------------------------------------------------------------- comprador

  async function requestP2PPurchase(request) {
    const buyerId = requireAuth(request);
    const orderId = (request.data || {}).orderId;
    if (!orderId) throw new HttpsError("invalid-argument", "orderId ausente.");

    const buyerSnap = await db.collection("users").doc(buyerId).get();
    const buyerName = buyerSnap.exists ? (buyerSnap.data().fullName || buyerSnap.data().tradeName || null) : null;
    const orderRef = db.collection("sell_orders").doc(String(orderId));

    return db.runTransaction(async (tx) => {
      const orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists || orderSnap.data().status !== "active") {
        throw new HttpsError("failed-precondition", "Essa oferta não está mais disponível. Atualize o mercado e escolha outra.");
      }
      const order = orderSnap.data();
      if (order.sellerId === buyerId) {
        throw new HttpsError("failed-precondition", "Essa oferta é sua. Para desfazer, cancele em Meus pedidos.");
      }
      const pendingRef = db.collection("pending_p2p_purchases").doc();
      tx.set(pendingRef, {
        orderId: orderRef.id,
        sellerId: order.sellerId,
        sellerName: order.sellerName || null,
        buyerId,
        buyerName,
        coinsAmount: Number(order.coinsToSell),
        pricePerCoin: Number(order.pricePerCoin),
        status: "pending_admin_approval",
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.update(orderRef, {status: "pending_purchase", pendingPurchaseId: pendingRef.id});
      return {success: true, pendingId: pendingRef.id};
    });
  }

  // O comprador desiste antes da confirmação: a oferta volta ao mercado.
  async function cancelP2PPurchase(request) {
    const userId = requireAuth(request);
    const pendingId = (request.data || {}).pendingId;
    if (!pendingId) throw new HttpsError("invalid-argument", "pendingId ausente.");
    const pendingRef = db.collection("pending_p2p_purchases").doc(String(pendingId));
    return db.runTransaction(async (tx) => {
      const snap = await tx.get(pendingRef);
      if (!snap.exists) throw new HttpsError("not-found", "Pedido não encontrado.");
      const p = snap.data();
      if (p.buyerId !== userId) throw new HttpsError("permission-denied", "Esse pedido não é seu.");
      if (p.status !== "pending_admin_approval") {
        throw new HttpsError("failed-precondition", "Esse pedido já foi concluído ou cancelado.");
      }
      tx.update(db.collection("sell_orders").doc(p.orderId), {status: "active", pendingPurchaseId: FieldValue.delete()});
      tx.update(pendingRef, {status: "cancelled_by_buyer", cancelledAt: FieldValue.serverTimestamp()});
      return {success: true};
    });
  }

  // ----------------------------------------------------------------- admin

  async function adminConfirmP2PPurchase(request) {
    const adminId = await requireAdmin(request, "confirmar compras P2P");
    const pendingId = (request.data || {}).pendingId;
    if (!pendingId) throw new HttpsError("invalid-argument", "pendingId ausente.");
    const pendingRef = db.collection("pending_p2p_purchases").doc(String(pendingId));

    return db.runTransaction(async (tx) => {
      const pendingSnap = await tx.get(pendingRef);
      if (!pendingSnap.exists || pendingSnap.data().status !== "pending_admin_approval") {
        throw new HttpsError("failed-precondition", "Este pedido não está mais pendente.");
      }
      const p = pendingSnap.data();
      const coins = Number(p.coinsAmount);
      const orderRef = db.collection("sell_orders").doc(p.orderId);
      const buyerRef = db.collection("wallets").doc(p.buyerId);
      const sellerRef = db.collection("wallets").doc(p.sellerId);
      const [orderSnap, sellerSnap] = await Promise.all([tx.get(orderRef), tx.get(sellerRef)]);
      if (!sellerSnap.exists) throw new HttpsError("not-found", "Carteira do vendedor não encontrada.");
      if (!orderSnap.exists || orderSnap.data().status !== "pending_purchase") {
        throw new HttpsError("failed-precondition", "A oferta desse pedido mudou de situação. Rejeite o pedido.");
      }
      const s = sellerSnap.data();
      if (Number(s.balance || 0) < coins || Number(s.locked_balance || 0) < coins) {
        throw new HttpsError("failed-precondition", "O vendedor não tem mais as coins bloqueadas. Rejeite o pedido e investigue.");
      }

      tx.update(orderRef, {status: "completed", buyerId: p.buyerId, completedAt: FieldValue.serverTimestamp()});
      tx.update(sellerRef, {
        balance: FieldValue.increment(-coins),
        locked_balance: FieldValue.increment(-coins),
      });
      // Comprador sem carteira ainda (nunca abriu o app): cria na hora.
      tx.set(buyerRef, {balance: FieldValue.increment(coins), userId: p.buyerId}, {merge: true});
      tx.update(pendingRef, {status: "completed", confirmedAt: FieldValue.serverTimestamp(), confirmedBy: adminId});

      tx.set(db.collection("users").doc(p.buyerId).collection("transactions").doc(), {
        userId: p.buyerId, amount: coins, type: "p2p_buy",
        description: `Compra de ${coins} B2Y de ${p.sellerName || "vendedor"}`,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.set(db.collection("users").doc(p.sellerId).collection("transactions").doc(), {
        userId: p.sellerId, amount: -coins, type: "p2p_sell",
        description: `Venda de ${coins} B2Y para ${p.buyerName || "um usuário"}`,
        createdAt: FieldValue.serverTimestamp(),
      });
      return {success: true};
    });
  }

  async function adminRejectP2PPurchase(request) {
    const adminId = await requireAdmin(request, "rejeitar compras P2P");
    const d = request.data || {};
    if (!d.pendingId) throw new HttpsError("invalid-argument", "pendingId ausente.");
    const pendingRef = db.collection("pending_p2p_purchases").doc(String(d.pendingId));
    return db.runTransaction(async (tx) => {
      const snap = await tx.get(pendingRef);
      if (!snap.exists || snap.data().status !== "pending_admin_approval") {
        throw new HttpsError("failed-precondition", "Este pedido não está mais pendente.");
      }
      const {orderId} = snap.data();
      tx.update(db.collection("sell_orders").doc(orderId), {status: "active", pendingPurchaseId: FieldValue.delete()});
      tx.update(pendingRef, {
        status: "rejected", rejectedAt: FieldValue.serverTimestamp(), rejectedBy: adminId,
        rejectionReason: String(d.reason || "").trim().slice(0, 300) || null,
      });
      return {success: true};
    });
  }

  // Pedidos de compra parados há mais de maxAgeMs (padrão 72 h) são encerrados como
  // "expired" e a oferta volta ao mercado. Cada pedido é tratado na sua própria
  // transação: se o admin confirmar no meio do caminho, o pedido é ignorado.
  async function expireStalePurchases(opts = {}) {
    const nowMs = opts.nowMs === undefined ? Date.now() : opts.nowMs;
    const maxAgeMs = opts.maxAgeMs === undefined ? PENDING_MAX_AGE_MS : opts.maxAgeMs;
    const snap = await db.collection("pending_p2p_purchases").where("status", "==", "pending_admin_approval").get();
    const cutoff = nowMs - maxAgeMs;
    const stale = snap.docs.filter((d) => {
      const c = d.data().createdAt;
      const ms = c && typeof c.toMillis === "function" ? c.toMillis() : (c instanceof Date ? c.getTime() : null);
      return ms !== null && ms <= cutoff;
    });
    const expired = [];
    for (const d of stale) {
      const pendingRef = db.collection("pending_p2p_purchases").doc(d.id);
      const done = await db.runTransaction(async (tx) => {
        const cur = await tx.get(pendingRef);
        if (!cur.exists || cur.data().status !== "pending_admin_approval") return false;
        const orderRef = db.collection("sell_orders").doc(cur.data().orderId);
        const orderSnap = await tx.get(orderRef);
        if (orderSnap.exists && orderSnap.data().status === "pending_purchase") {
          tx.update(orderRef, {status: "active", pendingPurchaseId: FieldValue.delete()});
        }
        tx.update(pendingRef, {status: "expired", expiredAt: FieldValue.serverTimestamp()});
        return true;
      });
      if (done) expired.push(d.id);
    }
    if (expired.length) log.info(`P2P: ${expired.length} pedido(s) expirado(s)`, expired);
    return {expired, checked: snap.docs.length};
  }

  async function adminExpireStaleP2PPurchases(request) {
    await requireAdmin(request, "encerrar pedidos P2P parados");
    const hours = Number((request.data || {}).olderThanHours);
    const maxAgeMs = Number.isFinite(hours) && hours >= 0 ? hours * 3600 * 1000 : PENDING_MAX_AGE_MS;
    return expireStalePurchases({maxAgeMs});
  }

  return {
    createSellOrder, cancelSellOrder, requestP2PPurchase, cancelP2PPurchase,
    adminConfirmP2PPurchase, adminRejectP2PPurchase, expireStalePurchases, adminExpireStaleP2PPurchases, _log: log,
  };
}

function createP2PFunctions(deps) {
  const h = createP2PHandlers(deps);
  const opts = {region: "southamerica-east1"};
  const wrap = (fn) => onCall(opts, (req) => fn(req));
  return {
    createSellOrder: wrap(h.createSellOrder),
    cancelSellOrder: wrap(h.cancelSellOrder),
    requestP2PPurchase: wrap(h.requestP2PPurchase),
    cancelP2PPurchase: wrap(h.cancelP2PPurchase),
    adminConfirmP2PPurchase: wrap(h.adminConfirmP2PPurchase),
    adminRejectP2PPurchase: wrap(h.adminRejectP2PPurchase),
    adminExpireStaleP2PPurchases: wrap(h.adminExpireStaleP2PPurchases),
    expireStaleP2PPurchases: onSchedule(
        {region: "southamerica-east1", schedule: "every 6 hours", timeZone: "America/Sao_Paulo"},
        async () => {
          await h.expireStalePurchases();
        }),
  };
}

module.exports = {createP2PHandlers, createP2PFunctions, PENDING_MAX_AGE_MS};
