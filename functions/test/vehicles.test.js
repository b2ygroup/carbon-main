"use strict";

const {FakeDB} = require("./fake_firestore");
const {createVehicleHandlers} = require("../vehicles");

function setup() {
  const db = new FakeDB();
  db.seed("users/C1", {accountType: "PJ"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1"});
  db.seed("users/P1", {accountType: "PF"});
  db.seed("vehicle_models/mFlex", {make: "Fiat", model: "Argo", year: 2022, category: "Carro", fuel: "flex", fuels: ["flex", "gasoline", "alcohol"], type: "carFlexSmall", segment: "S"});
  db.seed("vehicle_models/mDiesel", {make: "Volvo", model: "FH 540", year: 2022, category: "Caminhao", fuel: "diesel", fuels: ["diesel"], type: "heavyTruckDiesel", segment: "H"});
  const h = createVehicleHandlers({db, FieldValue: db.FieldValue});
  return {db, h};
}
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});

describe("ensureFipeVehicleModel", () => {
  test("caminhão pela FIPE recebe fator de caminhão, não de carro", async () => {
    const {db, h} = setup();
    const r = await h.ensureFipeVehicleModel(rq("P1", {make: "VOLVO", model: "FH 540 6x4", year: 2020, category: "Caminhao", fuelKey: "diesel"}));
    expect(r.wasCreated).toBe(true);
    const m = db.read(`vehicle_models/${r.modelId}`);
    expect(m.type).toBe("heavyTruckDiesel");
    expect(m.fuels).toEqual(["diesel"]);
  });
  test("etanol e gasolina criam modelo digitado", async () => {
    const {db, h} = setup();
    const r = await h.ensureFipeVehicleModel(rq("P1", {make: "Fiat", model: "147", year: 1985, category: "Carro", fuelKey: "alcohol"}));
    expect(db.read(`vehicle_models/${r.modelId}`).type).toBe("alcohol");
    const r2 = await h.ensureFipeVehicleModel(rq("P1", {make: "Fiat", model: "147", year: 1985, category: "Carro", fuelKey: "alcohol"}));
    expect(r2).toEqual({modelId: r.modelId, wasCreated: false});
  });
  test("validações", async () => {
    const {h} = setup();
    await expect(h.ensureFipeVehicleModel(rq(null, {}))).rejects.toMatchObject({code: "unauthenticated"});
    await expect(h.ensureFipeVehicleModel(rq("P1", {make: "A", model: "B", year: 2020, category: "Carro", fuelKey: "alcohol"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.ensureFipeVehicleModel(rq("P1", {make: "Fiat", model: "Uno", year: 2020, category: "Carro", fuelKey: "agua"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.ensureFipeVehicleModel(rq("P1", {make: "Honda", model: "CG", year: 2020, category: "Moto", fuelKey: "diesel"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.ensureFipeVehicleModel(rq("P1", {make: "Fiat", model: "Uno", year: 1200, category: "Carro", fuelKey: "flex"}))).rejects.toMatchObject({code: "invalid-argument"});
  });
});

describe("registerVehicle", () => {
  test("copia marca, modelo, tipo e combustível do catálogo; empresa recebe companyId", async () => {
    const {db, h} = setup();
    const r = await h.registerVehicle(rq("C1", {modelId: "mDiesel", licensePlate: "abc1d23", year: 2022, category: "Caminhao"}));
    const v = db.read(`vehicles/${r.vehicleId}`);
    expect(v).toMatchObject({make: "Volvo", model: "FH 540", type: "heavyTruckDiesel", fuel: "diesel", licensePlate: "ABC1D23", companyId: "C1", userId: "C1"});
  });
  test("motorista da empresa cadastra com companyId da empresa", async () => {
    const {db, h} = setup();
    const r = await h.registerVehicle(rq("D1", {modelId: "mFlex", licensePlate: "DDD1D11", year: 2022}));
    expect(db.read(`vehicles/${r.vehicleId}`).companyId).toBe("C1");
  });
  test("carro flex usado só com etanol ou gasolina muda o tipo de emissão", async () => {
    const {db, h} = setup();
    const a = await h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "AAA1A11", year: 2022, fuel: "alcohol"}));
    expect(db.read(`vehicles/${a.vehicleId}`)).toMatchObject({type: "alcohol", fuel: "alcohol"});
    const g = await h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "AAA2A22", year: 2022, fuel: "gasoline"}));
    expect(db.read(`vehicles/${g.vehicleId}`)).toMatchObject({type: "carGasolineSmall", fuel: "gasoline"});
    const f = await h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "AAA3A33", year: 2022, fuel: "flex"}));
    expect(db.read(`vehicles/${f.vehicleId}`)).toMatchObject({type: "carFlexSmall", fuel: "flex"});
  });
  test("combustível que o modelo não aceita é ignorado (não dá para declarar elétrico num diesel)", async () => {
    const {db, h} = setup();
    const r = await h.registerVehicle(rq("P1", {modelId: "mDiesel", licensePlate: "EEE1E11", year: 2022, fuel: "electric"}));
    expect(db.read(`vehicles/${r.vehicleId}`)).toMatchObject({type: "heavyTruckDiesel", fuel: "diesel"});
  });
  test("placa repetida e dados inválidos", async () => {
    const {h} = setup();
    await h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "ZZZ9Z99", year: 2022}));
    await expect(h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "zzz9z99", year: 2022}))).rejects.toMatchObject({code: "already-exists"});
    await expect(h.registerVehicle(rq("P1", {modelId: "mFlex", licensePlate: "ABC", year: 2022}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.registerVehicle(rq("P1", {licensePlate: "ABC1D23", year: 2022}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.registerVehicle(rq(null, {}))).rejects.toMatchObject({code: "unauthenticated"});
  });
});

describe("registerVehicle: placa digitada", () => {
  test("hífen e minúsculas são normalizados; duplicata é detectada mesmo com formato diferente", async () => {
    const {db, h} = setup();
    const a = await h.registerVehicle(rq("C1", {modelId: "mDiesel", licensePlate: " abc-1d23 ", year: 2022}));
    expect(db.read(`vehicles/${a.vehicleId}`).licensePlate).toBe("ABC1D23");
    await expect(h.registerVehicle(rq("P1", {modelId: "mDiesel", licensePlate: "ABC1D23", year: 2022})))
        .rejects.toMatchObject({code: "already-exists"});
    await expect(h.registerVehicle(rq("P1", {modelId: "mDiesel", licensePlate: "AB-12", year: 2022})))
        .rejects.toMatchObject({code: "invalid-argument"});
  });
});
