"use strict";

const {FakeDB} = require("./fake_firestore");
const {createForestHandlers, storageUrlBelongsTo} = require("../forest");

const url = (folder, uid) =>
  `https://firebasestorage.googleapis.com/v0/b/app.appspot.com/o/${folder}%2F${uid}%2F1_x.jpg?alt=media&token=abc`;

function setup() {
  const db = new FakeDB();
  db.seed("users/U1", {accountType: "PF"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1"});
  db.seed("users/U2", {accountType: "PF"});
  db.seed("forest_areas/A1", {userId: "U1", name: "Sítio"});
  db.seed("forest_areas/A2", {userId: "C1", companyId: "C1", name: "Reserva da empresa"});
  return {db, h: createForestHandlers({db, FieldValue: db.FieldValue})};
}
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});

describe("storageUrlBelongsTo", () => {
  test("aceita só URL do Storage na pasta do próprio uid", () => {
    expect(storageUrlBelongsTo(url("forest_area_documents", "U1"), "forest_area_documents", "U1")).toBe(true);
    expect(storageUrlBelongsTo(url("forest_area_documents", "U2"), "forest_area_documents", "U1")).toBe(false);
    expect(storageUrlBelongsTo(url("outra_pasta", "U1"), "forest_area_documents", "U1")).toBe(false);
    expect(storageUrlBelongsTo("https://evil.com/o/forest_area_documents%2FU1%2Fx", "forest_area_documents", "U1")).toBe(false);
    expect(storageUrlBelongsTo(null, "forest_area_documents", "U1")).toBe(false);
  });
});

describe("attachForestAreaDocument", () => {
  test("dono anexa a escritura e ela fica em revisão", async () => {
    const {db, h} = setup();
    await h.attachForestAreaDocument(rq("U1", {areaId: "A1", documentUrl: url("forest_area_documents", "U1")}));
    const a = db.read("forest_areas/A1");
    expect(a.documentStatus).toBe("pending_review");
    expect(a.documentUrl).toContain("forest_area_documents");
  });

  test("motorista da empresa anexa em área da empresa", async () => {
    const {h} = setup();
    await expect(h.attachForestAreaDocument(rq("D1", {areaId: "A2", documentUrl: url("forest_area_documents", "D1")})))
        .resolves.toEqual({ok: true});
  });

  test("outro usuário não anexa em área alheia", async () => {
    const {h} = setup();
    await expect(h.attachForestAreaDocument(rq("U2", {areaId: "A1", documentUrl: url("forest_area_documents", "U2")})))
        .rejects.toMatchObject({code: "permission-denied"});
  });

  test("sem login, área inexistente e URL de outro usuário", async () => {
    const {h} = setup();
    await expect(h.attachForestAreaDocument(rq(null, {areaId: "A1"}))).rejects.toMatchObject({code: "unauthenticated"});
    await expect(h.attachForestAreaDocument(rq("U1", {areaId: "ZZ", documentUrl: "x"}))).rejects.toMatchObject({code: "not-found"});
    await expect(h.attachForestAreaDocument(rq("U1", {areaId: "A1", documentUrl: url("forest_area_documents", "U2")})))
        .rejects.toMatchObject({code: "invalid-argument"});
  });
});

describe("addForestAreaUpdatePhoto", () => {
  test("grava a foto na área e no histórico", async () => {
    const {db, h} = setup();
    await h.addForestAreaUpdatePhoto(rq("U1", {areaId: "A1", photoUrl: url("forest_area_update_photos", "U1")}));
    expect(db.read("forest_areas/A1").lastUpdatePhotoUrl).toContain("forest_area_update_photos");
    const hist = await db.collection("forest_areas").doc("A1").collection("update_photos").get();
    expect(hist.size).toBe(1);
  });

  test("rejeita foto fora da pasta de atualização", async () => {
    const {h} = setup();
    await expect(h.addForestAreaUpdatePhoto(rq("U1", {areaId: "A1", photoUrl: url("forest_area_documents", "U1")})))
        .rejects.toMatchObject({code: "invalid-argument"});
  });
});
