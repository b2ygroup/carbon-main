"use strict";

// Jornada completa do case "empresa de logística", ponta a ponta, com os
// handlers reais (frota, veículos, impacto) sobre o mesmo banco falso:
// cadastro de veículos -> atribuição -> rotas dos motoristas -> CO₂ ->
// painel -> compensação -> Selo Verde -> ranking.

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {createVehicleHandlers} = require("../vehicles");
const {createImpactHandlers} = require("../company_impact");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 20, 15, 0, 0);
const H = 3600000;
const DAY = 24 * H;
const clock = {t: NOW};

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  const log = {warn: jest.fn(), error: jest.fn(), info: jest.fn()};
  const deps = {db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => clock.t};
  const fleet = createFleetHandlers(deps);
  const veh = createVehicleHandlers(deps);
  const impact = createImpactHandlers(deps);
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes", email: "gestor@translog.com"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra Empresa"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João Próprio", driverType: "own"});
  db.seed("users/D2", {accountType: "PF", companyId: "C1", fullName: "Marcos Terceiro", driverType: "third_party", thirdPartyCompany: "TransX"});
  db.seed("users/X1", {accountType: "PF", companyId: "C2", fullName: "Motorista da Outra"});
  db.seed("users/P1", {accountType: "PF", fullName: "Pessoa Física"});
  db.seed("vehicle_models/mTruck", {make: "Volvo", model: "FH 540", year: 2022, category: "Caminhao", fuel: "diesel", fuels: ["diesel"], type: "heavyTruckDiesel"});
  db.seed("vehicle_models/mBus", {make: "BYD", model: "D9W", year: 2024, category: "Onibus", fuel: "electric", fuels: ["electric"], type: "busElectric"});
  for (const id of ["C1", "C2", "D1", "D2", "X1", "P1"]) db.seed(`wallets/${id}`, {balance: 0, userId: id});
  return {db, fleet, veh, impact};
}

const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const iso = (ms) => new Date(ms).toISOString();
const route = (n = 30) => Array.from({length: n}, (_, i) => [-23.55 + i * 0.001, -46.63 + i * 0.001]);

// Roda uma viagem completa (início -> ping -> fim) como o app faz.
async function drive(fleet, uid, vehicle, plate, tripKey, km = 100, approve = true) {
  await fleet.startTrip(rq(uid, {
    vehicleId: vehicle, recognizedPlateText: plate, recognizedOdometerStartText: "1000",
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg",
    origin: "São Paulo", lat: -23.55, lng: -46.63, clientTripId: tripKey,
  }));
  await fleet.pingTrip(rq(uid, {lat: -23.2, lng: -46.9}));
  const out = await fleet.finalizeTrip(rq(uid, {
    vehicleId: vehicle, distanceKm: km, startTime: iso(NOW - 2 * H), endTime: iso(NOW),
    origin: "São Paulo", destination: "Campinas",
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg", odometerEndImageURL: "https://img/o2.jpg",
    recognizedPlateText: plate, recognizedOdometerStartText: "1000", recognizedOdometerEndText: String(1000 + km),
    routePoints: route(), startLat: -23.55, startLng: -46.63, endLat: -22.9, endLng: -47.06, clientTripId: tripKey,
  }));
  // Motorista de empresa: a viagem só conta depois que o gestor aprova.
  if (approve && out.approvalStatus === "pending") {
    await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
  }
  return out;
}

async function frotaCadastrada() {
  const ctx = setup();
  const truck = await ctx.veh.registerVehicle(rq("C1", {modelId: "mTruck", licensePlate: "abc1d23", year: 2022, category: "Caminhao"}));
  const bus = await ctx.veh.registerVehicle(rq("C1", {modelId: "mBus", licensePlate: "EVE1A11", year: 2024, category: "Onibus"}));
  return {...ctx, truckId: truck.vehicleId, busId: bus.vehicleId};
}

describe("1. cadastro e atribuição", () => {
  test("veículo cadastrado pela empresa nasce como da frota, com tipo do catálogo", async () => {
    const {db, truckId} = await frotaCadastrada();
    expect(db.read(`vehicles/${truckId}`)).toMatchObject({
      userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel", make: "Volvo",
    });
  });

  test("placa duplicada é recusada, inclusive vinda de outra empresa", async () => {
    const {veh} = await frotaCadastrada();
    await expect(veh.registerVehicle(rq("X1", {modelId: "mTruck", licensePlate: "ABC1D23", year: 2022})))
        .rejects.toMatchObject({code: "already-exists"});
  });

  test("atribuir caminhão ao motorista: ele vê como dele; o outro vê reservado", async () => {
    const {fleet, truckId} = await frotaCadastrada();
    await fleet.assignVehicle(rq("C1", {driverId: "D1", vehicleId: truckId}));
    const mine = await fleet.getDriverVehicles(rq("D1", {}));
    expect(mine.hasCompany).toBe(true);
    expect(mine.vehicles.find((v) => v.id === truckId).status).toBe("assigned_to_me");
    const other = await fleet.getDriverVehicles(rq("D2", {}));
    expect(other.vehicles.find((v) => v.id === truckId).status).toBe("reserved");
  });

  test("motorista de outra empresa não consegue dirigir nem ver veículo da frota", async () => {
    const {fleet, truckId} = await frotaCadastrada();
    await expect(drive(fleet, "X1", truckId, "ABC1D23", "t-x")).rejects.toBeTruthy();
    const list = await fleet.getDriverVehicles(rq("X1", {}));
    expect(list.vehicles.find((v) => v.id === truckId)).toBeUndefined();
  });

  test("só a empresa atribui veículo (motorista e PF são recusados)", async () => {
    const {fleet, truckId} = await frotaCadastrada();
    await expect(fleet.assignVehicle(rq("D1", {driverId: "D1", vehicleId: truckId}))).rejects.toBeTruthy();
    await expect(fleet.assignVehicle(rq("P1", {driverId: "D1", vehicleId: truckId}))).rejects.toBeTruthy();
    await expect(fleet.assignVehicle(rq(null, {driverId: "D1", vehicleId: truckId}))).rejects.toMatchObject({code: "unauthenticated"});
  });
});

describe("2. rotas, emissão e painel", () => {
  test("viagem diesel: emissão registrada, painel soma e motorista sai da rota", async () => {
    const {db, fleet, truckId} = await frotaCadastrada();
    await fleet.assignVehicle(rq("C1", {driverId: "D1", vehicleId: truckId}));
    const out = await drive(fleet, "D1", truckId, "ABC1D23", "t1");
    expect(out.co2EmittedKg).toBeCloseTo(108, 6);
    expect(out.co2SavedKg).toBe(0);
    expect(db.read("active_trips/D1")).toBeUndefined();
    const trip = db.read(`trips/${out.tripId}`);
    expect(trip).toMatchObject({userId: "D1", companyId: "C1", driverType: "own", distanceKm: 100});

    const cockpit = await fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(cockpit.periods.month.trips).toBe(1);
    expect(cockpit.periods.month.co2Kg).toBeCloseTo(108, 2);
    expect(cockpit.periods.month.offsetKg).toBe(0);
    expect(cockpit.periods.month.netCo2Kg).toBeCloseTo(108, 2);
    expect(cockpit.totals.drivers).toBeGreaterThanOrEqual(2);
  });

  test("terceiro dirige o ônibus elétrico: economiza CO₂ e o crédito vai para a EMPRESA", async () => {
    const {db, fleet, busId} = await frotaCadastrada();
    const out = await drive(fleet, "D2", busId, "EVE1A11", "t2");
    expect(out.co2SavedKg).toBeGreaterThan(0);
    expect(out.creditsEarned).toBeGreaterThan(0);
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 6);
    expect(db.read("wallets/D2").balance).toBe(0);
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({driverType: "third_party", thirdPartyCompany: "TransX", companyId: "C1"});
  });

  test("viagem repetida (retry de rede) não duplica emissão nem crédito", async () => {
    const {db, fleet, busId} = await frotaCadastrada();
    const a = await drive(fleet, "D2", busId, "EVE1A11", "t3");
    const saldo = db.read("wallets/C1").balance;
    const again = await fleet.finalizeTrip(rq("D2", {
      vehicleId: busId, distanceKm: 100, startTime: iso(NOW - 2 * H), endTime: iso(NOW), clientTripId: "t3",
      recognizedPlateText: "EVE1A11", recognizedOdometerStartText: "1000", recognizedOdometerEndText: "1100",
      plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg", odometerEndImageURL: "https://img/o2.jpg",
    }));
    expect(again.duplicate).toBe(true);
    expect(again.tripId).toBe(a.tripId);
    expect(db.read("wallets/C1").balance).toBe(saldo);
  });

  test("placa fotografada diferente da do veículo bloqueia o início", async () => {
    const {fleet, truckId} = await frotaCadastrada();
    await expect(fleet.startTrip(rq("D1", {
      vehicleId: truckId, recognizedPlateText: "ZZZ9Z99", recognizedOdometerStartText: "10",
      plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o.jpg", lat: -23, lng: -46, clientTripId: "x",
    }))).rejects.toMatchObject({code: "failed-precondition"});
  });
});

describe("3. compensação com B2Y Coin", () => {
  test("empresa compensa com as moedas ganhas pela frota elétrica; saldo e painel batem", async () => {
    const {db, fleet, impact, busId} = await frotaCadastrada();
    const out = await drive(fleet, "D2", busId, "EVE1A11", "t4");
    const kg = Math.floor(out.creditsEarned);
    expect(kg).toBeGreaterThan(0);
    const r = await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: kg}));
    expect(r).toEqual({success: true, coinsUsed: kg});
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned - kg, 6);
    const cockpit = await fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(cockpit.periods.month.offsetKg).toBe(kg);
  });

  test("motorista de empresa (próprio ou terceiro) NÃO compensa: recusa e a carteira não muda", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("wallets/D1", {balance: 30, userId: "D1"});
    db.seed("wallets/D2", {balance: 30, userId: "D2"});
    await expect(impact.compensateCo2WithCoins(rq("D1", {co2ToOffset: 20}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(impact.compensateCo2WithCoins(rq("D2", {co2ToOffset: 20}))).rejects.toMatchObject({code: "permission-denied"});
    expect(db.read("wallets/D1").balance).toBe(30);
    expect(db.read("wallets/D2").balance).toBe(30);
    const snap = await db.collection("carbon_offsets").where("userId", "==", "D1").get();
    expect(snap.docs).toHaveLength(0);
  });

  test("a emissão do motorista entra no painel e é o gestor quem compensa", async () => {
    const {db, fleet, impact} = await frotaCadastrada();
    db.seed("wallets/C1", {balance: 50, userId: "C1"});
    await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: 20}));
    const cockpit = await fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(cockpit.periods.month.offsetKg).toBe(20);
  });

  test("saldo insuficiente, valor inválido e visitante são recusados sem mexer na carteira", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("wallets/P1", {balance: 5, userId: "P1"});
    await expect(impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: 6}))).rejects.toMatchObject({code: "failed-precondition"});
    await expect(impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: 0}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: -3}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: "abc"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(impact.compensateCo2WithCoins(rq(null, {co2ToOffset: 1}))).rejects.toMatchObject({code: "unauthenticated"});
    expect(db.read("wallets/P1").balance).toBe(5);
  });

  test("duas compensações seguidas nunca deixam o saldo negativo", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("wallets/P1", {balance: 10, userId: "P1"});
    const results = await Promise.allSettled([
      impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: 8})),
      impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: 8})),
    ]);
    expect(results.filter((x) => x.status === "fulfilled").length).toBe(1);
    expect(db.read("wallets/P1").balance).toBeGreaterThanOrEqual(0);
  });

  test("pessoa física sem empresa compensa normalmente (sem companyId no registro)", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("wallets/P1", {balance: 4, userId: "P1"});
    await impact.compensateCo2WithCoins(rq("P1", {co2ToOffset: 4}));
    const snap = await db.collection("carbon_offsets").where("userId", "==", "P1").get();
    expect(snap.docs).toHaveLength(1);
    expect(snap.docs[0].data().companyId).toBeUndefined();
  });
});

describe("4. Selo Verde", () => {
  const areaOk = (over = {}) => ({
    userId: "C1", companyId: "C1", name: "Reserva TransLog", totalAlertsFound: 0,
    lastCheckedAt: new Date(NOW - DAY), createdAt: new Date(NOW - 120 * DAY), ...over,
  });

  test("sem impacto suficiente: não elegível, mostra quanto falta", async () => {
    const {impact} = await frotaCadastrada();
    const r = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(r).toMatchObject({isEligible: false, totalCo2Kg: 0, meetsCo2Criteria: false, co2ThresholdKg: 10000});
  });

  test("meta de CO₂ batida mas sem área monitorada: ainda não elegível", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("carbon_offsets/o1", {userId: "C1", companyId: "C1", offsetAmountKg: 10000, createdAt: new Date(NOW)});
    const r = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(r).toMatchObject({meetsCo2Criteria: true, hasQualifyingArea: false, isEligible: false});
  });

  test("meta de CO₂ + área limpa há 90+ dias: elegível", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("carbon_offsets/o1", {userId: "C1", companyId: "C1", offsetAmountKg: 10000, createdAt: new Date(NOW)});
    db.seed("forest_areas/a1", areaOk());
    const r = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(r).toMatchObject({isEligible: true, qualifyingAreaName: "Reserva TransLog"});
  });

  test("a mesma regra vale somando CO₂ evitado pelas viagens + compensações dos motoristas", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("trips/t1", {userId: "D2", companyId: "C1", co2SavedKg: 6000, endTime: new Date(NOW)});
    db.seed("carbon_offsets/o1", {userId: "D1", companyId: "C1", offsetAmountKg: 4000, createdAt: new Date(NOW)});
    db.seed("forest_areas/a1", areaOk());
    const r = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(r).toMatchObject({totalCo2Kg: 10000, avoidedKg: 6000, offsetKg: 4000, isEligible: true});
  });

  test("área com alerta de desmatamento ou recente demais não vale", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("carbon_offsets/o1", {userId: "C1", companyId: "C1", offsetAmountKg: 10000, createdAt: new Date(NOW)});
    db.seed("forest_areas/a1", areaOk({totalAlertsFound: 2}));
    db.seed("forest_areas/a2", areaOk({createdAt: new Date(NOW - 30 * DAY)}));
    db.seed("forest_areas/a3", areaOk({lastCheckedAt: null}));
    const r = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(r.hasQualifyingArea).toBe(false);
    expect(r.isEligible).toBe(false);
  });

  test("ninguém consulta o selo de outra empresa (admin pode)", async () => {
    const {impact} = await frotaCadastrada();
    await expect(impact.checkGreenSealEligibility(rq("D1", {companyId: "C1"}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(impact.checkGreenSealEligibility(rq("C2", {companyId: "C1"}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(impact.checkGreenSealEligibility({auth: {uid: "ADM", token: {admin: true}}, data: {companyId: "C1"}})).resolves.toBeTruthy();
    await expect(impact.checkGreenSealEligibility(rq(null, {}))).rejects.toMatchObject({code: "unauthenticated"});
  });
});

describe("5. ranking de empresas", () => {
  test("ordena por impacto, soma viagens + compensações, ignora zeradas e não mistura empresas", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("users/C3", {accountType: "PJ", fullName: "Sem Impacto"});
    db.seed("trips/t1", {userId: "D2", companyId: "C1", co2SavedKg: 300, endTime: new Date(NOW)});
    db.seed("carbon_offsets/o1", {userId: "D1", companyId: "C1", offsetAmountKg: 200, createdAt: new Date(NOW)});
    db.seed("carbon_offsets/o2", {userId: "C1", companyId: "C1", offsetAmountKg: 100, createdAt: new Date(NOW)});
    db.seed("carbon_offsets/o3", {userId: "C2", companyId: "C2", offsetAmountKg: 450, createdAt: new Date(NOW)});
    db.seed("carbon_offsets/o4", {userId: "P1", offsetAmountKg: 99999, createdAt: new Date(NOW)}); // PF solta: fora
    const r = await impact.getCompanyImpactRanking(rq("P1", {}));
    expect(r.ranking.map((c) => [c.companyId, c.totalCo2Kg])).toEqual([["C1", 600], ["C2", 450]]);
    expect(r.ranking[0]).toMatchObject({companyName: "TransLog Transportes", treesEquivalent: Math.floor(600 / 22), hasGreenSeal: false});
  });

  test("selo no ranking é o mesmo critério do selo na tela da empresa", async () => {
    const {db, impact} = await frotaCadastrada();
    db.seed("trips/t1", {userId: "D2", companyId: "C1", co2SavedKg: 6000, endTime: new Date(NOW)});
    db.seed("carbon_offsets/o1", {userId: "D1", companyId: "C1", offsetAmountKg: 4000, createdAt: new Date(NOW)});
    db.seed("forest_areas/a1", {userId: "C1", companyId: "C1", name: "R", totalAlertsFound: 0, lastCheckedAt: new Date(NOW), createdAt: new Date(NOW - 100 * DAY)});
    const seal = await impact.checkGreenSealEligibility(rq("C1", {}));
    const rank = await impact.getCompanyImpactRanking(rq("C1", {}));
    expect(seal.isEligible).toBe(true);
    expect(rank.ranking.find((c) => c.companyId === "C1").hasGreenSeal).toBe(true);
  });

  test("exige login; sem nenhuma empresa devolve lista vazia", async () => {
    const {impact} = await frotaCadastrada();
    await expect(impact.getCompanyImpactRanking(rq(null, {}))).rejects.toMatchObject({code: "unauthenticated"});
    const r = await impact.getCompanyImpactRanking(rq("P1", {}));
    expect(r).toEqual({ranking: []});
  });

  test("jornada inteira: viagens reais -> compensa -> aparece no ranking e no painel", async () => {
    const {db, fleet, impact, truckId, busId} = await frotaCadastrada();
    await fleet.assignVehicle(rq("C1", {driverId: "D1", vehicleId: truckId}));
    await drive(fleet, "D1", truckId, "ABC1D23", "j1");
    const bus = await drive(fleet, "D2", busId, "EVE1A11", "j2");
    const kg = Math.floor(bus.creditsEarned);
    await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: kg}));
    const rank = await impact.getCompanyImpactRanking(rq("C1", {}));
    const me = rank.ranking.find((c) => c.companyId === "C1");
    expect(me.totalCo2Kg).toBeCloseTo(bus.co2SavedKg + kg, 4);
    const cockpit = await fleet.getFleetCockpit(rq("C1", {range: "month"}));
    expect(cockpit.periods.month.trips).toBe(2);
    expect(cockpit.periods.month.offsetKg).toBe(kg);
    expect(db.read("wallets/C1").balance).toBeGreaterThanOrEqual(0);
  });
});
