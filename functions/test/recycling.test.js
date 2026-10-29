"use strict";

const {FakeDB} = require("./fake_firestore");
const {createRecyclingHandlers} = require("../recycling");

function setup() {
  const db = new FakeDB();
  db.seed("recycling_registrations/r1", {userId: "U1", status: "pending_review", materialType: "plastico"});
  db.seed("recycling_registrations/r2", {userId: "U1", status: "approved"});
  const h = createRecyclingHandlers({db, FieldValue: db.FieldValue});
  return {db, h};
}
const admin = (data) => ({auth: {uid: "ADM", token: {admin: true}}, data});

describe("reviewRecyclingRegistration", () => {
  test("exige login", async () => {
    const {h} = setup();
    await expect(h.reviewRecyclingRegistration({auth: null, data: {}})).rejects.toMatchObject({code: "unauthenticated"});
  });

  test("usuário comum não pode analisar", async () => {
    const {h} = setup();
    await expect(h.reviewRecyclingRegistration({auth: {uid: "U1", token: {}}, data: {registrationId: "r1", decision: "approved"}}))
        .rejects.toMatchObject({code: "permission-denied"});
  });

  test("aprova e registra quem analisou, sem criar crédito", async () => {
    const {db, h} = setup();
    const r = await h.reviewRecyclingRegistration(admin({registrationId: "r1", decision: "approved", note: "MTR conferido"}));
    expect(r).toEqual({ok: true, status: "approved"});
    const doc = db.read("recycling_registrations/r1");
    expect(doc.status).toBe("approved");
    expect(doc.reviewedBy).toBe("ADM");
    expect(doc.reviewNote).toBe("MTR conferido");
    expect(db.read("wallets/U1")).toBeUndefined();
  });

  test("recusa exige motivo", async () => {
    const {h} = setup();
    await expect(h.reviewRecyclingRegistration(admin({registrationId: "r1", decision: "rejected"})))
        .rejects.toMatchObject({code: "invalid-argument"});
    const r = await h.reviewRecyclingRegistration(admin({registrationId: "r1", decision: "rejected", note: "Documento ilegível"}));
    expect(r.status).toBe("rejected");
  });

  test("não analisa duas vezes", async () => {
    const {h} = setup();
    await expect(h.reviewRecyclingRegistration(admin({registrationId: "r2", decision: "rejected", note: "x y z"})))
        .rejects.toMatchObject({code: "failed-precondition"});
  });

  test("registro inexistente e decisão inválida", async () => {
    const {h} = setup();
    await expect(h.reviewRecyclingRegistration(admin({registrationId: "nope", decision: "approved"})))
        .rejects.toMatchObject({code: "not-found"});
    await expect(h.reviewRecyclingRegistration(admin({registrationId: "r1", decision: "pagar"})))
        .rejects.toMatchObject({code: "invalid-argument"});
  });
});
