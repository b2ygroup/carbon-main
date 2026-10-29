"use strict";

// Aprovação de viagens: motorista de empresa finaliza -> viagem fica
// "aguardando" -> o gestor confere placa, hodômetro e itinerário -> só então
// entra nos indicadores, na compensação, no selo, no ranking e gera crédito.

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

describe("regras puras", () => {
  test("viagem antiga, sem o campo, vale como aprovada; valores estranhos também", () => {
    expect(core.approvalOf({})).toBe("approved");
    expect(core.approvalOf({approvalStatus: "pending"})).toBe("pending");
    expect(core.approvalOf({approvalStatus: "rejected"})).toBe("rejected");
    expect(core.approvalOf({approvalStatus: "xyz"})).toBe("approved");
    expect(core.isApproved(null)).toBe(true);
  });

  test("precisa de aprovação só quem é motorista de uma empresa", () => {
    expect(core.requiresApproval("D1", "C1")).toBe(true);
    expect(core.requiresApproval("C1", "C1")).toBe(false);
    expect(core.requiresApproval("P1", null)).toBe(false);
  });

  test("atenção: alerta ou falta de foto, exceto no piloto", () => {
    const full = {plateImageURL: "a", odometerStartImageURL: "b", odometerEndImageURL: "c"};
    expect(core.tripNeedsAttention(full)).toBe(false);
    expect(core.tripNeedsAttention({...full, flaggedForReview: true})).toBe(true);
    expect(core.tripNeedsAttention({...full, odometerEndImageURL: null})).toBe(true);
    expect(core.tripNeedsAttention({pilotMode: true})).toBe(false);
    expect(core.tripNeedsAttention({pilotMode: true, flaggedForReview: true})).toBe(true);
  });
});

describe("finalizeTrip", () => {
  test("motorista de empresa: viagem nasce aguardando, sem crédito e sem entrar no painel", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    expect(out.approvalStatus).toBe("pending");
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({
      approvalStatus: "pending", creditsGranted: false, creditRecipientId: "C1", companyId: "C1",
    });
    expect(db.read("wallets/C1").balance).toBe(0);
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(0);
    expect(c.periods.month.co2SavedKg).toBe(0);
    expect(c.pending).toMatchObject({trips: 1});
    expect(c.pending.co2SavedKg).toBeGreaterThan(0);
    expect(c.byDriver.find((d) => d.userId === "D2").pending).toBe(1);
  });

  test("o gestor dirigindo a própria frota é aprovado na hora e credita", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("C1", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    expect(out.approvalStatus).toBe("approved");
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({approvalStatus: "approved", reviewedBy: "auto", creditsGranted: true});
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 8);
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(1);
    expect(c.pending.trips).toBe(0);
  });

  test("pessoa física sem empresa não passa por aprovação", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("P1", payload({vehicleId: "vPF", recognizedPlateText: "PFP1F11"})));
    expect(out.approvalStatus).toBe("approved");
    expect(db.read("wallets/P1").balance).toBeCloseTo(out.creditsEarned, 8);
  });

  test("reenvio da mesma viagem devolve o status e não duplica", async () => {
    const {fleet} = setup();
    const p = payload();
    const a = await fleet.finalizeTrip(rq("D1", p));
    const b = await fleet.finalizeTrip(rq("D1", p));
    expect(b.duplicate).toBe(true);
    expect(b.approvalStatus).toBe("pending");
    expect(b.tripId).toBe(a.tripId);
  });
});

describe("reviewTrip", () => {
  test("aprovar: entra nos indicadores, credita a empresa uma única vez e deixa auditoria", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    const r = await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
    expect(r).toEqual({ok: true, status: "approved", changed: true});
    const again = await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
    expect(again.changed).toBe(false);
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 8);
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({approvalStatus: "approved", reviewedBy: "C1", creditsGranted: true});
    const audit = [...db.docs.entries()].filter(([p]) => p.startsWith("fleet_audit/")).map(([, v]) => v);
    expect(audit.filter((a) => a.type === "trip_approved")).toHaveLength(1);
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(1);
    expect(c.pending.trips).toBe(0);
  });

  test("aprovar viagem a diesel: soma a emissão aos indicadores", async () => {
    const {fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve", note: "Placa e hodômetro conferidos"}));
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.co2Kg).toBeCloseTo(out.co2EmittedKg, 4);
    expect(c.periods.month.km).toBe(100);
  });

  test("recusar exige motivo, não entra no painel e não credita", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    expect(await code(fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject"})))).toBe("invalid-argument");
    expect(await code(fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "  "})))).toBe("invalid-argument");
    const r = await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "Hodômetro ilegível"}));
    expect(r.status).toBe("rejected");
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({approvalStatus: "rejected", reviewNote: "Hodômetro ilegível"});
    expect(db.read("wallets/C1").balance).toBe(0);
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(0);
    expect(c.pending.trips).toBe(0);
    expect(c.rejectedMonth).toBe(1);
  });

  test("recusada pode ser aprovada depois (gestor reconsidera); aprovada não volta atrás", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "Foto escura"}));
    const ok = await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
    expect(ok.status).toBe("approved");
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 8);
    expect(await code(fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "Mudei de ideia"})))).toBe("failed-precondition");
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 8);
  });

  test("segurança: só a empresa dona decide; visitante, motorista e outra empresa são barrados", async () => {
    const {fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D1", payload()));
    expect(await code(fleet.reviewTrip(rq(null, {tripId: out.tripId, decision: "approve"})))).toBe("unauthenticated");
    expect(await code(fleet.reviewTrip(rq("D1", {tripId: out.tripId, decision: "approve"})))).toBe("permission-denied");
    expect(await code(fleet.reviewTrip(rq("P1", {tripId: out.tripId, decision: "approve"})))).toBe("permission-denied");
    expect(await code(fleet.reviewTrip(rq("C2", {tripId: out.tripId, decision: "approve"})))).toBe("permission-denied");
    expect(await code(fleet.reviewTrip(rq("C1", {tripId: "naoExiste", decision: "approve"})))).toBe("not-found");
    expect(await code(fleet.reviewTrip(rq("C1", {decision: "approve"})))).toBe("invalid-argument");
    expect(await code(fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "talvez"})))).toBe("invalid-argument");
  });

  test("viagem antiga (sem status) segue aprovada e aprovar de novo não credita", async () => {
    const {db, fleet} = setup();
    db.seed("trips/old", {userId: "D1", companyId: "C1", vehicleId: "vE", distanceKm: 50, co2SavedKg: 10, creditsEarned: 5,
      endTime: new Date(NOW - H), startTime: new Date(NOW - 2 * H)});
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(1);
    const r = await fleet.reviewTrip(rq("C1", {tripId: "old", decision: "approve"}));
    expect(r.changed).toBe(false);
    expect(db.read("wallets/C1").balance).toBe(0);
  });
});

describe("reviewTripsBulk", () => {
  test("aprova as limpas e deixa de fora as com alerta ou sem foto", async () => {
    const {db, fleet} = setup();
    const ok1 = await fleet.finalizeTrip(rq("D1", payload()));
    const ok2 = await fleet.finalizeTrip(rq("D2", payload()));
    const bad = await fleet.finalizeTrip(rq("D1", payload({distanceKm: 100, recognizedOdometerEndText: "99999"})));
    const noPhoto = await fleet.finalizeTrip(rq("D1", payload({odometerEndImageURL: null})));
    expect(db.read(`trips/${bad.tripId}`).flaggedForReview).toBe(true);
    const ids = [ok1.tripId, ok2.tripId, bad.tripId, noPhoto.tripId, "fantasma"];
    const r = await fleet.reviewTripsBulk(rq("C1", {tripIds: ids}));
    expect(r.approved).toBe(2);
    expect(r.skipped.map((s) => s.reason).sort()).toEqual(["needs_attention", "needs_attention"]);
    expect(r.failed).toEqual([{id: "fantasma", reason: "not_found"}]);
    expect(db.read(`trips/${bad.tripId}`).approvalStatus).toBe("pending");
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(2);
    expect(c.pending).toMatchObject({trips: 2, needAttention: 2});
  });

  test("não aprova viagem de outra empresa; valida lista vazia e excesso", async () => {
    const {fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D1", payload()));
    const r = await fleet.reviewTripsBulk(rq("C2", {tripIds: [out.tripId]}));
    expect(r.approved).toBe(0);
    expect(r.failed).toHaveLength(1);
    expect(await code(fleet.reviewTripsBulk(rq("C1", {tripIds: []})))).toBe("invalid-argument");
    expect(await code(fleet.reviewTripsBulk(rq("C1", {tripIds: Array.from({length: 101}, (_, i) => `t${i}`)})))).toBe("invalid-argument");
    expect(await code(fleet.reviewTripsBulk(rq("D1", {tripIds: [out.tripId]})))).toBe("permission-denied");
  });

  test("lote repetido não credita duas vezes", async () => {
    const {db, fleet} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11"})));
    await fleet.reviewTripsBulk(rq("C1", {tripIds: [out.tripId]}));
    const r2 = await fleet.reviewTripsBulk(rq("C1", {tripIds: [out.tripId]}));
    expect(r2.approved).toBe(0);
    expect(r2.skipped).toEqual([{id: out.tripId, reason: "not_pending"}]);
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 8);
  });
});

describe("lista de viagens com status", () => {
  test("filtra por status; 'aguardando' ignora o período e traz os campos de revisão", async () => {
    const {fleet} = setup();
    const a = await fleet.finalizeTrip(rq("D1", payload()));
    const b = await fleet.finalizeTrip(rq("D1", payload()));
    await fleet.reviewTrip(rq("C1", {tripId: b.tripId, decision: "approve"}));
    const all = await fleet.getFleetTrips(rq("C1", {range: "month"}));
    expect(all.total).toBe(2);
    const pend = await fleet.getFleetTrips(rq("C1", {status: "pending", range: "day"}));
    expect(pend.trips.map((t) => t.id)).toEqual([a.tripId]);
    expect(pend.trips[0]).toMatchObject({approvalStatus: "pending", needsAttention: false, plate: "ABC1D23"});
    const appr = await fleet.getFleetTrips(rq("C1", {status: "approved"}));
    expect(appr.trips.map((t) => t.id)).toEqual([b.tripId]);
    expect(appr.trips[0].reviewedBy).toBe("C1");
  });

  test("pendente antiga (de meses atrás) continua na fila", async () => {
    const {db, fleet} = setup();
    db.seed("trips/velha", {userId: "D1", companyId: "C1", vehicleId: "vD", licensePlate: "ABC1D23", distanceKm: 10,
      approvalStatus: "pending", endTime: new Date(NOW - 90 * 24 * H), startTime: new Date(NOW - 90 * 24 * H - H)});
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.pending.trips).toBe(1);
    expect(c.pending.oldestMs).toBe(NOW - 90 * 24 * H);
    const l = await fleet.getFleetTrips(rq("C1", {status: "pending"}));
    expect(l.total).toBe(1);
  });
});

describe("compensação, selo e ranking só com viagem aprovada", () => {
  test("ranking e selo ignoram pendentes e recusadas; sobem quando o gestor aprova", async () => {
    const {fleet, impact} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11", distanceKm: 400})));
    expect(out.co2SavedKg).toBeGreaterThan(0);
    let rank = await impact.getCompanyImpactRanking(rq("P1", {}));
    expect(rank.ranking).toEqual([]);
    let seal = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(seal.avoidedKg).toBe(0);

    await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "approve"}));
    rank = await impact.getCompanyImpactRanking(rq("P1", {}));
    expect(rank.ranking[0]).toMatchObject({companyId: "C1"});
    expect(rank.ranking[0].totalCo2Kg).toBeCloseTo(out.co2SavedKg, 4);
    seal = await impact.checkGreenSealEligibility(rq("C1", {}));
    expect(seal.avoidedKg).toBeCloseTo(out.co2SavedKg, 4);
  });

  test("viagem recusada nunca chega ao ranking", async () => {
    const {fleet, impact} = setup();
    const out = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11", distanceKm: 400})));
    await fleet.reviewTrip(rq("C1", {tripId: out.tripId, decision: "reject", note: "Fora do roteiro"}));
    const rank = await impact.getCompanyImpactRanking(rq("P1", {}));
    expect(rank.ranking).toEqual([]);
  });

  test("a empresa compensa a emissão aprovada com as moedas creditadas na aprovação", async () => {
    const {db, fleet, impact} = setup();
    const ev = await fleet.finalizeTrip(rq("D2", payload({vehicleId: "vE", recognizedPlateText: "EVE1A11", distanceKm: 800})));
    const diesel = await fleet.finalizeTrip(rq("D1", payload()));
    expect(db.read("wallets/C1").balance).toBe(0);
    await fleet.reviewTrip(rq("C1", {tripId: ev.tripId, decision: "approve"}));
    await fleet.reviewTrip(rq("C1", {tripId: diesel.tripId, decision: "approve"}));
    const saldo = db.read("wallets/C1").balance;
    expect(saldo).toBeGreaterThan(0);
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.co2Kg).toBeCloseTo(diesel.co2EmittedKg, 4);
    const kg = Math.min(c.periods.month.co2Kg, 10);
    const r = await impact.compensateCo2WithCoins(rq("C1", {co2ToOffset: kg}));
    expect(r.success).toBe(true);
    expect(db.read("wallets/C1").balance).toBeLessThan(saldo);
    const after = await fleet.getFleetCockpit(rq("C1", {}));
    expect(after.periods.month.offsetKg).toBeCloseTo(kg, 4);
  });
});

describe("saveManualTrip (calculadora de rota)", () => {
  test("PF grava a viagem calculada: aprovada, sem moedas, com emissão recalculada no servidor", async () => {
    const {db, fleet} = setup();
    const out = await fleet.saveManualTrip(rq("P1", {vehicleId: "vPF", distanceKm: 50, origin: "SP", destination: "Campinas"}));
    expect(out).toMatchObject({ok: true, creditsEarned: 0, approvalStatus: "approved"});
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({calculationMethod: "manual_route", creditsEarned: 0, userId: "P1", distanceKm: 50});
    expect(db.read("wallets/P1").balance).toBe(0);
  });

  test("motorista de empresa: fica aguardando aprovação e não entra no painel", async () => {
    const {db, fleet} = setup();
    const out = await fleet.saveManualTrip(rq("D1", {vehicleId: "vD", distanceKm: 120, origin: "A", destination: "B"}));
    expect(out.approvalStatus).toBe("pending");
    expect(out.co2EmittedKg).toBeGreaterThan(0);
    expect(db.read(`trips/${out.tripId}`)).toMatchObject({companyId: "C1", approvalStatus: "pending"});
    const c = await fleet.getFleetCockpit(rq("C1", {}));
    expect(c.periods.month.trips).toBe(0);
    expect(c.pending.trips).toBe(1);
  });

  test("validações e permissões", async () => {
    const {fleet} = setup();
    expect(await code(fleet.saveManualTrip(rq(null, {vehicleId: "vD", distanceKm: 5})))).toBe("unauthenticated");
    expect(await code(fleet.saveManualTrip(rq("D1", {distanceKm: 5})))).toBe("invalid-argument");
    expect(await code(fleet.saveManualTrip(rq("D1", {vehicleId: "vD", distanceKm: 0})))).toBe("invalid-argument");
    expect(await code(fleet.saveManualTrip(rq("D1", {vehicleId: "vD", distanceKm: 3001})))).toBe("invalid-argument");
    expect(await code(fleet.saveManualTrip(rq("P1", {vehicleId: "vD", distanceKm: 10})))).toBe("permission-denied");
    expect(await code(fleet.saveManualTrip(rq("D1", {vehicleId: "naoExiste", distanceKm: 10})))).toBe("not-found");
  });
});
