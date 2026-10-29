"use strict";

// Relatório da empresa: separa o que foi registrado, calculado, validado e comprovado
// (atualização pedida para a apresentação à DFT).

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 27, 15, 0, 0);
const H = 3600000;
const rq = (uid, data) => ({auth: {uid}, data});

function setup() {
  const db = new FakeDB({now: () => NOW});
  const log = {warn() {}, error() {}, info() {}};
  const h = createFleetHandlers({db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => NOW});
  db.seed("users/C1", {accountType: "PJ", fullName: "DFT Logística"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "Motorista"});
  return {db, h};
}
let n = 0;
function trip(db, over = {}) {
  n++;
  db.seed(`trips/t${n}`, {
    userId: "D1", companyId: "C1", vehicleId: "v", vehicleType: "heavyTruckDiesel", distanceKm: 100,
    startTime: new Date(NOW - 3 * H), endTime: new Date(NOW - H), co2EmittedKg: 108, co2SavedKg: 0,
    approvalStatus: "approved", calculationMethod: "gps_server_verified", flaggedForReview: false,
    plateImageURL: "p", odometerStartImageURL: "a", odometerEndImageURL: "b", odometerKm: 100, ...over,
  });
}

test("separa viagens completas, incompletas, aprovadas, pendentes e recusadas", async () => {
  const {db, h} = setup();
  trip(db); // completa e aprovada
  trip(db, {plateImageURL: null}); // sem foto da placa → incompleta, aprovada
  trip(db, {calculationMethod: "manual_route", odometerKm: null}); // rota calculada → incompleta
  trip(db, {approvalStatus: "pending"}); // pendente completa
  trip(db, {approvalStatus: "rejected"});
  trip(db, {pilotMode: true, odometerKm: null, plateImageURL: null, odometerStartImageURL: null, odometerEndImageURL: null}); // piloto: completa
  const t = (await h.getFleetCockpit(rq("C1", {}))).traceability;
  expect(t.trips).toMatchObject({total: 6, approved: 4, pending: 1, rejected: 1, complete: 3, incomplete: 2});
  expect(t.km.registered).toBe(400);      // só aprovadas
  expect(t.km.withFullProof).toBe(200);   // aprovadas e completas
  expect(t.km.withOdometerCheck).toBe(200); // só as que têm hodômetro conferido
  expect(t.validation).toMatchObject({validatedBy: "DFT Logística", approvedTrips: 4, issuedAtMs: NOW});
});

test("combustível, fator e emissão estimada; elétrico aparece como evitado", async () => {
  const {db, h} = setup();
  trip(db);
  trip(db, {vehicleType: "carElectricCompact", co2EmittedKg: 0, co2SavedKg: 7, distanceKm: 20});
  const t = (await h.getFleetCockpit(rq("C1", {}))).traceability;
  const d = t.fuels.find((f) => f.vehicleType === "heavyTruckDiesel");
  expect(d).toMatchObject({fuel: "diesel", km: 100, co2EmittedKg: 108, factorKgPerKm: 1.08});
  expect(d.basis).toMatch(/2\.7 kg CO₂ por litro/);
  const e = t.fuels.find((f) => f.vehicleType === "carElectricCompact");
  expect(e).toMatchObject({fuel: "eletricidade", co2EmittedKg: 0, co2SavedKg: 7});
  expect(t.estimatedCo2Kg).toBe(108);
  expect(t.method).toMatch(/Não é medição direta nem compensação efetivada/);
});

test("créditos: B2Y Coin ≠ certificado adquirido ≠ certificado aposentado", async () => {
  const {db, h} = setup();
  trip(db);
  db.seed("carbon_offsets/o1", {userId: "C1", companyId: "C1", offsetAmountKg: 30, createdAt: new Date(NOW - H)});
  db.seed("certified_offset_orders/c1", {companyId: "C1", tonnes: 2, status: "quoted"});
  db.seed("certified_offset_orders/c2", {companyId: "C1", tonnes: 3, status: "paid"});
  db.seed("certified_offset_orders/c3", {companyId: "C1", tonnes: 5, status: "retired",
    retirement: {quantity: 4, serials: "VCS-123", retirementUrl: "https://registro/1"}});
  db.seed("certified_offset_orders/c4", {companyId: "C2", tonnes: 99, status: "retired", retirement: {quantity: 99}});
  const c = (await h.getFleetCockpit(rq("C1", {}))).traceability.credits;
  expect(c).toMatchObject({b2yCoinOffsetKg: 30, certifiedAcquiredTonnes: 8, certifiedRetiredTonnes: 4,
    certifiedRetiredOrders: 1, certifiedRetiredWithEvidence: 1});
});

test("sem viagens nem créditos: tudo zerado, sem quebrar", async () => {
  const {h} = setup();
  const t = (await h.getFleetCockpit(rq("C1", {}))).traceability;
  expect(t.trips.total).toBe(0);
  expect(t.fuels).toEqual([]);
  expect(t.credits.certifiedRetiredTonnes).toBe(0);
});
