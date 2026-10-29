"use strict";

// Roteiro da demonstração para a transportadora, de ponta a ponta e com vários
// atores: gestor, motorista próprio, terceiro, diesel e elétrico. Garante que os
// números que o gestor vê batem entre si (indicadores = soma dos motoristas =
// soma dos veículos), que só o aprovado conta, que a compensação abate o saldo
// e que benefícios, árvores e ranking saem do mesmo dado.

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {createImpactHandlers} = require("../company_impact");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 27, 15, 0, 0); // terça-feira
const H = 3600000;
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const iso = (ms) => new Date(ms).toISOString();
const code = async (p) => {
  try {
    await p;
    return null;
  } catch (e) {
    return e.code;
  }
};

function setup() {
  const db = new FakeDB({now: () => NOW});
  const log = {warn() {}, error() {}, info() {}};
  const deps = {db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => NOW};
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra Transportadora"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João Próprio", driverType: "own"});
  db.seed("users/D2", {accountType: "PF", companyId: "C1", fullName: "Marcos Terceiro", driverType: "third_party", thirdPartyCompany: "TransX"});
  db.seed("vehicles/vD", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel", make: "Volvo", model: "FH 540"});
  db.seed("vehicles/vEV", {userId: "C1", companyId: "C1", licensePlate: "EVC0B27", type: "carElectricCompact", make: "BYD", model: "Dolphin"});
  db.seed("vehicles/vBus", {userId: "C1", companyId: "C1", licensePlate: "BUS1E11", type: "busElectric"});
  for (const id of ["C1", "C2", "D1", "D2"]) db.seed(`wallets/${id}`, {balance: 0, userId: id});
  return {db, fleet: createFleetHandlers(deps), impact: createImpactHandlers(deps)};
}

let seq = 0;
function trip(vehicleId, plate, km, over = {}) {
  seq++;
  const photos = plate === "EVC0B27" ? {} : {
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg", odometerEndImageURL: "https://img/o2.jpg",
    recognizedPlateText: plate,
    recognizedOdometerStartText: String(10000 * seq), recognizedOdometerEndText: String(10000 * seq + Math.round(km)),
  };
  return {
    vehicleId, distanceKm: km, startTime: iso(NOW - 3 * H + seq * 1000), endTime: iso(NOW - H + seq * 1000),
    origin: "São Paulo", destination: "Campinas",
    routePoints: [[-23.55, -46.63], [-23.2, -46.9], [-22.9, -47.06]],
    startLat: -23.55, startLng: -46.63, endLat: -22.9, endLng: -47.06, clientTripId: `k${seq}`,
    ...photos, ...over,
  };
}

const sum = (rows, k) => Math.round(rows.reduce((a, r) => a + (r[k] || 0), 0) * 100) / 100;

async function runDay(s) {
  const t1 = await s.fleet.finalizeTrip(rq("D1", trip("vD", "ABC1D23", 100)));
  const t2 = await s.fleet.finalizeTrip(rq("D2", trip("vD", "ABC1D23", 80)));
  const t3 = await s.fleet.finalizeTrip(rq("D1", trip("vEV", "EVC0B27", 120)));
  const t4 = await s.fleet.finalizeTrip(rq("D2", trip("vBus", "BUS1E11", 60)));
  const t5 = await s.fleet.finalizeTrip(rq("D2", trip("vD", "ABC1D23", 50)));
  return {t1, t2, t3, t4, t5};
}

describe("demonstração da transportadora", () => {
  test("tudo começa na fila do gestor e nada conta antes da aprovação", async () => {
    const s = setup();
    await runDay(s);
    const c = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(c.pending.trips).toBe(5);
    expect(c.periods.month.trips).toBe(0);
    expect(c.balance.toOffsetKg).toBe(0);
    expect(c.benefits.co2AvoidedKg).toBe(0);
    expect((await s.impact.getCompanyImpactRanking(rq("C1", {}))).ranking).toHaveLength(0);
  });

  test("depois de aprovar, indicadores = soma dos motoristas = soma dos veículos", async () => {
    const s = setup();
    const t = await runDay(s);
    for (const id of [t.t1, t.t2, t.t3, t.t4]) {
      await s.fleet.reviewTrip(rq("C1", {tripId: id.tripId, decision: "approve"}));
    }
    await s.fleet.reviewTrip(rq("C1", {tripId: t.t5.tripId, decision: "reject", note: "Itinerário não confere"}));

    const c = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
    const p = c.periods.month;
    expect(p.trips).toBe(4);
    expect(p.km).toBeCloseTo(100 + 80 + 120 + 60, 1);
    expect(c.pending.trips).toBe(0);
    expect(c.rejectedMonth).toBe(1);

    // consistência entre as três visões do mesmo dado
    expect(sum(c.byDriver, "km")).toBeCloseTo(p.km, 1);
    expect(sum(c.byVehicle, "km")).toBeCloseTo(p.km, 1);
    expect(sum(c.byDriver, "co2Kg")).toBeCloseTo(p.co2Kg, 1);
    expect(sum(c.byVehicle, "co2Kg")).toBeCloseTo(p.co2Kg, 1);
    expect(sum(c.byDriver, "co2SavedKg")).toBeCloseTo(p.co2SavedKg, 1);
    expect(sum(c.byVehicle, "co2SavedKg")).toBeCloseTo(p.co2SavedKg, 1);

    // o diesel emite; os elétricos evitam
    const diesel = c.byVehicle.find((v) => v.plate === "ABC1D23");
    const ev = c.byVehicle.find((v) => v.plate === "EVC0B27");
    const bus = c.byVehicle.find((v) => v.plate === "BUS1E11");
    expect(diesel.co2Kg).toBeGreaterThan(0);
    expect(ev.co2Kg).toBe(0);
    expect(ev.co2SavedKg).toBeGreaterThan(0);
    expect(bus.co2SavedKg).toBeGreaterThan(0);

    // benefícios = só o que os limpos evitaram
    expect(c.benefits.co2AvoidedKg).toBeCloseTo(ev.co2SavedKg + bus.co2SavedKg, 1);
    expect(c.benefits.cleanTrips).toBe(2);
    expect(c.benefits.cleanKm).toBeCloseTo(180, 1);
    expect(c.benefits.treesEquivalent).toBeCloseTo(c.benefits.co2AvoidedKg / 22, 1);
    expect(c.balance.co2Kg).toBeCloseTo(p.co2Kg, 2);
  });

  test("aprovar duas vezes não credita duas vezes; recusado nunca vira aprovado", async () => {
    const s = setup();
    const t = await runDay(s);
    await s.fleet.reviewTrip(rq("C1", {tripId: t.t3.tripId, decision: "approve"}));
    const w1 = s.db.read("wallets/C1").balance;
    await s.fleet.reviewTrip(rq("C1", {tripId: t.t3.tripId, decision: "approve"}));
    expect(s.db.read("wallets/C1").balance).toBe(w1);
    await s.fleet.reviewTrip(rq("C1", {tripId: t.t5.tripId, decision: "reject", note: "Placa não confere"}));
    expect(await code(s.fleet.reviewTrip(rq("C1", {tripId: t.t3.tripId, decision: "reject", note: "Tarde demais"})))).toBe("failed-precondition");
  });

  test("a frota limpa gera B2Y Coins e eles pagam a compensação do diesel", async () => {
    const s = setup();
    const t = await runDay(s);
    for (const id of [t.t1, t.t2, t.t3, t.t4]) await s.fleet.reviewTrip(rq("C1", {tripId: id.tripId, decision: "approve"}));
    let c = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
    const open = c.balance.toOffsetKg;
    const coins = s.db.read("wallets/C1").balance;
    expect(coins).toBeGreaterThan(0);
    expect(c.benefits.coinsEarned).toBeGreaterThan(0);
    expect(open).toBeGreaterThan(coins); // diesel emite mais do que os limpos geram em coins

    await s.impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: Math.floor(coins * 100) / 100}));
    c = await s.fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(c.balance.offsetKg).toBeGreaterThan(0);
    expect(c.balance.toOffsetKg).toBeCloseTo(open - c.balance.offsetKg, 1);
    expect(c.benefits.offsetKg).toBeCloseTo(c.balance.offsetKg, 2);

    // ranking = evitado + compensado
    const rk = (await s.impact.getCompanyImpactRanking(rq("C1", {}))).ranking[0];
    expect(rk.companyId).toBe("C1");
    expect(rk.totalCo2Kg).toBeCloseTo(c.benefits.totalImpactKg, 1);
    expect(rk.treesExact).toBeCloseTo(c.benefits.treesEquivalent, 1);
  });

  test("filtros da lista de viagens e isolamento entre empresas", async () => {
    const s = setup();
    const t = await runDay(s);
    for (const id of [t.t1, t.t3]) await s.fleet.reviewTrip(rq("C1", {tripId: id.tripId, decision: "approve"}));

    const pend = await s.fleet.getFleetTrips(rq("C1", {status: "pending", range: "all"}));
    expect(pend.trips).toHaveLength(3);
    const appr = await s.fleet.getFleetTrips(rq("C1", {status: "approved", range: "all"}));
    expect(appr.trips.map((x) => x.id).sort()).toEqual([t.t1.tripId, t.t3.tripId].sort());
    const byDriver = await s.fleet.getFleetTrips(rq("C1", {status: "approved", range: "all", driverId: "D1"}));
    expect(byDriver.trips).toHaveLength(2);
    const byVehicle = await s.fleet.getFleetTrips(rq("C1", {status: "approved", range: "all", vehicleId: "vEV"}));
    expect(byVehicle.trips).toHaveLength(1);

    // outra transportadora não vê nada, e motorista não abre o painel
    const other = await s.fleet.getFleetCockpit(rq("C2", {range: "month"}));
    expect(other.periods.month.trips).toBe(0);
    expect(other.benefits.co2AvoidedKg).toBe(0);
    expect(await code(s.fleet.getFleetCockpit(rq("D1", {range: "month"})))).not.toBeNull();
    expect(await code(s.fleet.reviewTrip(rq("C2", {tripId: t.t1.tripId, decision: "approve"})))).toBe("permission-denied");
  });
});
