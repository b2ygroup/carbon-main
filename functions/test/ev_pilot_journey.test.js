"use strict";

// Jornada do elétrico de teste (EVC0B27): o motorista faz a viagem sem fotos,
// o gestor aprova e o que o carro gerou precisa aparecer nos indicadores da empresa.

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {createImpactHandlers} = require("../company_impact");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 24, 15, 0, 0);
const H = 3600000;

function setup() {
  const db = new FakeDB({now: () => NOW});
  const log = {warn() {}, error() {}, info() {}};
  const deps = {db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => NOW};
  const fleet = createFleetHandlers(deps);
  const impact = createImpactHandlers(deps);
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João Próprio", driverType: "own"});
  db.seed("vehicles/vEV", {userId: "C1", companyId: "C1", licensePlate: "EVC0B27", type: "carElectricCompact", make: "BYD", model: "Dolphin"});
  for (const id of ["C1", "D1"]) db.seed(`wallets/${id}`, {balance: 0, userId: id});
  return {db, fleet, impact};
}
const rq = (uid, data) => ({auth: {uid}, data});
const route = Array.from({length: 20}, (_, i) => [-23.55 + i * 0.01, -46.63 + i * 0.01]);

async function driveAndApprove(s, km = 40) {
  await s.fleet.startTrip(rq("D1", {vehicleId: "vEV", origin: "São Paulo", lat: -23.55, lng: -46.63, clientTripId: "ev1"}));
  const out = await s.fleet.finalizeTrip(rq("D1", {
    vehicleId: "vEV", distanceKm: km, startTime: new Date(NOW - 2 * H).toISOString(), endTime: new Date(NOW - H).toISOString(),
    origin: "São Paulo", destination: "Campinas", routePoints: route, clientTripId: "ev1",
  }));
  return out;
}

test("elétrico: a viagem aprovada entra em km, CO₂ evitado e nas tabelas do painel", async () => {
  const s = setup();
  const out = await driveAndApprove(s);
  expect(out.approvalStatus).toBe("pending");

  let cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
  expect(cock.pending.trips).toBe(1);
  expect(cock.periods.month.trips).toBe(0);

  await s.fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
  cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));

  expect(cock.pending.trips).toBe(0);
  expect(cock.periods.month.trips).toBe(1);
  expect(cock.periods.month.km).toBeCloseTo(40, 1);
  expect(cock.balance.trips).toBe(1);
  expect(cock.balance.co2SavedKg).toBeGreaterThan(0);
  expect(cock.byVehicle.find((v) => v.plate === "EVC0B27")).toMatchObject({trips: 1});
  expect(cock.byDriver.find((d) => d.userId === "D1")).toMatchObject({trips: 1});

  const list = await s.fleet.getFleetTrips(rq("C1", {status: "approved", range: "all"}));
  expect(list.trips.map((t) => t.id)).toContain(out.tripId);
});

test("elétrico: benefícios, árvores e ranking mostram o que ele evitou", async () => {
  const s = setup();
  const out = await driveAndApprove(s, 300);
  await s.fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));

  const cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
  expect(cock.benefits.co2AvoidedKg).toBeGreaterThan(0);
  expect(cock.benefits.cleanTrips).toBe(1);
  expect(cock.benefits.cleanKm).toBeCloseTo(300, 1);
  expect(cock.benefits.treesEquivalent).toBeCloseTo(cock.benefits.co2AvoidedKg / 22, 1);
  expect(cock.periods.month.treesEquivalent).toBeGreaterThan(0);
  expect(cock.benefits.kgPerTree).toBe(22);
  expect(cock.benefits.coinsEarned).toBeGreaterThan(0);
  expect(cock.benefits.coinsEarned).toBeCloseTo(s.db.read("wallets/C1").balance, 2);

  const rk = await s.impact.getCompanyImpactRanking(rq("C1", {}));
  const me = rk.ranking.find((r) => r.companyId === "C1");
  expect(me.totalCo2Kg).toBeCloseTo(cock.benefits.co2AvoidedKg, 1);
  expect(me.treesExact).toBeCloseTo(cock.benefits.treesEquivalent, 1);
});

test("elétrico: pendente e recusado não entram nos benefícios nem no ranking", async () => {
  const s = setup();
  const out = await driveAndApprove(s, 100);
  let cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
  expect(cock.benefits.co2AvoidedKg).toBe(0);
  await s.fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "Placa não confere"}));
  cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
  expect(cock.benefits.co2AvoidedKg).toBe(0);
  const rk = await s.impact.getCompanyImpactRanking(rq("C1", {}));
  expect(rk.ranking).toHaveLength(0);
});

test("a viagem gravada diz se é emissão ou economia (histórico não mostra elétrico como emissão)", async () => {
  const s = setup();
  const out = await driveAndApprove(s);
  expect(s.db.read(`trips/${out.tripId}`)).toMatchObject({isEmission: false, co2EmittedKg: 0});
});

test("hora local do celular sem fuso (app antigo) não vira \"horário difere 180 min\"", async () => {
  const s = setup();
  const core = require("../fleet_core");
  // 12:21 em Brasília = 15:21 UTC; o app antigo mandava "2026-10-24T12:21:04.000" sem fuso
  expect(core.toMs("2026-10-24T12:21:04.000")).toBe(Date.UTC(2026, 9, 24, 15, 21, 4));
  expect(core.toMs("2026-10-24T15:21:04.000Z")).toBe(Date.UTC(2026, 9, 24, 15, 21, 4));
  expect(core.toMs("2026-10-24T12:21:04-03:00")).toBe(Date.UTC(2026, 9, 24, 15, 21, 4));

  await s.fleet.startTrip(rq("D1", {vehicleId: "vEV", origin: "A", lat: -23.55, lng: -46.63, clientTripId: "tz1"}));
  const local = (ms) => new Date(ms - 3 * H).toISOString().replace("Z", ""); // relógio de Brasília, sem fuso
  const out = await s.fleet.finalizeTrip(rq("D1", {
    vehicleId: "vEV", distanceKm: 4.4, startTime: local(NOW - 20 * 60000), endTime: local(NOW - 60000),
    origin: "A", destination: "B", routePoints: route, clientTripId: "tz1",
  }));
  expect(out.flaggedForReview).toBe(false);
  expect(s.db.read(`trips/${out.tripId}`).flagReason).toBeNull();
});

test("viagem curta do elétrico mostra árvores com 2 casas, não zero", async () => {
  const s = setup();
  const out = await driveAndApprove(s, 4.4);
  await s.fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
  const cock = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
  expect(cock.benefits.co2AvoidedKg).toBeGreaterThan(0);
  expect(cock.benefits.treesEquivalent).toBeGreaterThan(0);
});
