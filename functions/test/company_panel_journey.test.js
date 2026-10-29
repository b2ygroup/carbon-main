"use strict";

// Jornada do painel da empresa: o que o motorista gera só aparece como "a compensar"
// depois que o gestor aprova; o saldo em aberto atravessa os meses; a fila de
// "para revisar" mostra só o que ainda espera conferência.

const {FakeDB} = require("./fake_firestore");
const core = require("../fleet_core");
const {createFleetHandlers} = require("../fleet");
const {createVehicleHandlers} = require("../vehicles");
const {createImpactHandlers} = require("../company_impact");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 20, 15, 0, 0);
const H = 3600000;
const clock = {t: NOW};

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  const log = {warn: jest.fn(), error: jest.fn(), info: jest.fn()};
  const deps = {db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => clock.t};
  const fleet = createFleetHandlers(deps);
  const veh = createVehicleHandlers(deps);
  const impact = createImpactHandlers(deps);
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra Empresa"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João Próprio", driverType: "own"});
  db.seed("users/D2", {accountType: "PF", companyId: "C1", fullName: "Marcos Terceiro", driverType: "third_party", thirdPartyCompany: "TransX"});
  db.seed("users/P1", {accountType: "PF", fullName: "Pessoa Física"});
  db.seed("vehicles/vD", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel"});
  db.seed("vehicles/vE", {userId: "C1", companyId: "C1", licensePlate: "EVE1A11", type: "busElectric"});
  db.seed("vehicles/vPil", {userId: "C1", companyId: "C1", licensePlate: "JHA5665", type: "heavyTruckDiesel"});
  db.seed("vehicles/vPF", {userId: "P1", licensePlate: "PFP1F11", type: "carElectricCompact"});
  for (const id of ["C1", "C2", "D1", "D2", "P1"]) db.seed(`wallets/${id}`, {balance: 0, userId: id});
  return {db, fleet, veh, impact, log};
}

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

let seq = 0;
function payload(over = {}) {
  seq++;
  return {
    vehicleId: "vD", distanceKm: 100, startTime: iso(NOW - H - 5 * 60000 + seq * 1000), endTime: iso(NOW - 5 * 60000 + seq * 1000),
    origin: "São Paulo", destination: "Campinas",
    plateImageURL: "https://img/p.jpg", odometerStartImageURL: "https://img/o1.jpg", odometerEndImageURL: "https://img/o2.jpg",
    recognizedPlateText: "ABC1D23",
    recognizedOdometerStartText: String(1000 * seq), recognizedOdometerEndText: String(1000 * seq + 100),
    routePoints: [[-23.55, -46.63], [-23.2, -46.9], [-22.9, -47.06]],
    startLat: -23.55, startLng: -46.63, endLat: -22.9, endLng: -47.06, clientTripId: `k${seq}`,
    ...over,
  };
}


const DAY = 24 * H;

describe("painel da empresa: a compensar e para revisar", () => {
  test("pendente não gera 'a compensar'; aprovado gera, e a fila de revisão esvazia", async () => {
    const {fleet} = setup();
    const d1 = await fleet.finalizeTrip(rq("D1", payload()));
    const d2 = await fleet.finalizeTrip(rq("D1", payload()));
    let c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.balance).toMatchObject({trips: 0, co2Kg: 0, toOffsetKg: 0});
    expect(c.pending.trips).toBe(2);

    await fleet.reviewTrip(rq("C1", {tripId: d1.tripId, decision: "approve"}));
    c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.balance.trips).toBe(1);
    expect(c.balance.co2Kg).toBeCloseTo(d1.co2EmittedKg, 4);
    expect(c.balance.toOffsetKg).toBeCloseTo(d1.co2EmittedKg, 2);
    expect(c.pending.trips).toBe(1);

    await fleet.reviewTrip(rq("C1", {tripId: d2.tripId, decision: "approve"}));
    c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.pending).toMatchObject({trips: 0, needAttention: 0});
    expect(c.balance.toOffsetKg).toBeCloseTo(d1.co2EmittedKg + d2.co2EmittedKg, 2);
  });

  test("compensar abate o saldo em aberto; o gestor soma motoristas e as próprias viagens", async () => {
    const {db, fleet, impact} = setup();
    const own = await fleet.finalizeTrip(rq("C1", payload()));
    const drv = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: drv.tripId, decision: "approve"}));
    let c = await fleet.getFleetCockpit(rq("C1", {}));
    const total = own.co2EmittedKg + drv.co2EmittedKg;
    expect(c.balance.trips).toBe(2);
    expect(c.balance.toOffsetKg).toBeCloseTo(total, 2);

    db.seed("wallets/C1", {balance: 1000, userId: "C1"});
    await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: 40}));
    c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.balance.offsetKg).toBeCloseTo(40, 2);
    expect(c.balance.toOffsetKg).toBeCloseTo(total - 40, 2);

    await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: total - 40}));
    c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.balance.toOffsetKg).toBe(0);
  });

  test("o saldo em aberto atravessa a virada do mês, e o período mostra só o mês corrente", async () => {
    const {fleet} = setup();
    const t = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: t.tripId, decision: "approve"}));
    clock.t = NOW + 45 * DAY;
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.co2Kg).toBe(0);
    expect(c.balance.toOffsetKg).toBeCloseTo(t.co2EmittedKg, 2);
    const all = await fleet.getFleetTrips(rq("C1", {range: "all", status: "approved"}));
    expect(all.total).toBe(1);
    const month = await fleet.getFleetTrips(rq("C1", {range: "month", status: "approved"}));
    expect(month.total).toBe(0);
  });

  test("viagem aprovada com alerta não volta para 'revisar'", async () => {
    const {db, fleet} = setup();
    const t = await fleet.finalizeTrip(rq("D1", payload()));
    db.seed(`trips/${t.tripId}`, {...db.read(`trips/${t.tripId}`), flaggedForReview: true, flagReason: "Hodômetro diferente do GPS"});
    let pend = await fleet.getFleetTrips(rq("C1", {status: "pending"}));
    expect(pend.trips[0]).toMatchObject({needsAttention: true, flagged: true});
    let c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.pending.needAttention).toBe(1);

    await fleet.reviewTrip(rq("C1", {tripId: t.tripId, decision: "approve"}));
    const done = await fleet.getFleetTrips(rq("C1", {status: "approved"}));
    expect(done.trips[0]).toMatchObject({approvalStatus: "approved", needsAttention: false});
    pend = await fleet.getFleetTrips(rq("C1", {status: "pending"}));
    expect(pend.total).toBe(0);
    c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.pending).toMatchObject({trips: 0, needAttention: 0});
    expect(c.balance.trips).toBe(1);
  });

  test("viagem recusada não entra no saldo nem na fila", async () => {
    const {fleet} = setup();
    const t = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: t.tripId, decision: "reject", note: "Placa não confere"}));
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.balance).toMatchObject({trips: 0, toOffsetKg: 0});
    expect(c.pending.trips).toBe(0);
    expect(c.rejectedMonth).toBe(1);
  });

  test("segurança: o motorista não compensa; outra empresa não vê o saldo", async () => {
    const {db, fleet, impact} = setup();
    const t = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: t.tripId, decision: "approve"}));
    db.seed("wallets/D1", {balance: 500, userId: "D1"});
    expect(await code(impact.compensateCo2WithCoins(rq("D1", {co2ToOffset: 5})))).toBe("permission-denied");
    const other = await fleet.getFleetCockpit(rq("C2", {}));
    expect(other.balance).toMatchObject({trips: 0, co2Kg: 0, toOffsetKg: 0});
  });
});
