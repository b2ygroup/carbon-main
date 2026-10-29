"use strict";

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const core = require("../fleet_core");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 21, 20, 0, 0);

function setup() {
  const db = new FakeDB({now: () => NOW});
  const log = {warn() {}, error() {}, info() {}};
  const h = createFleetHandlers({db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => NOW});
  db.seed("users/C1", {accountType: "PJ", fullName: "Gestor"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "Motorista Piloto"});
  db.seed("vehicles/vPilot", {userId: "C1", companyId: "C1", licensePlate: "JHA5665", type: "heavyTruckDiesel"});
  db.seed("vehicles/vEV", {userId: "C1", companyId: "C1", licensePlate: "EVC0B27", type: "carElectricCompact"});
  db.seed("vehicles/vEV2", {userId: "C1", companyId: "C1", licensePlate: "EVC0B28", type: "carElectricCompact"});
  db.seed("vehicles/vNormal", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel"});
  return {db, h};
}
const req = (uid, data) => ({auth: {uid}, data});
const route = Array.from({length: 20}, (_, i) => [-23.55 + i * 0.001, -46.63 + i * 0.001]);
const finish = (vehicleId) => ({
  vehicleId, distanceKm: 12, startTime: new Date(NOW - 3600000).toISOString(), endTime: new Date(NOW).toISOString(),
  origin: "A", destination: "B", routePoints: route, clientTripId: "t1",
});

test("isPilotPlate normaliza a placa", () => {
  expect(core.isPilotPlate("jha-5665")).toBe(true);
  expect(core.isPilotPlate("JHA5665")).toBe(true);
  expect(core.isPilotPlate("ABC1D23")).toBe(false);
  expect(core.isPilotPlate(null)).toBe(false);
});

test("placa do piloto inicia e finaliza sem foto de placa nem hodômetro", async () => {
  const {db, h} = setup();
  await h.startTrip(req("D1", {vehicleId: "vPilot", origin: "A", lat: -23.55, lng: -46.63, clientTripId: "t1"}));
  expect(db.read("active_trips/D1")).toMatchObject({licensePlate: "JHA5665", pilotMode: true});
  const out = await h.finalizeTrip(req("D1", finish("vPilot")));
  expect(out.co2EmittedKg).toBeGreaterThan(0);
  expect(out.flaggedForReview).toBe(false);
  expect(db.read(`trips/${out.tripId}`)).toMatchObject({pilotMode: true, recognizedPlate: null});
});

test("outra placa continua exigindo a foto da placa", async () => {
  const {h} = setup();
  await expect(h.startTrip(req("D1", {vehicleId: "vNormal", origin: "A"}))).rejects.toMatchObject({code: "failed-precondition"});
  await expect(h.finalizeTrip(req("D1", finish("vNormal")))).rejects.toMatchObject({code: "failed-precondition"});
});

test("placa de teste do elétrico (EVC0B27) é reconhecida com qualquer formatação", () => {
  expect(core.isPilotPlate("EVC0B27")).toBe(true);
  expect(core.isPilotPlate("evc-0b27")).toBe(true);
  expect(core.isPilotPlate("EVC0B28")).toBe(false);
});

test("elétrico EVC0B27 inicia e finaliza sem foto de placa nem hodômetro", async () => {
  const {db, h} = setup();
  await h.startTrip(req("D1", {vehicleId: "vEV", origin: "A", lat: -23.55, lng: -46.63, clientTripId: "t1"}));
  expect(db.read("active_trips/D1")).toMatchObject({licensePlate: "EVC0B27", pilotMode: true});
  const out = await h.finalizeTrip(req("D1", finish("vEV")));
  expect(out.flaggedForReview).toBe(false);
  expect(db.read(`trips/${out.tripId}`)).toMatchObject({pilotMode: true, recognizedPlate: null});
});

test("outro elétrico (placa diferente) continua exigindo a foto da placa", async () => {
  const {h} = setup();
  await expect(h.startTrip(req("D1", {vehicleId: "vEV2", origin: "A"}))).rejects.toMatchObject({code: "failed-precondition"});
  await expect(h.finalizeTrip(req("D1", finish("vEV2")))).rejects.toMatchObject({code: "failed-precondition"});
});
