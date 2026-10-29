"use strict";

// Case piloto de logística (fictício, só para validar o fluxo): frota com
// caminhões a diesel e um elétrico, motoristas próprios e terceiros, viagens
// com prova (foto/odômetro/GPS), painel, compensação, Selo Verde, hub de
// incentivos e dossiê. Nenhum dado real de empresa é usado.

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {createVehicleHandlers} = require("../vehicles");
const {createImpactHandlers} = require("../company_impact");
const {createIncentiveHandlers} = require("../incentives");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 20, 15, 0, 0);
const H = 3600000;
const clock = {t: NOW};
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const iso = (ms) => new Date(ms).toISOString();
const route = (n = 30) => Array.from({length: n}, (_, i) => [-23.55 + i * 0.001, -46.63 + i * 0.001]);

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  const deps = {db, FieldValue: db.FieldValue, calculateTripEmissions, logger: {warn() {}, error() {}, info() {}}, now: () => clock.t};
  db.seed("users/CASO", {accountType: "PJ", fullName: "Empresa de Logística (case piloto)", tradeName: "Case Logística", cnpj: "11222333000181", email: "gestor@caso.test"});
  db.seed("users/M1", {accountType: "PF", companyId: "CASO", fullName: "Motorista Próprio 1", driverType: "own"});
  db.seed("users/M2", {accountType: "PF", companyId: "CASO", fullName: "Motorista Próprio 2", driverType: "own"});
  db.seed("users/M3", {accountType: "PF", companyId: "CASO", fullName: "Terceiro 1", driverType: "third_party", thirdPartyCompany: "Transportadora X"});
  db.seed("vehicle_models/mTruck", {make: "Marca", model: "Cavalo 6x2", year: 2022, category: "Caminhao", fuel: "diesel", fuels: ["diesel"], type: "heavyTruckDiesel"});
  db.seed("vehicle_models/mVan", {make: "Marca", model: "Van elétrica", year: 2024, category: "Onibus", fuel: "electric", fuels: ["electric"], type: "busElectric"});
  for (const id of ["CASO", "M1", "M2", "M3"]) db.seed(`wallets/${id}`, {balance: 0, userId: id});
  return {
    db, fleet: createFleetHandlers(deps), veh: createVehicleHandlers(deps),
    impact: createImpactHandlers(deps), inc: createIncentiveHandlers({db, FieldValue: db.FieldValue, now: () => clock.t}),
  };
}

async function drive(fleet, uid, vehicle, plate, key, km, approve = true) {
  await fleet.startTrip(rq(uid, {
    vehicleId: vehicle, recognizedPlateText: plate, recognizedOdometerStartText: "1000",
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg",
    origin: "Origem", lat: -23.55, lng: -46.63, clientTripId: key,
  }));
  await fleet.pingTrip(rq(uid, {lat: -23.2, lng: -46.9}));
  const out = await fleet.finalizeTrip(rq(uid, {
    vehicleId: vehicle, distanceKm: km, startTime: iso(NOW - 3 * H), endTime: iso(NOW - H),
    origin: "Origem", destination: "Destino",
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg", odometerEndImageURL: "https://img/o2.jpg",
    recognizedPlateText: plate, recognizedOdometerStartText: "1000", recognizedOdometerEndText: String(1000 + km),
    routePoints: route(), startLat: -23.55, startLng: -46.63, endLat: -22.9, endLng: -47.06, clientTripId: key,
  }));
  // Motorista de empresa: a viagem só conta depois que o gestor aprova.
  if (approve && out.approvalStatus === "pending") {
    await fleet.reviewTrip(rq("CASO", {tripId: out.tripId, decision: "approve"}));
  }
  return out;
}

describe("case piloto de logística: do cadastro ao dossiê", () => {
  test("frota mista: medir, provar, separar escopos, compensar, selo e incentivos", async () => {
    const {db, fleet, veh, impact, inc} = setup();
    const t1 = await veh.registerVehicle(rq("CASO", {modelId: "mTruck", licensePlate: "ABC1D23", year: 2022, category: "Caminhao"}));
    const t2 = await veh.registerVehicle(rq("CASO", {modelId: "mTruck", licensePlate: "DEF2G34", year: 2022, category: "Caminhao"}));
    const ev = await veh.registerVehicle(rq("CASO", {modelId: "mVan", licensePlate: "EVE1A11", year: 2024, category: "Onibus"}));
    await fleet.assignVehicle(rq("CASO", {driverId: "M1", vehicleId: t1.vehicleId}));
    await fleet.assignVehicle(rq("CASO", {driverId: "M2", vehicleId: t2.vehicleId}));

    const a = await drive(fleet, "M1", t1.vehicleId, "ABC1D23", "k1", 420);
    const b = await drive(fleet, "M2", t2.vehicleId, "DEF2G34", "k2", 310);
    const c = await drive(fleet, "M3", ev.vehicleId, "EVE1A11", "k3", 150);
    expect(a.co2EmittedKg).toBeGreaterThan(0);
    expect(b.co2EmittedKg).toBeGreaterThan(0);
    expect(c.co2SavedKg).toBeGreaterThan(0); // elétrico evita CO₂ contra a linha de base

    // retry de rede não duplica
    await drive(fleet, "M1", t1.vehicleId, "ABC1D23", "k1", 420).catch(() => {});

    const cockpit = await fleet.getFleetCockpit(rq("CASO", {range: "month"}));
    expect(cockpit.periods.month.trips).toBe(3);
    const emitted = a.co2EmittedKg + b.co2EmittedKg;
    expect(cockpit.periods.month.km).toBe(880);
    expect(cockpit.periods.month.co2Kg).toBeCloseTo(emitted, 1);
    expect(cockpit.periods.month.finished).toBe(3);

    // compensa parte com as moedas ganhas pela frota elétrica
    const coins = Math.floor(c.creditsEarned);
    expect(coins).toBeGreaterThan(0);
    await impact.compensateCo2WithCoins(rq("CASO", {co2ToOffset: coins}));

    // hub de incentivos usa as mesmas viagens
    const hub = await inc.getIncentiveHub(rq("CASO", {}));
    expect(hub.footprint.totals.trips).toBe(3);
    expect(hub.footprint.totals.km).toBe(880);
    expect(hub.footprint.totals.offsetKg).toBe(coins);
    expect(hub.whyMeasure).toHaveLength(3);
    const text = JSON.stringify(hub.incentives) + JSON.stringify(hub.insights);
    expect(text).not.toMatch(/garantid|direito ao benef|aprovado autom/i);

    // dossiê: só dados da própria empresa
    db.seed("trips/outra", {userId: "X", companyId: "OUTRA", vehicleType: "heavyTruckDiesel", driverType: "own", distanceKm: 99999,
      co2EmittedKg: 99999, endTime: new Date(NOW - H)});
    const dossier = await inc.getIncentiveDossier(rq("CASO", {months: 12}));
    expect(dossier.totals.km).toBe(880);
    expect(dossier.fleet.vehicles).toBe(3);

    // isolamento: outra empresa e motorista não veem
    await expect(inc.getIncentiveHub(rq("M1", {}))).rejects.toMatchObject({code: "permission-denied"});
  });
});
