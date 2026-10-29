"use strict";

const {FakeDB} = require("./fake_firestore");
const {createP2PHandlers} = require("../p2p");

function setup() {
  const db = new FakeDB({now: () => Date.UTC(2026, 9, 22, 12, 0, 0)});
  const h = createP2PHandlers({db, FieldValue: db.FieldValue});
  db.seed("users/S1", {fullName: "Vendedor"});
  db.seed("users/B1", {fullName: "Comprador"});
  db.seed("users/B2", {fullName: "Sem carteira"});
  db.seed("users/ADM", {fullName: "Admin", isAdmin: true});
  db.seed("wallets/S1", {balance: 1000, locked_balance: 0, userId: "S1"});
  db.seed("wallets/B1", {balance: 0, locked_balance: 0, userId: "B1"});
  return {db, h};
}

const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const code = async (p) => {
  try {
    await p;
    return null;
  } catch (e) {
    return e.code;
  }
};

async function oferta(h, coins = 400, price = 2.5) {
  const {orderId} = await h.createSellOrder(rq("S1", {coinsToSell: coins, pricePerCoin: price}));
  return orderId;
}

describe("vendedor", () => {
  test("cria oferta e bloqueia as coins", async () => {
    const {db, h} = setup();
    const id = await oferta(h);
    expect(db.read(`sell_orders/${id}`)).toMatchObject({sellerId: "S1", sellerName: "Vendedor", coinsToSell: 400, pricePerCoin: 2.5, status: "active"});
    expect(db.read("wallets/S1")).toMatchObject({balance: 1000, locked_balance: 400});
  });

  test("não vende mais do que tem livre, nem duas vezes as mesmas coins", async () => {
    const {h} = setup();
    await oferta(h, 700);
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 400, pricePerCoin: 1})))).toBe("failed-precondition");
    await expect(h.createSellOrder(rq("S1", {coinsToSell: 300, pricePerCoin: 1}))).resolves.toHaveProperty("orderId");
  });

  test("valida quantidade, preço e login", async () => {
    const {h} = setup();
    expect(await code(h.createSellOrder(rq(null, {coinsToSell: 1, pricePerCoin: 1})))).toBe("unauthenticated");
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 0, pricePerCoin: 1})))).toBe("invalid-argument");
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 1.5, pricePerCoin: 1})))).toBe("invalid-argument");
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 10, pricePerCoin: 0})))).toBe("invalid-argument");
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 10, pricePerCoin: "abc"})))).toBe("invalid-argument");
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 10, pricePerCoin: 999999})))).toBe("invalid-argument");
    expect(await code(h.createSellOrder(rq("B2", {coinsToSell: 10, pricePerCoin: 1})))).toBe("not-found");
  });

  test("limite de ofertas ativas por vendedor", async () => {
    const {db, h} = setup();
    db.seed("wallets/S1", {balance: 100000, locked_balance: 0, userId: "S1"});
    for (let i = 0; i < 20; i++) await oferta(h, 1, 1);
    expect(await code(h.createSellOrder(rq("S1", {coinsToSell: 1, pricePerCoin: 1})))).toBe("failed-precondition");
  });

  test("cancelar a oferta libera as coins; só o dono e só enquanto à venda", async () => {
    const {db, h} = setup();
    const id = await oferta(h);
    expect(await code(h.cancelSellOrder(rq("B1", {orderId: id})))).toBe("permission-denied");
    expect(await code(h.cancelSellOrder(rq("S1", {orderId: "nao"})))).toBe("not-found");
    const r = await h.cancelSellOrder(rq("S1", {orderId: id}));
    expect(r.coinsUnlocked).toBe(400);
    expect(db.read("wallets/S1").locked_balance).toBe(0);
    expect(db.read(`sell_orders/${id}`).status).toBe("cancelled_by_seller");
    expect(await code(h.cancelSellOrder(rq("S1", {orderId: id})))).toBe("failed-precondition");
    expect(db.read("wallets/S1").locked_balance).toBe(0); // não libera duas vezes
  });

  test("não cancela oferta com pagamento em confirmação", async () => {
    const {db, h} = setup();
    const id = await oferta(h);
    await h.requestP2PPurchase(rq("B1", {orderId: id}));
    expect(await code(h.cancelSellOrder(rq("S1", {orderId: id})))).toBe("failed-precondition");
    expect(db.read("wallets/S1").locked_balance).toBe(400);
  });
});

describe("comprador", () => {
  test("pedir a compra tira a oferta do mercado e NÃO move coins", async () => {
    const {db, h} = setup();
    const id = await oferta(h);
    const r = await h.requestP2PPurchase(rq("B1", {orderId: id}));
    expect(db.read(`sell_orders/${id}`)).toMatchObject({status: "pending_purchase", pendingPurchaseId: r.pendingId});
    expect(db.read(`pending_p2p_purchases/${r.pendingId}`)).toMatchObject({
      status: "pending_admin_approval", buyerId: "B1", buyerName: "Comprador", sellerId: "S1", coinsAmount: 400, pricePerCoin: 2.5,
    });
    expect(db.read("wallets/B1").balance).toBe(0);
    expect(db.read("wallets/S1")).toMatchObject({balance: 1000, locked_balance: 400});
  });

  test("dois compradores na mesma oferta: só o primeiro leva", async () => {
    const {h} = setup();
    const id = await oferta(h);
    const [a, b] = await Promise.allSettled([
      h.requestP2PPurchase(rq("B1", {orderId: id})),
      h.requestP2PPurchase(rq("B2", {orderId: id})),
    ]);
    expect([a.status, b.status].sort()).toEqual(["fulfilled", "rejected"]);
  });

  test("não compra a própria oferta, oferta inexistente ou sem login", async () => {
    const {h} = setup();
    const id = await oferta(h);
    expect(await code(h.requestP2PPurchase(rq("S1", {orderId: id})))).toBe("failed-precondition");
    expect(await code(h.requestP2PPurchase(rq("B1", {orderId: "nao"})))).toBe("failed-precondition");
    expect(await code(h.requestP2PPurchase(rq("B1", {})))).toBe("invalid-argument");
    expect(await code(h.requestP2PPurchase(rq(null, {orderId: id})))).toBe("unauthenticated");
  });

  test("comprador desiste: oferta volta ao mercado; só ele cancela", async () => {
    const {db, h} = setup();
    const id = await oferta(h);
    const {pendingId} = await h.requestP2PPurchase(rq("B1", {orderId: id}));
    expect(await code(h.cancelP2PPurchase(rq("B2", {pendingId})))).toBe("permission-denied");
    await h.cancelP2PPurchase(rq("B1", {pendingId}));
    expect(db.read(`sell_orders/${id}`).status).toBe("active");
    expect(db.read(`sell_orders/${id}`).pendingPurchaseId).toBeUndefined();
    expect(db.read(`pending_p2p_purchases/${pendingId}`).status).toBe("cancelled_by_buyer");
    expect(await code(h.cancelP2PPurchase(rq("B1", {pendingId})))).toBe("failed-precondition");
    await expect(h.requestP2PPurchase(rq("B2", {orderId: id}))).resolves.toHaveProperty("pendingId");
  });
});

describe("admin", () => {
  async function pedido(h, buyer = "B1") {
    const id = await oferta(h);
    const {pendingId} = await h.requestP2PPurchase(rq(buyer, {orderId: id}));
    return {id, pendingId};
  }

  test("confirmar transfere as coins uma única vez e registra extrato dos dois lados", async () => {
    const {db, h} = setup();
    const {id, pendingId} = await pedido(h);
    expect(await h.adminConfirmP2PPurchase(rq("ADM", {pendingId}))).toEqual({success: true});
    expect(db.read("wallets/S1")).toMatchObject({balance: 600, locked_balance: 0});
    expect(db.read("wallets/B1").balance).toBe(400);
    expect(db.read(`sell_orders/${id}`)).toMatchObject({status: "completed", buyerId: "B1"});
    expect(db.read(`pending_p2p_purchases/${pendingId}`)).toMatchObject({status: "completed", confirmedBy: "ADM"});
    const tx = [...db.docs.entries()].filter(([p]) => p.includes("/transactions/")).map(([p, v]) => [p.split("/")[1], v]);
    expect(tx.map(([u]) => u).sort()).toEqual(["B1", "S1"]);
    expect(tx.find(([u]) => u === "B1")[1]).toMatchObject({amount: 400, type: "p2p_buy", userId: "B1"});
    expect(tx.find(([u]) => u === "S1")[1]).toMatchObject({amount: -400, type: "p2p_sell", userId: "S1"});
    expect(await code(h.adminConfirmP2PPurchase(rq("ADM", {pendingId})))).toBe("failed-precondition");
    expect(db.read("wallets/B1").balance).toBe(400);
  });

  test("comprador sem carteira ainda recebe: a carteira é criada na confirmação", async () => {
    const {db, h} = setup();
    const {pendingId} = await pedido(h, "B2");
    await h.adminConfirmP2PPurchase(rq("ADM", {pendingId}));
    expect(db.read("wallets/B2")).toMatchObject({balance: 400, userId: "B2"});
  });

  test("não confirma se o vendedor já não tem as coins bloqueadas", async () => {
    const {db, h} = setup();
    const {pendingId} = await pedido(h);
    db.seed("wallets/S1", {balance: 1000, locked_balance: 0, userId: "S1"}); // bloqueio perdido
    expect(await code(h.adminConfirmP2PPurchase(rq("ADM", {pendingId})))).toBe("failed-precondition");
    expect(db.read("wallets/B1").balance).toBe(0);
  });

  test("rejeitar devolve a oferta ao mercado sem mexer em carteira e guarda o motivo", async () => {
    const {db, h} = setup();
    const {id, pendingId} = await pedido(h);
    await h.adminRejectP2PPurchase(rq("ADM", {pendingId, reason: "  Pagamento não identificado  "}));
    expect(db.read(`sell_orders/${id}`).status).toBe("active");
    expect(db.read(`pending_p2p_purchases/${pendingId}`)).toMatchObject({status: "rejected", rejectionReason: "Pagamento não identificado"});
    expect(db.read("wallets/S1")).toMatchObject({balance: 1000, locked_balance: 400});
    expect(db.read("wallets/B1").balance).toBe(0);
    expect(await code(h.adminRejectP2PPurchase(rq("ADM", {pendingId})))).toBe("failed-precondition");
  });

  test("somente administrador confirma ou rejeita", async () => {
    const {h} = setup();
    const {pendingId} = await pedido(h);
    for (const uid of ["S1", "B1", "B2"]) {
      expect(await code(h.adminConfirmP2PPurchase(rq(uid, {pendingId})))).toBe("permission-denied");
      expect(await code(h.adminRejectP2PPurchase(rq(uid, {pendingId})))).toBe("permission-denied");
    }
    expect(await code(h.adminConfirmP2PPurchase(rq(null, {pendingId})))).toBe("unauthenticated");
    expect(await code(h.adminConfirmP2PPurchase(rq("ADM", {})))).toBe("invalid-argument");
  });
});

describe("jornada completa", () => {
  test("vender -> comprar -> aprovar: coins só mudam de dono no fim, e o total de coins se conserva", async () => {
    const {db, h} = setup();
    const total = () => db.read("wallets/S1").balance + db.read("wallets/B1").balance;
    const antes = total();
    const id = await oferta(h, 250, 3);
    const {pendingId} = await h.requestP2PPurchase(rq("B1", {orderId: id}));
    expect(total()).toBe(antes);
    expect(db.read("wallets/B1").balance).toBe(0); // enquanto não aprova, o comprador ainda não tem as coins
    await h.adminConfirmP2PPurchase(rq("ADM", {pendingId}));
    expect(total()).toBe(antes);
    expect(db.read("wallets/B1").balance).toBe(250);
    expect(db.read("wallets/S1")).toMatchObject({balance: 750, locked_balance: 0});
  });
});

describe("pedido de compra parado", () => {
  const H = 3600000;
  const T0 = Date.UTC(2026, 9, 22, 12, 0, 0);

  async function pedido(h) {
    const orderId = await oferta(h);
    const {pendingId} = await h.requestP2PPurchase(rq("B1", {orderId}));
    return {orderId, pendingId};
  }

  test("depois de 72 h sem confirmação o pedido expira e a oferta volta ao mercado", async () => {
    const {db, h} = setup();
    const {orderId, pendingId} = await pedido(h);
    expect(db.read(`sell_orders/${orderId}`).status).toBe("pending_purchase");
    const r = await h.expireStalePurchases({nowMs: T0 + 73 * H});
    expect(r.expired).toEqual([pendingId]);
    expect(db.read(`pending_p2p_purchases/${pendingId}`)).toMatchObject({status: "expired"});
    expect(db.read(`sell_orders/${orderId}`).status).toBe("active");
    expect(db.read(`sell_orders/${orderId}`).pendingPurchaseId).toBeUndefined();
    // coins continuam bloqueadas para a oferta; nenhum saldo se move
    expect(db.read("wallets/S1")).toMatchObject({balance: 1000, locked_balance: 400});
    expect(db.read("wallets/B1").balance).toBe(0);
  });

  test("pedido recente não expira", async () => {
    const {db, h} = setup();
    const {orderId, pendingId} = await pedido(h);
    const r = await h.expireStalePurchases({nowMs: T0 + 10 * H});
    expect(r.expired).toEqual([]);
    expect(db.read(`pending_p2p_purchases/${pendingId}`).status).toBe("pending_admin_approval");
    expect(db.read(`sell_orders/${orderId}`).status).toBe("pending_purchase");
  });

  test("pedido já concluído, rejeitado ou cancelado não é tocado", async () => {
    const {db, h} = setup();
    const a = await pedido(h);
    await h.adminConfirmP2PPurchase(rq("ADM", {pendingId: a.pendingId}));
    const orderB = await oferta(h, 100, 1);
    const {pendingId: pb} = await h.requestP2PPurchase(rq("B1", {orderId: orderB}));
    await h.cancelP2PPurchase(rq("B1", {pendingId: pb}));
    await h.expireStalePurchases({nowMs: T0 + 500 * H});
    expect(db.read(`pending_p2p_purchases/${a.pendingId}`).status).toBe("completed");
    expect(db.read(`sell_orders/${a.orderId}`).status).toBe("completed");
    expect(db.read(`pending_p2p_purchases/${pb}`).status).toBe("cancelled_by_buyer");
  });

  test("vendedor que já cancelou a oferta não tem a oferta reativada", async () => {
    const {db, h} = setup();
    const {orderId, pendingId} = await pedido(h);
    db.seed(`sell_orders/${orderId}`, {...db.read(`sell_orders/${orderId}`), status: "cancelled"});
    await h.expireStalePurchases({nowMs: T0 + 100 * H});
    expect(db.read(`sell_orders/${orderId}`).status).toBe("cancelled");
    expect(db.read(`pending_p2p_purchases/${pendingId}`).status).toBe("expired");
  });

  test("o admin pode encerrar pedidos parados por prazo menor; usuário comum não", async () => {
    const {db, h} = setup();
    const {pendingId} = await pedido(h);
    expect(await code(h.adminExpireStaleP2PPurchases(rq("B1", {olderThanHours: 0})))).toBe("permission-denied");
    const r = await h.adminExpireStaleP2PPurchases(rq("ADM", {olderThanHours: 0}));
    expect(r.expired).toEqual([pendingId]);
    expect(db.read(`pending_p2p_purchases/${pendingId}`).status).toBe("expired");
  });

  test("a oferta liberada pode ser comprada de novo", async () => {
    const {h} = setup();
    const {orderId} = await pedido(h);
    await h.expireStalePurchases({nowMs: T0 + 100 * H});
    await expect(h.requestP2PPurchase(rq("B2", {orderId}))).resolves.toHaveProperty("pendingId");
  });
});
