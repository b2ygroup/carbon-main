"use strict";

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {calculateTripEmissions} = require("../emissions");

const NOW = Date.UTC(2026, 9, 19, 18, 0, 0); // seg 19/10/2026 15:00 BRT
const H = 3600000;
const clock = {t: NOW};

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  const log = {warn: jest.fn(), error: jest.fn(), info: jest.fn()};
  const h = createFleetHandlers({
    db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => clock.t,
  });
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes", email: "gestor@translog.com"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra Empresa"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João Próprio", driverType: "own", email: "joao@x.com"});
  db.seed("users/D2", {accountType: "PF", companyId: "C1", fullName: "Marcos Terceiro", driverType: "third_party", thirdPartyCompany: "TransX"});
  db.seed("users/D3", {accountType: "PF", companyId: "C1", fullName: "Desativado", driverActive: false});
  db.seed("users/X1", {accountType: "PF", companyId: "C2", fullName: "Motorista de Outra"});
  db.seed("users/P1", {accountType: "PF", fullName: "Pessoa Física"});
  db.seed("vehicle_models/m_truck", {make: "Volvo", model: "FH 540", type: "heavyTruckDiesel"});
  db.seed("vehicles/vF", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", modelId: "m_truck", make: "Volvo", model: "FH 540", type: "heavyTruckDiesel"});
  db.seed("vehicles/vF2", {userId: "C1", companyId: "C1", licensePlate: "FFF2F22", modelId: "m_truck", type: "heavyTruckDiesel"});
  db.seed("vehicles/vP", {userId: "D1", companyId: "C1", licensePlate: "XYZ9K88", modelId: "m_truck"}); // sem type: vem do catálogo
  db.seed("vehicles/vE", {userId: "C1", companyId: "C1", licensePlate: "EVV1A11", type: "busElectric", nickname: "Ônibus elétrico"});
  db.seed("vehicles/vU", {userId: "C1", companyId: "C1", licensePlate: "UNK1U11", type: "tipoInexistente"});
  db.seed("wallets/C1", {balance: 0, userId: "C1"});
  db.seed("wallets/D1", {balance: 0, userId: "D1"});
  db.seed("wallets/D2", {balance: 0, userId: "D2"});
  return {db, h, log};
}

const req = (uid, data) => ({auth: uid ? {uid} : null, data});
const iso = (ms) => new Date(ms).toISOString();
const route = (n = 30) => Array.from({length: n}, (_, i) => [-23.55 + i * 0.001, -46.63 + i * 0.001]);

function startPayload(over = {}) {
  return {
    vehicleId: "vF", recognizedPlateText: "ABC-1D23", recognizedOdometerStartText: "1000",
    plateImageURL: "https://img/plate.jpg", odometerStartImageURL: "https://img/odo1.jpg",
    origin: "São Paulo", lat: -23.55, lng: -46.63, clientTripId: "trip-1", ...over,
  };
}
function finishPayload(over = {}) {
  return {
    vehicleId: "vF", distanceKm: 100, startTime: iso(NOW - 2 * H), endTime: iso(NOW),
    origin: "São Paulo", destination: "Campinas",
    plateImageURL: "https://img/plate.jpg", odometerStartImageURL: "https://img/odo1.jpg", odometerEndImageURL: "https://img/odo2.jpg",
    recognizedPlateText: "ABC1D23", recognizedOdometerStartText: "1000", recognizedOdometerEndText: "1100",
    routePoints: route(), startLat: -23.55, startLng: -46.63, endLat: -22.9, endLng: -47.06, clientTripId: "trip-1", ...over,
  };
}
const code = async (p) => {
  try {
    await p;
    return null;
  } catch (e) {
    return e.code;
  }
};

describe("acesso: sem bloqueio para próprio ou terceiro", () => {
  test("motorista TERCEIRO inicia e finaliza viagem em veículo da empresa", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D2", startPayload()));
    const active = db.read("active_trips/D2");
    expect(active).toMatchObject({
      userId: "D2", companyId: "C1", driverType: "third_party", thirdPartyCompany: "TransX",
      licensePlate: "ABC1D23", vehicleName: "Volvo FH 540", status: "in_progress", origin: "São Paulo",
    });
    expect(active.plateImageURL).toBe("https://img/plate.jpg");
    const out = await h.finalizeTrip(req("D2", finishPayload()));
    expect(out.co2EmittedKg).toBeCloseTo(108, 6);
    const trip = db.read(`trips/${out.tripId}`);
    expect(trip).toMatchObject({
      userId: "D2", companyId: "C1", driverType: "third_party", driverName: "Marcos Terceiro",
      licensePlate: "ABC1D23", odometerKm: 100, flaggedForReview: false,
    });
    expect(db.read("active_trips/D2")).toBeUndefined();
  });

  test("motorista PRÓPRIO usa veículo da empresa e o próprio veículo", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D1", startPayload()));
    await h.finalizeTrip(req("D1", finishPayload()));
    await h.startTrip(req("D1", startPayload({vehicleId: "vP", recognizedPlateText: "XYZ9K88", clientTripId: "trip-2"})));
    const out = await h.finalizeTrip(req("D1", finishPayload({vehicleId: "vP", recognizedPlateText: "XYZ9K88", clientTripId: "trip-2"})));
    const trip = db.read(`trips/${out.tripId}`);
    expect(trip.vehicleType).toBe("heavyTruckDiesel"); // resolvido pelo catálogo
    expect(trip.companyId).toBe("C1");
  });

  test("a própria empresa (gestor) também pode dirigir", async () => {
    const {db, h} = setup();
    await h.startTrip(req("C1", startPayload({vehicleId: "vF2", recognizedPlateText: "FFF2F22"})));
    const out = await h.finalizeTrip(req("C1", finishPayload({vehicleId: "vF2", recognizedPlateText: "FFF2F22"})));
    expect(db.read(`trips/${out.tripId}`).companyId).toBe("C1");
  });

  test("veículo particular de um motorista NÃO é liberado para outro motorista", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req("D2", startPayload({vehicleId: "vP", recognizedPlateText: "XYZ9K88"}))))).toBe("permission-denied");
    expect(await code(h.finalizeTrip(req("D2", finishPayload({vehicleId: "vP", recognizedPlateText: "XYZ9K88"}))))).toBe("permission-denied");
  });

  test("motorista de outra empresa e pessoa física não usam veículo da empresa", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req("X1", startPayload())))).toBe("permission-denied");
    expect(await code(h.startTrip(req("P1", startPayload())))).toBe("permission-denied");
    expect(await code(h.finalizeTrip(req("X1", finishPayload())))).toBe("permission-denied");
  });

  test("motorista desativado pela empresa é barrado", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req("D3", startPayload())))).toBe("permission-denied");
    expect(await code(h.finalizeTrip(req("D3", finishPayload())))).toBe("permission-denied");
  });

  test("sem login", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req(null, startPayload())))).toBe("unauthenticated");
    expect(await code(h.finalizeTrip(req(null, finishPayload())))).toBe("unauthenticated");
    expect(await code(h.pingTrip(req(null, {})))).toBe("unauthenticated");
    expect(await code(h.getFleetCockpit(req(null, {})))).toBe("unauthenticated");
  });

  test("veículo inexistente e sem id", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req("D1", startPayload({vehicleId: "nao-existe"}))))).toBe("not-found");
    expect(await code(h.startTrip(req("D1", startPayload({vehicleId: undefined}))))).toBe("invalid-argument");
  });
});

describe("placa e veículo em uso", () => {
  test("placa fotografada diferente da cadastrada", async () => {
    const {h} = setup();
    expect(await code(h.startTrip(req("D1", startPayload({recognizedPlateText: "ZZZ9Z99"}))))).toBe("failed-precondition");
    expect(await code(h.finalizeTrip(req("D1", finishPayload({recognizedPlateText: "ZZZ9Z99"}))))).toBe("failed-precondition");
    expect(await code(h.startTrip(req("D1", startPayload({recognizedPlateText: ""}))))).toBe("failed-precondition");
  });

  test("veículo já em viagem com outro motorista bloqueia com o nome dele", async () => {
    const {h} = setup();
    await h.startTrip(req("D1", startPayload()));
    await expect(h.startTrip(req("D2", startPayload({clientTripId: "x"})))).rejects.toMatchObject({
      code: "failed-precondition", message: expect.stringContaining("João Próprio"),
    });
  });

  test("viagem esquecida há mais de 12h não trava o veículo", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D1", startPayload()));
    clock.t = NOW + 13 * H;
    await h.startTrip(req("D2", startPayload({clientTripId: "x"})));
    expect(db.read("active_trips/D2")).toBeDefined();
  });

  test("o mesmo motorista pode reiniciar a própria viagem (substitui)", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D1", startPayload()));
    await h.startTrip(req("D1", startPayload({vehicleId: "vF2", recognizedPlateText: "FFF2F22"})));
    expect(db.read("active_trips/D1").vehicleId).toBe("vF2");
  });
});

describe("ping e cancelamento", () => {
  test("ping atualiza posição, distância e horário", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D2", startPayload()));
    clock.t = NOW + 60000;
    expect(await h.pingTrip(req("D2", {lat: -23.2, lng: -46.9, distanceKm: 33.337}))).toEqual({ok: true, active: true});
    const a = db.read("active_trips/D2");
    expect(a.lastLat).toBe(-23.2);
    expect(a.distanceKm).toBe(33.34);
    expect(a.lastPingAt.getTime()).toBe(NOW + 60000);
  });
  test("ping com coordenada inválida mantém a anterior; sem viagem ativa não quebra", async () => {
    const {db, h} = setup();
    expect(await h.pingTrip(req("D2", {lat: 1, lng: 1}))).toEqual({ok: false, active: false});
    await h.startTrip(req("D2", startPayload()));
    await h.pingTrip(req("D2", {lat: 999, lng: 1, distanceKm: -5}));
    const a = db.read("active_trips/D2");
    expect(a.lastLat).toBe(-23.55);
    expect(a.distanceKm).toBe(0);
  });
  test("motorista cancela a própria viagem e fica auditado", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D2", startPayload()));
    expect(await h.cancelTrip(req("D2", {}))).toEqual({ok: true, existed: true});
    expect(db.read("active_trips/D2")).toBeUndefined();
    const audit = [...db.docs.entries()].filter(([p]) => p.startsWith("fleet_audit/"));
    expect(audit.length).toBe(1);
    expect(audit[0][1]).toMatchObject({type: "trip_cancelled", by: "D2", driverId: "D2", companyId: "C1"});
  });
  test("gestor encerra viagem travada do motorista; outra empresa e outro motorista não", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D2", startPayload()));
    expect(await code(h.cancelTrip(req("C2", {driverId: "D2"})))).toBe("permission-denied");
    expect(await code(h.cancelTrip(req("D1", {driverId: "D2"})))).toBe("permission-denied");
    expect(db.read("active_trips/D2")).toBeDefined();
    await h.cancelTrip(req("C1", {driverId: "D2", reason: "Celular sem bateria"}));
    expect(db.read("active_trips/D2")).toBeUndefined();
  });
  test("cancelar sem viagem ativa é inofensivo", async () => {
    const {h} = setup();
    expect(await h.cancelTrip(req("D2", {}))).toEqual({ok: true, existed: false});
  });
});

describe("finalizeTrip: dados, alertas e créditos", () => {
  test("grava rota (sem arrays aninhados), coordenadas, hodômetro, fotos e horários", async () => {
    const {db, h} = setup();
    const out = await h.finalizeTrip(req("D1", finishPayload({routePoints: route(1000)})));
    const t = db.read(`trips/${out.tripId}`);
    expect(t.routePoints.length).toBe(250);
    expect(t.routePoints[0]).toEqual({lat: -23.55, lng: -46.63});
    expect(t).toMatchObject({
      origin: "São Paulo", destination: "Campinas", startLat: -23.55, endLat: -22.9, durationMinutes: 120,
      plateImageURL: "https://img/plate.jpg", odometerStartImageURL: "https://img/odo1.jpg", odometerEndImageURL: "https://img/odo2.jpg",
      recognizedOdometerStart: "1000", recognizedOdometerEnd: "1100", odometerStartKm: 1000, odometerEndKm: 1100, odometerKm: 100,
      calculationMethod: "gps_server_verified",
    });
    expect(t.startTime.getTime()).toBe(NOW - 2 * H);
    expect(t.createdAt.getTime()).toBe(NOW);
  });

  test("distância inválida ou implausível", async () => {
    const {h} = setup();
    expect(await code(h.finalizeTrip(req("D1", finishPayload({distanceKm: 0}))))).toBe("invalid-argument");
    expect(await code(h.finalizeTrip(req("D1", finishPayload({distanceKm: 0.005}))))).toBe("invalid-argument");
    expect(await code(h.finalizeTrip(req("D1", finishPayload({distanceKm: 3001}))))).toBe("invalid-argument");
    expect(await code(h.finalizeTrip(req("D1", finishPayload({distanceKm: "abc"}))))).toBe("invalid-argument");
  });

  test("tipo de veículo sem fator é recusado em vez de gravar CO2 zero", async () => {
    const {h} = setup();
    expect(await code(h.finalizeTrip(req("C1", finishPayload({vehicleId: "vU", recognizedPlateText: "UNK1U11"}))))).toBe("failed-precondition");
  });

  test("alerta: hodômetro final menor, GPS divergente e relógio errado", async () => {
    const {db, h} = setup();
    let out = await h.finalizeTrip(req("D1", finishPayload({recognizedOdometerEndText: "1000", clientTripId: "a"})));
    expect(db.read(`trips/${out.tripId}`).flagReason).toMatch(/não é maior/);
    out = await h.finalizeTrip(req("D1", finishPayload({distanceKm: 40, recognizedOdometerStartText: "1100", recognizedOdometerEndText: "1200", clientTripId: "b"})));
    expect(db.read(`trips/${out.tripId}`).flagReason).toMatch(/diverge/);
    out = await h.finalizeTrip(req("D1", finishPayload({endTime: iso(NOW - 3 * H), recognizedOdometerStartText: "1200", recognizedOdometerEndText: "1300", clientTripId: "c"})));
    expect(db.read(`trips/${out.tripId}`).flagReason).toMatch(/Horário do celular/);
    expect(db.read(`trips/${out.tripId}`).flaggedForReview).toBe(true);
  });

  test("alerta de continuidade: hodômetro inicial menor que o final da viagem anterior", async () => {
    const {db, h} = setup();
    db.seed("trips/anterior", {
      userId: "D1", companyId: "C1", vehicleId: "vF", endTime: new Date(NOW - 5 * H),
      recognizedOdometerEnd: "5000", co2EmittedKg: 1, distanceKm: 1,
    });
    const out = await h.finalizeTrip(req("D1", finishPayload({recognizedOdometerStartText: "1000", recognizedOdometerEndText: "1100"})));
    const t = db.read(`trips/${out.tripId}`);
    expect(t.flaggedForReview).toBe(true);
    expect(t.flagReason).toMatch(/menor que o final da viagem anterior/);
    const ok = await h.finalizeTrip(req("D1", finishPayload({recognizedOdometerStartText: "1100", recognizedOdometerEndText: "1200", clientTripId: "n2", endTime: iso(NOW + 1000)})));
    expect(db.read(`trips/${ok.tripId}`).flagReason).toBeNull();
  });

  test("viagem normal não é sinalizada", async () => {
    const {db, h} = setup();
    const out = await h.finalizeTrip(req("D1", finishPayload()));
    expect(db.read(`trips/${out.tripId}`).flaggedForReview).toBe(false);
    expect(db.read(`trips/${out.tripId}`).flagReason).toBeNull();
  });

  test("reenvio com o mesmo clientTripId não duplica viagem nem crédito", async () => {
    const {db, h} = setup();
    const p = finishPayload({vehicleId: "vE", recognizedPlateText: "EVV1A11"});
    const a = await h.finalizeTrip(req("D2", p));
    const b = await h.finalizeTrip(req("D2", p));
    expect(b.duplicate).toBe(true);
    expect(b.tripId).toBe(a.tripId);
    const trips = [...db.docs.keys()].filter((k) => k.startsWith("trips/"));
    expect(trips.length).toBe(1);
    expect(db.read("wallets/C1").balance).toBe(0); // crédito só depois da aprovação
    await h.reviewTrip(req("C1", {tripId: a.tripId, decision: "approve"}));
    await h.reviewTrip(req("C1", {tripId: a.tripId, decision: "approve"}));
    expect(db.read("wallets/C1").balance).toBeCloseTo(a.creditsEarned, 10);
  });

  test("viagem elétrica em veículo da empresa gera crédito para a EMPRESA, não para o terceiro", async () => {
    const {db, h} = setup();
    const out = await h.finalizeTrip(req("D2", finishPayload({vehicleId: "vE", recognizedPlateText: "EVV1A11"})));
    expect(out.isEmission).toBe(false);
    expect(out.creditsEarned).toBeGreaterThan(0);
    expect(out.approvalStatus).toBe("pending");
    expect(db.read("wallets/C1").balance).toBe(0);
    await h.reviewTrip(req("C1", {tripId: out.tripId, decision: "approve"}));
    expect(db.read("wallets/C1").balance).toBeCloseTo(out.creditsEarned, 10);
    expect(db.read("wallets/D2").balance).toBe(0);
    const tx = [...db.docs.entries()].filter(([p]) => p.startsWith("users/C1/transactions/"));
    expect(tx.length).toBe(1);
    expect(tx[0][1].description).toMatch(/veículo da empresa/);
  });

  test("viagem elétrica em veículo próprio credita o motorista", async () => {
    const {db, h} = setup();
    db.seed("vehicles/vE2", {userId: "D1", companyId: "C1", licensePlate: "EEE5E55", type: "carElectricCompact"});
    const out = await h.finalizeTrip(req("D1", finishPayload({vehicleId: "vE2", recognizedPlateText: "EEE5E55"})));
    expect(db.read("wallets/D1").balance).toBe(0);
    await h.reviewTrip(req("C1", {tripId: out.tripId, decision: "approve"}));
    expect(db.read("wallets/D1").balance).toBeCloseTo(out.creditsEarned, 10);
    expect(db.read("wallets/C1").balance).toBe(0);
  });

  test("funciona mesmo sem startTrip (celular ficou offline na largada)", async () => {
    const {db, h} = setup();
    const out = await h.finalizeTrip(req("D2", finishPayload({clientTripId: undefined})));
    expect(db.read(`trips/${out.tripId}`).userId).toBe("D2");
  });

  test("coordenadas e rota ausentes/ inválidas viram null/vazio (sem undefined)", async () => {
    const {db, h} = setup();
    const out = await h.finalizeTrip(req("D1", finishPayload({routePoints: undefined, startLat: null, endLat: "x", clientTripId: "z"})));
    const t = db.read(`trips/${out.tripId}`);
    expect(t.routePoints).toEqual([]);
    expect(t.startLat).toBeNull();
    expect(t.endLat).toBeNull();
  });
});

describe("cockpit e lista de viagens", () => {
  async function seedTrips(h, approve = true) {
    // cronológico, com o relógio do servidor igual ao horário de término de cada viagem
    const make = async (uid, endMs, over) => {
      clock.t = endMs;
      const out = await h.finalizeTrip(req(uid, finishPayload({endTime: iso(endMs), startTime: iso(endMs - 2 * H), ...over})));
      if (approve) await h.reviewTrip(req("C1", {tripId: out.tripId, decision: "approve"}));
      return out;
    };
    // semana passada (sinalizada: GPS 80 km x hodômetro 800 km)
    await make("D2", NOW - 5 * 24 * H, {clientTripId: "s1", distanceKm: 80, recognizedOdometerStartText: "100", recognizedOdometerEndText: "900"});
    // ontem (domingo 18/10, 16:00 BRT)
    await make("D1", NOW - 20 * H, {clientTripId: "o1", recognizedOdometerStartText: "900", recognizedOdometerEndText: "1000"});
    // hoje
    await make("D1", NOW - 1 * H, {clientTripId: "h1", recognizedOdometerStartText: "1000", recognizedOdometerEndText: "1100"});
    await make("D2", NOW - 30 * 60000, {clientTripId: "h2", vehicleId: "vF2", recognizedPlateText: "FFF2F22", distanceKm: 50, recognizedOdometerStartText: "5000", recognizedOdometerEndText: "5050"});
    clock.t = NOW;
  }

  test("somente conta de empresa acessa", async () => {
    const {h} = setup();
    expect(await code(h.getFleetCockpit(req("D1", {})))).toBe("permission-denied");
    expect(await code(h.getFleetTrips(req("D1", {})))).toBe("permission-denied");
    expect(await code(h.updateDriver(req("D1", {driverId: "D2", active: false})))).toBe("permission-denied");
  });

  test("KPIs da frota: veículos, motoristas, em rota, CO2 dia/semana/mês", async () => {
    const {h} = setup();
    await seedTrips(h);
    await h.startTrip(req("D1", startPayload({clientTripId: "live", vehicleId: "vP", recognizedPlateText: "XYZ9K88"})));
    clock.t = NOW + 2 * 60000;
    await h.pingTrip(req("D1", {lat: -23.4, lng: -46.5, distanceKm: 7.5}));
    clock.t = NOW + 3 * 60000;
    const c = await h.getFleetCockpit(req("C1", {range: "month"}));
    expect(c.totals).toMatchObject({
      vehicles: 5, drivers: 3, driversActive: 2, driversInactive: 1, driversOwn: 2, driversThirdParty: 1,
      inRoute: 1, vehiclesInRoute: 1, driversInRoute: 1,
    });
    expect(c.active[0]).toMatchObject({userId: "D1", plate: "XYZ9K88", distanceKm: 7.5, stale: false, driverName: "João Próprio"});
    expect(c.periods.day.finished).toBe(2); // h1 + h2
    expect(c.periods.day.started).toBe(3);  // + a viagem ao vivo
    expect(c.periods.day.co2Kg).toBeCloseTo(108 + 54, 4); // 100 km + 50 km no diesel pesado
    expect(c.periods.week.trips).toBeGreaterThanOrEqual(2);
    expect(c.periods.month.trips).toBe(4);
    expect(c.periods.month.flagged).toBe(1); // s1 diverge do hodômetro
    expect(c.byDriver.find((d) => d.userId === "D2").driverType).toBe("third_party");
    expect(c.byVehicle.find((v) => v.vehicleId === "vF").plate).toBe("ABC1D23");
    expect(c.daily[13].date).toBe("2026-10-19");
  });

  test("compensação feita pelo motorista ou pela empresa entra no líquido", async () => {
    const {db, h} = setup();
    await seedTrips(h);
    db.seed("carbon_offsets/o1", {userId: "D1", companyId: "C1", offsetAmountKg: 20, createdAt: new Date(NOW - H)});
    db.seed("carbon_offsets/o2", {userId: "C1", offsetAmountKg: 30, createdAt: new Date(NOW - 2 * H)}); // antigo, sem companyId
    db.seed("carbon_offsets/o3", {userId: "X1", companyId: "C2", offsetAmountKg: 999, createdAt: new Date(NOW - H)});
    const c = await h.getFleetCockpit(req("C1", {}));
    expect(c.periods.day.offsetKg).toBe(50);
    expect(c.periods.day.netCo2Kg).toBeCloseTo(162 - 50, 4);
  });

  test("não mistura dados de outra empresa", async () => {
    const {db, h} = setup();
    await seedTrips(h);
    db.seed("trips/outra", {userId: "X1", companyId: "C2", vehicleId: "vX", distanceKm: 500, co2EmittedKg: 999, endTime: new Date(NOW - H), startTime: new Date(NOW - 2 * H)});
    const c = await h.getFleetCockpit(req("C1", {}));
    expect(c.periods.month.co2Kg).toBeLessThan(500);
    const other = await h.getFleetCockpit(req("C2", {}));
    expect(other.periods.month.co2Kg).toBe(999);
    expect(other.totals.vehicles).toBe(0);
  });

  test("não depende de índice composto no Firestore", async () => {
    const {db, h} = setup();
    await seedTrips(h);
    db.failRangeQueries = true;
    const c = await h.getFleetCockpit(req("C1", {}));
    expect(c.periods.month.trips).toBe(4);
    const l = await h.getFleetTrips(req("C1", {range: "month"}));
    expect(l.total).toBe(4);
  });

  test("viagem ao vivo sem sinal aparece como stale; gestor encerra", async () => {
    const {h} = setup();
    await h.startTrip(req("D2", startPayload()));
    clock.t = NOW + 20 * 60000;
    let c = await h.getFleetCockpit(req("C1", {}));
    expect(c.active[0].stale).toBe(true);
    await h.cancelTrip(req("C1", {driverId: "D2"}));
    c = await h.getFleetCockpit(req("C1", {}));
    expect(c.totals.inRoute).toBe(0);
  });

  test("gestor que dirige aparece na tabela de motoristas", async () => {
    const {h} = setup();
    await h.finalizeTrip(req("C1", finishPayload({vehicleId: "vF2", recognizedPlateText: "FFF2F22", clientTripId: "g1"})));
    const c = await h.getFleetCockpit(req("C1", {}));
    const row = c.byDriver.find((d) => d.userId === "C1");
    expect(row.name).toMatch(/gestor/);
    expect(row.trips).toBe(1);
  });

  test("lista de viagens: semana = últimos 7 dias (não zera na segunda-feira)", async () => {
    const {h} = setup();
    await seedTrips(h);
    const l = await h.getFleetTrips(req("C1", {range: "week"}));
    expect(l.total).toBeGreaterThanOrEqual(2); // inclui o domingo, que na semana de calendário ficava de fora
  });

  test("lista de viagens: filtros e ordenação", async () => {
    const {h} = setup();
    await seedTrips(h);
    const all = await h.getFleetTrips(req("C1", {range: "month"}));
    expect(all.total).toBe(4);
    expect(all.trips.map((t) => t.endMs)).toEqual([...all.trips.map((t) => t.endMs)].sort((a, b) => b - a));
    const first = all.trips[0];
    expect(first).toMatchObject({
      driverName: "Marcos Terceiro", driverType: "third_party", thirdPartyCompany: "TransX", plate: "FFF2F22",
      origin: "São Paulo", destination: "Campinas", distanceKm: 50, odometerKm: 50, odometerStart: "5000", odometerEnd: "5050",
      plateImageURL: "https://img/plate.jpg", odometerStartImageURL: "https://img/odo1.jpg", odometerEndImageURL: "https://img/odo2.jpg",
      hasRoute: true, flagged: false,
    });
    expect(first.startMs).toBeLessThan(first.endMs);
    expect((await h.getFleetTrips(req("C1", {range: "month", driverId: "D1"}))).total).toBe(2);
    expect((await h.getFleetTrips(req("C1", {range: "month", vehicleId: "vF2"}))).total).toBe(1);
    expect((await h.getFleetTrips(req("C1", {range: "month", onlyFlagged: true}))).total).toBe(1);
    expect((await h.getFleetTrips(req("C1", {range: "month", driverType: "third_party"}))).total).toBe(2);
    const lim = await h.getFleetTrips(req("C1", {range: "month", limit: 2}));
    expect(lim.trips.length).toBe(2);
    expect(lim.truncated).toBe(true);
    expect((await h.getFleetTrips(req("C1", {range: "day"}))).total).toBe(2);
    const custom = await h.getFleetTrips(req("C1", {fromMs: NOW - 6 * 24 * H, toMs: NOW - 4 * 24 * H}));
    expect(custom.total).toBe(1);
  });
});

describe("gestão de motoristas", () => {
  test("empresa desativa motorista: perde acesso e viagem em curso é encerrada", async () => {
    const {db, h} = setup();
    await h.startTrip(req("D2", startPayload()));
    await h.updateDriver(req("C1", {driverId: "D2", active: false}));
    expect(db.read("users/D2").driverActive).toBe(false);
    expect(db.read("active_trips/D2")).toBeUndefined();
    expect(await code(h.startTrip(req("D2", startPayload())))).toBe("permission-denied");
    await h.updateDriver(req("C1", {driverId: "D2", active: true}));
    await h.startTrip(req("D2", startPayload()));
  });
  test("empresa classifica motorista como terceiro e informa a empresa dele", async () => {
    const {db, h} = setup();
    await h.updateDriver(req("C1", {driverId: "D1", driverType: "third_party", thirdPartyCompany: "Agregados SA", phone: "11999990000"}));
    expect(db.read("users/D1")).toMatchObject({driverType: "third_party", thirdPartyCompany: "Agregados SA", phone: "11999990000"});
  });
  test("valida tipo, existência e dono do motorista", async () => {
    const {h} = setup();
    expect(await code(h.updateDriver(req("C1", {driverId: "D1", driverType: "alienígena"})))).toBe("invalid-argument");
    expect(await code(h.updateDriver(req("C1", {driverId: "D1"})))).toBe("invalid-argument");
    expect(await code(h.updateDriver(req("C1", {})))).toBe("invalid-argument");
    expect(await code(h.updateDriver(req("C1", {driverId: "X1", active: false})))).toBe("permission-denied");
    expect(await code(h.updateDriver(req("C1", {driverId: "naoexiste", active: false})))).toBe("permission-denied");
  });
});

describe("atribuição de veículo e escolha pelo motorista", () => {
  test("gestor atribui caminhão ao motorista; motorista vê como atribuído a ele", async () => {
    const {db, h} = setup();
    const r = await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    expect(r).toMatchObject({ok: true, vehicleId: "vF"});
    expect(db.read("users/D1").assignedVehicleId).toBe("vF");
    expect(db.read("vehicles/vF")).toMatchObject({assignedDriverId: "D1", assignedDriverName: "João Próprio"});
    expect(db.read("vehicles/vF2").assignedDriverId).toBeUndefined();

    const mine = await h.getDriverVehicles(req("D1", {}));
    expect(mine.assignedVehicleId).toBe("vF");
    expect(mine.vehicles[0]).toMatchObject({id: "vF", status: "assigned_to_me"});
    expect(mine.vehicles.find((v) => v.id === "vF2").status).toBe("available");
  });

  test("outro motorista vê o veículo como reservado e não consegue iniciar viagem nele", async () => {
    const {h} = setup();
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    const other = await h.getDriverVehicles(req("D2", {}));
    const v = other.vehicles.find((x) => x.id === "vF");
    expect(v).toMatchObject({status: "reserved", reservedFor: "João Próprio"});
    expect(await code(h.startTrip(req("D2", startPayload())))).toBe("failed-precondition");
    // o motorista dono da reserva consegue
    await h.startTrip(req("D1", startPayload()));
  });

  test("gestor pode iniciar viagem em veículo reservado (ele manda na frota)", async () => {
    const {h} = setup();
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    expect(await code(h.startTrip(req("C1", startPayload())))).toBeNull();
  });

  test("veículo em viagem aparece como em uso para os demais, com o nome do motorista", async () => {
    const {h} = setup();
    await h.startTrip(req("D1", startPayload()));
    const other = await h.getDriverVehicles(req("D2", {}));
    expect(other.vehicles.find((x) => x.id === "vF")).toMatchObject({status: "in_use", busyWith: "João Próprio"});
    const mine = await h.getDriverVehicles(req("D1", {}));
    expect(mine.vehicles[0]).toMatchObject({id: "vF", status: "mine_in_use"});
  });

  test("viagem abandonada (12h sem sinal) não deixa o veículo preso", async () => {
    const {h} = setup();
    await h.startTrip(req("D1", startPayload()));
    clock.t += 13 * H;
    const other = await h.getDriverVehicles(req("D2", {}));
    expect(other.vehicles.find((x) => x.id === "vF").status).toBe("available");
  });

  test("reatribuir move a reserva: o veículo anterior e o motorista anterior ficam livres", async () => {
    const {db, h} = setup();
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF2"}));
    expect(db.read("vehicles/vF").assignedDriverId).toBeUndefined();
    expect(db.read("vehicles/vF2").assignedDriverId).toBe("D1");
    expect(db.read("users/D1").assignedVehicleId).toBe("vF2");

    await h.assignVehicle(req("C1", {driverId: "D2", vehicleId: "vF2"}));
    expect(db.read("vehicles/vF2").assignedDriverId).toBe("D2");
    expect(db.read("users/D1").assignedVehicleId).toBeUndefined();
    expect(db.read("users/D2").assignedVehicleId).toBe("vF2");
  });

  test("liberar (vehicleId nulo) limpa os dois lados", async () => {
    const {db, h} = setup();
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: null}));
    expect(db.read("vehicles/vF").assignedDriverId).toBeUndefined();
    expect(db.read("users/D1").assignedVehicleId).toBeUndefined();
  });

  test("regras de segurança da atribuição", async () => {
    const {h} = setup();
    // não é empresa
    expect(await code(h.assignVehicle(req("D1", {driverId: "D2", vehicleId: "vF"})))).toBe("permission-denied");
    // sem login
    expect(await code(h.assignVehicle(req(null, {driverId: "D1", vehicleId: "vF"})))).toBe("unauthenticated");
    // motorista de outra empresa
    expect(await code(h.assignVehicle(req("C1", {driverId: "X1", vehicleId: "vF"})))).toBe("permission-denied");
    // veículo particular do motorista não é da frota
    expect(await code(h.assignVehicle(req("C1", {driverId: "D2", vehicleId: "vP"})))).toBe("permission-denied");
    // veículo inexistente
    expect(await code(h.assignVehicle(req("C1", {driverId: "D2", vehicleId: "nao-existe"})))).toBe("not-found");
    // motorista desativado
    expect(await code(h.assignVehicle(req("C1", {driverId: "D3", vehicleId: "vF"})))).toBe("failed-precondition");
    // empresa de fora não mexe em veículo da C1
    expect(await code(h.assignVehicle(req("C2", {driverId: "X1", vehicleId: "vF"})))).toBe("permission-denied");
  });

  test("desativar o motorista libera o veículo reservado", async () => {
    const {db, h} = setup();
    await h.assignVehicle(req("C1", {driverId: "D1", vehicleId: "vF"}));
    await h.updateDriver(req("C1", {driverId: "D1", active: false}));
    expect(db.read("vehicles/vF").assignedDriverId).toBeUndefined();
    expect(db.read("users/D1").assignedVehicleId).toBeUndefined();
  });

  test("getDriverVehicles: pessoa sem empresa e motorista desativado recebem lista vazia", async () => {
    const {h} = setup();
    expect(await h.getDriverVehicles(req("P1", {}))).toMatchObject({hasCompany: false, vehicles: []});
    const off = await h.getDriverVehicles(req("D3", {}));
    expect(off).toMatchObject({hasCompany: true, active: false, vehicles: []});
    expect(await code(h.getDriverVehicles(req(null, {})))).toBe("unauthenticated");
  });

  test("getDriverVehicles não mostra veículo particular de outro motorista nem de outra empresa", async () => {
    const {h} = setup();
    const r = await h.getDriverVehicles(req("D2", {}));
    const ids = r.vehicles.map((v) => v.id);
    expect(ids).not.toContain("vP");
    expect(ids).toEqual(expect.arrayContaining(["vF", "vF2", "vE", "vU"]));
  });
});
