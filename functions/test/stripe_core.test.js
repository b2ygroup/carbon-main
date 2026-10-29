"use strict";

const {FakeDB} = require("./fake_firestore");
const {createStripeCore, CARBON_OFFSET_PRICE_ID} = require("../stripe_core");

const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const code = async (p) => {
  try {
    await p;
    return null;
  } catch (e) {
    return e.code;
  }
};

function setup() {
  const db = new FakeDB({now: () => Date.UTC(2026, 9, 29, 12, 0, 0)});
  const created = [];
  const stripe = () => ({
    checkout: {
      sessions: {
        create: async (args) => {
          created.push(args);
          return {url: "https://checkout.stripe.test/s1"};
        },
      },
    },
  });
  const core = createStripeCore({db, FieldValue: db.FieldValue, stripe});
  db.seed("products/P1", {name: "Camiseta", isActive: true, stripePriceId: "price_ABC123", priceCoins: 500});
  db.seed("products/P2", {name: "Inativo", isActive: false, stripePriceId: "price_OFF999"});
  return {db, core, created};
}

describe("checkout de produto por cartão", () => {
  test("cria a sessão só com o price do produto e grava quem comprou", async () => {
    const {core, created} = setup();
    const r = await core.createStripeProductCheckout(rq("U1", {priceId: "price_ABC123", costBRL: 1}));
    expect(r.url).toMatch(/^https:\/\//);
    expect(created[0]).toMatchObject({
      mode: "payment", payment_method_types: ["card"], client_reference_id: "U1",
      line_items: [{price: "price_ABC123", quantity: 1}],
      metadata: {firebaseUID: "U1", priceId: "price_ABC123", kind: "product", productId: "P1"},
    });
  });

  test("recusa price desconhecido, produto inativo, formato inválido e usuário sem login", async () => {
    const {core} = setup();
    expect(await code(core.createStripeProductCheckout(rq("U1", {priceId: "price_NAOEXISTE"})))).toBe("not-found");
    expect(await code(core.createStripeProductCheckout(rq("U1", {priceId: "price_OFF999"})))).toBe("failed-precondition");
    expect(await code(core.createStripeProductCheckout(rq("U1", {priceId: "'; drop"})))).toBe("invalid-argument");
    expect(await code(core.createStripeProductCheckout(rq(null, {priceId: "price_ABC123"})))).toBe("unauthenticated");
  });
});

describe("baixa do pagamento", () => {
  const session = (over = {}) => ({
    id: "cs_1", payment_status: "paid", amount_total: 4990,
    metadata: {firebaseUID: "U1", priceId: "price_ABC123", kind: "product", productId: "P1"}, ...over,
  });

  test("compra de produto registra a compra uma vez, mesmo com o Stripe reenviando", async () => {
    const {db, core} = setup();
    expect((await core.handleCheckoutPaid(session())).status).toBe("applied");
    expect((await core.handleCheckoutPaid(session())).status).toBe("duplicate");
    expect(db.read("purchases/stripe_cs_1")).toMatchObject({userId: "U1", productId: "P1", productName: "Camiseta", paidBRL: 49.9, paymentMethod: "stripe"});
    expect([...db.docs.keys()].filter((k) => k.startsWith("purchases/")).length).toBe(1);
  });

  test("boleto não pago não libera nada; libera quando o pagamento assíncrono confirma", async () => {
    const {db, core} = setup();
    const s = session({payment_status: "unpaid"});
    expect((await core.handleCheckoutPaid(s)).status).toBe("unpaid");
    expect(db.read("purchases/stripe_cs_1")).toBeUndefined();
    expect((await core.handleCheckoutPaid({...s, payment_status: "paid"}, {asyncSucceeded: true})).status).toBe("applied");
    expect(db.read("purchases/stripe_cs_1")).toBeDefined();
  });

  test("compensação de carbono grava uma vez", async () => {
    const {db, core} = setup();
    const s = {
      id: "cs_off", payment_status: "paid",
      metadata: {firebaseUID: "U1", priceId: CARBON_OFFSET_PRICE_ID, co2ToOffset: "120.5", costBRL: "30"},
    };
    await core.handleCheckoutPaid(s);
    await core.handleCheckoutPaid(s);
    expect(db.read("carbon_offsets/stripe_cs_off")).toMatchObject({userId: "U1", offsetAmountKg: 120.5, costBRL: 30});
    expect([...db.docs.keys()].filter((k) => k.startsWith("carbon_offsets/")).length).toBe(1);
  });

  test("metadata ausente e price desconhecido não gravam nada", async () => {
    const {db, core} = setup();
    expect((await core.handleCheckoutPaid({id: "x", payment_status: "paid", metadata: {}})).status).toBe("bad-metadata");
    expect((await core.handleCheckoutPaid(session({id: "cs_2", metadata: {firebaseUID: "U1", priceId: "price_zzz"}}))).status).toBe("unknown-price");
    expect(db.read("stripe_sessions/cs_2")).toBeUndefined();
  });
});
