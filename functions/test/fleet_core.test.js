"use strict";
const core = require("../fleet_core");

// 19/10/2026 15:00 em Brasília (segunda-feira) = 18:00 UTC
const NOW = Date.UTC(2026, 9, 19, 18, 0, 0);

describe("periodBounds (fuso de Brasília)", () => {
  test("segunda 15h: hoje começa 00:00 BRT, semana = últimos 7 dias, mês dia 1", () => {
    const b = core.periodBounds(NOW);
    expect(new Date(b.day).toISOString()).toBe("2026-10-19T03:00:00.000Z");
    expect(new Date(b.week).toISOString()).toBe("2026-10-13T03:00:00.000Z");
    expect(new Date(b.month).toISOString()).toBe("2026-10-01T03:00:00.000Z");
  });
  test("quarta: a semana são os 7 dias até hoje (inclui o dia de hoje)", () => {
    const wed = Date.UTC(2026, 9, 21, 12, 0, 0);
    expect(new Date(core.periodBounds(wed).week).toISOString()).toBe("2026-10-15T03:00:00.000Z");
  });
  test("domingo: continua sendo os 7 dias até hoje", () => {
    const sun = Date.UTC(2026, 9, 25, 12, 0, 0);
    expect(new Date(core.periodBounds(sun).week).toISOString()).toBe("2026-10-19T03:00:00.000Z");
  });
  test("01:00 UTC do dia 19 ainda é dia 18 em Brasília", () => {
    const t = Date.UTC(2026, 9, 19, 1, 0, 0);
    expect(core.dayKey(t)).toBe("2026-10-18");
    expect(new Date(core.periodBounds(t).day).toISOString()).toBe("2026-10-18T03:00:00.000Z");
  });
  test("virada de mês e de ano", () => {
    const t = Date.UTC(2027, 0, 1, 2, 30, 0); // 31/12/2026 23:30 BRT
    expect(core.dayKey(t)).toBe("2026-12-31");
    expect(new Date(core.periodBounds(t).month).toISOString()).toBe("2026-12-01T03:00:00.000Z");
  });
});

describe("canUseVehicle / creditRecipient", () => {
  const company = "C1";
  const fleetVeh = {userId: "C1", companyId: "C1"};
  const driverVeh = {userId: "D1", companyId: "C1"};
  test("dono usa o próprio veículo", () => {
    expect(core.canUseVehicle(driverVeh, "D1", "C1")).toEqual({allowed: true, via: "owner"});
  });
  test("motorista da empresa usa veículo da empresa", () => {
    expect(core.canUseVehicle(fleetVeh, "D2", company).allowed).toBe(true);
  });
  test("empresa usa o próprio veículo", () => {
    expect(core.canUseVehicle(fleetVeh, "C1", "C1").allowed).toBe(true);
  });
  test("motorista não usa veículo particular de outro motorista", () => {
    expect(core.canUseVehicle(driverVeh, "D2", company).allowed).toBe(false);
  });
  test("motorista de outra empresa não usa veículo da empresa", () => {
    expect(core.canUseVehicle(fleetVeh, "X1", "C2").allowed).toBe(false);
  });
  test("usuário sem empresa não usa veículo da empresa", () => {
    expect(core.canUseVehicle(fleetVeh, "P1", null).allowed).toBe(false);
  });
  test("veículo sem companyId só vale para o dono", () => {
    expect(core.canUseVehicle({userId: "C1"}, "D2", "C1").allowed).toBe(false);
  });
  test("veículo inexistente", () => {
    expect(core.canUseVehicle(null, "D1", "C1").allowed).toBe(false);
  });
  test("crédito vai para a empresa em veículo da empresa, senão para o motorista", () => {
    expect(core.creditRecipient(fleetVeh, "D2")).toBe("C1");
    expect(core.creditRecipient(driverVeh, "D1")).toBe("D1");
  });
});

describe("hodômetro", () => {
  test("parseOdometer", () => {
    expect(core.parseOdometer("123456")).toBe(123456);
    expect(core.parseOdometer("123.456")).toBe(123456);
    expect(core.parseOdometer(" 98 765 km")).toBe(98765);
    expect(core.parseOdometer("abc")).toBeNull();
    expect(core.parseOdometer("")).toBeNull();
    expect(core.parseOdometer(null)).toBeNull();
    expect(core.parseOdometer("123456789")).toBeNull();
  });
  test("GPS e hodômetro batendo não gera alerta", () => {
    const r = core.crossCheckOdometer({gpsKm: 98, startText: "1000", endText: "1100"});
    expect(r.reason).toBeNull();
    expect(r.odometerKm).toBe(100);
  });
  test("hodômetro final não maior que o inicial", () => {
    expect(core.crossCheckOdometer({gpsKm: 10, startText: "1000", endText: "1000"}).reason).toMatch(/não é maior/);
    expect(core.crossCheckOdometer({gpsKm: 10, startText: "1000", endText: "900"}).reason).toMatch(/não é maior/);
  });
  test("GPS muito diferente do hodômetro", () => {
    expect(core.crossCheckOdometer({gpsKm: 40, startText: "1000", endText: "1100"}).reason).toMatch(/diverge/);
  });
  test("pequena diferença em viagem curta é tolerada (mínimo 5 km)", () => {
    expect(core.crossCheckOdometer({gpsKm: 6, startText: "1000", endText: "1008"}).reason).toBeNull();
  });
  test("sem leitura de hodômetro não alerta", () => {
    expect(core.crossCheckOdometer({gpsKm: 50, startText: null, endText: "1100"}).reason).toBeNull();
  });
  test("diferença implausível", () => {
    expect(core.crossCheckOdometer({gpsKm: 50, startText: "1000", endText: "9000"}).reason).toMatch(/implausível/);
  });
  test("continuidade: início menor que o fim anterior além da tolerância", () => {
    expect(core.odometerContinuityReason("1060", "1100")).toBeNull(); // dentro da tolerância de 50 km
    expect(core.odometerContinuityReason("1000", "1100")).toMatch(/menor que o final/);
    expect(core.odometerContinuityReason("1000", "1200")).toMatch(/menor que o final/);
    expect(core.odometerContinuityReason("1100", "1000")).toBeNull();
    expect(core.odometerContinuityReason(null, "1000")).toBeNull();
  });
});

describe("relógio do celular", () => {
  test("dentro da tolerância", () => {
    expect(core.clockSkewReason(NOW - 60000, NOW)).toBeNull();
  });
  test("fora da tolerância", () => {
    expect(core.clockSkewReason(NOW - 3600000, NOW)).toMatch(/60 min/);
  });
  test("sem horário não alerta", () => {
    expect(core.clockSkewReason(null, NOW)).toBeNull();
  });
});

describe("downsampleRoute", () => {
  const pts = (n) => Array.from({length: n}, (_, i) => [-23.5 + i * 0.0001, -46.6 + i * 0.0001]);
  test("mantém tudo quando é pequeno", () => {
    expect(core.downsampleRoute(pts(10)).length).toBe(10);
  });
  test("reduz para o máximo e mantém primeiro e último", () => {
    const out = core.downsampleRoute(pts(5000), 250);
    expect(out.length).toBe(250);
    expect(out[0][0]).toBeCloseTo(-23.5, 5);
    expect(out[249][0]).toBeCloseTo(-23.5 + 4999 * 0.0001, 5);
  });
  test("aceita objetos {lat,lng} e descarta lixo", () => {
    const out = core.downsampleRoute([{lat: 1, lng: 2}, {lat: "x", lng: 2}, null, [91, 0], [0, 181], [3, 4], "z"]);
    expect(out).toEqual([[1, 2], [3, 4]]);
  });
  test("entrada que não é lista", () => {
    expect(core.downsampleRoute(undefined)).toEqual([]);
    expect(core.downsampleRoute("abc")).toEqual([]);
  });
});

describe("validCoord", () => {
  test("casos", () => {
    expect(core.validCoord(-23.5, -46.6)).toBe(true);
    expect(core.validCoord(0, 0)).toBe(false);
    expect(core.validCoord(100, 0)).toBe(false);
    expect(core.validCoord("a", 1)).toBe(false);
    expect(core.validCoord(null, -46.63)).toBe(false);
    expect(core.validCoord("", -46.63)).toBe(false);
    expect(core.validCoord(true, -46.63)).toBe(false);
    expect(core.validCoord(undefined, undefined)).toBe(false);
    expect(core.validCoord(null, null)).toBe(false);
  });
});

describe("toMs", () => {
  test("formatos", () => {
    expect(core.toMs(5)).toBe(5);
    expect(core.toMs(new Date(7))).toBe(7);
    expect(core.toMs({toMillis: () => 9})).toBe(9);
    expect(core.toMs({seconds: 2, nanoseconds: 5e6})).toBe(2005);
    expect(core.toMs("2026-10-19T18:00:00.000Z")).toBe(NOW);
    expect(core.toMs("lixo")).toBeNull();
    expect(core.toMs(null)).toBeNull();
  });
});

describe("buildCockpit", () => {
  const H = 3600000;
  const veh = [
    {id: "v1", licensePlate: "AAA1A11", name: "Volvo FH", type: "heavyTruckDiesel"},
    {id: "v2", licensePlate: "BBB2B22", name: "Mercedes Accelo", type: "lightTruckDiesel"},
    {id: "v3", licensePlate: "CCC3C33", name: "Scania R450", type: "heavyTruckDiesel"},
  ];
  const drv = [
    {id: "d1", fullName: "João", driverType: "own", driverActive: true},
    {id: "d2", fullName: "Marcos Terceiro", driverType: "third_party", driverActive: true, thirdPartyCompany: "TransX"},
    {id: "d3", fullName: "Inativo", driverType: "own", driverActive: false},
  ];
  const trip = (id, userId, vehicleId, endMs, km, co2, extra = {}) => ({
    id, userId, vehicleId, endTime: new Date(endMs), startTime: new Date(endMs - 2 * H),
    distanceKm: km, co2EmittedKg: co2, co2SavedKg: 0, ...extra,
  });
  const trips = [
    trip("t1", "d1", "v1", NOW - 1 * H, 100, 108),               // hoje
    trip("t2", "d2", "v2", NOW - 20 * H, 50, 30),                 // ontem (domingo 18/10)
    trip("t3", "d1", "v1", NOW - 5 * 24 * H, 200, 216, {flaggedForReview: true}), // 14/10 (semana anterior)
    trip("t4", "d2", "v3", NOW - 25 * 24 * H, 80, 86),            // 24/09 (mês anterior)
  ];
  const active = [
    {userId: "d1", vehicleId: "v3", driverName: "João", startTime: new Date(NOW - 1 * H), lastPingAt: new Date(NOW - 2 * 60000), distanceKm: 12.345, licensePlate: "CCC3C33"},
    {userId: "d2", vehicleId: "v2", driverName: "Marcos", startTime: new Date(NOW - 3 * H), lastPingAt: new Date(NOW - 40 * 60000), distanceKm: 5},
    {userId: "d3", vehicleId: "v1", driverName: "Velho", startTime: new Date(NOW - 30 * H), lastPingAt: new Date(NOW - 20 * H), distanceKm: 1},
  ];
  const offsets = [
    {offsetAmountKg: 10, createdAt: new Date(NOW - 2 * H)},
    {offsetAmountKg: 5, createdAt: new Date(NOW - 10 * 24 * H)},
    {offsetAmountKg: 99, createdAt: new Date(NOW - 40 * 24 * H)},
  ];
  const c = core.buildCockpit({trips, active, vehicles: veh, drivers: drv, offsets, now: NOW, range: "month"});

  test("totais de frota", () => {
    expect(c.totals.vehicles).toBe(3);
    expect(c.totals.drivers).toBe(3);
    expect(c.totals.driversActive).toBe(2);
    expect(c.totals.driversInactive).toBe(1);
    expect(c.totals.driversOwn).toBe(2);
    expect(c.totals.driversThirdParty).toBe(1);
  });
  test("em rota: ignora viagem abandonada (>12h sem sinal)", () => {
    expect(c.totals.inRoute).toBe(2);
    expect(c.totals.vehiclesInRoute).toBe(2);
    expect(c.totals.vehiclesIdle).toBe(1);
    expect(c.totals.driversInRoute).toBe(2);
    expect(c.totals.abandoned).toBe(1);
  });
  test("viagem ativa: sem sinal e minutos decorridos", () => {
    const a1 = c.active.find((a) => a.userId === "d1");
    const a2 = c.active.find((a) => a.userId === "d2");
    const a3 = c.active.find((a) => a.userId === "d3");
    expect(a1.stale).toBe(false);
    expect(a1.minutesElapsed).toBe(60);
    expect(a1.distanceKm).toBeCloseTo(12.35, 2);
    expect(a2.stale).toBe(true);
    expect(a3.abandoned).toBe(true);
  });
  test("hoje", () => {
    expect(c.periods.day.trips).toBe(1);
    expect(c.periods.day.km).toBe(100);
    expect(c.periods.day.co2Kg).toBe(108);
    expect(c.periods.day.finished).toBe(1);
    expect(c.periods.day.started).toBe(3); // t1 + 2 viagens ativas iniciadas hoje (a 3ª começou ontem)
    expect(c.periods.day.offsetKg).toBe(10);
    expect(c.periods.day.netCo2Kg).toBe(98);
  });
  test("semana = últimos 7 dias (13/10 a 19/10): t1 de hoje, t2 de 18/10 e t3 de 14/10", () => {
    expect(c.periods.week.trips).toBe(3);
  });
  test("mês de outubro: t1, t2 (18/10) e t3 (14/10)", () => {
    expect(c.periods.month.trips).toBe(3);
    expect(c.periods.month.km).toBe(350);
    expect(c.periods.month.co2Kg).toBe(354);
    expect(c.periods.month.flagged).toBe(1);
    expect(c.periods.month.offsetKg).toBe(15);
    expect(c.periods.month.co2PerKm).toBeCloseTo(354 / 350, 3);
  });
  test("tabela por motorista no mês", () => {
    const joao = c.byDriver.find((d) => d.userId === "d1");
    const marcos = c.byDriver.find((d) => d.userId === "d2");
    const inativo = c.byDriver.find((d) => d.userId === "d3");
    expect(joao.trips).toBe(2);
    expect(joao.km).toBe(300);
    expect(joao.inRoute).toBe(true);
    expect(marcos.driverType).toBe("third_party");
    expect(marcos.thirdPartyCompany).toBe("TransX");
    expect(marcos.trips).toBe(1);
    expect(inativo.active).toBe(false);
    expect(inativo.trips).toBe(0);
  });
  test("tabela por veículo", () => {
    const v1 = c.byVehicle.find((v) => v.vehicleId === "v1");
    const v3 = c.byVehicle.find((v) => v.vehicleId === "v3");
    expect(v1.plate).toBe("AAA1A11");
    expect(v1.trips).toBe(2);
    expect(v3.trips).toBe(0);
    expect(v3.inRoute).toBe(true);
    expect(v3.lastTripMs).not.toBeNull();
  });
  test("range 'day' filtra as tabelas mas não os totais de período", () => {
    const d = core.buildCockpit({trips, active, vehicles: veh, drivers: drv, offsets, now: NOW, range: "day"});
    expect(d.byDriver.find((x) => x.userId === "d1").trips).toBe(1);
    expect(d.byDriver.find((x) => x.userId === "d2").trips).toBe(0);
    expect(d.periods.month.trips).toBe(3);
  });
  test("série diária: 14 dias terminando hoje", () => {
    expect(c.daily.length).toBe(14);
    expect(c.daily[13].date).toBe("2026-10-19");
    expect(c.daily[13].co2Kg).toBe(108);
    expect(c.daily[12].date).toBe("2026-10-18");
    expect(c.daily[12].km).toBe(50);
    expect(c.daily[8].date).toBe("2026-10-14");
    expect(c.daily[8].co2Kg).toBe(216);
  });
  test("sem dados nada quebra", () => {
    const e = core.buildCockpit({now: NOW});
    expect(e.totals.vehicles).toBe(0);
    expect(e.periods.month.trips).toBe(0);
    expect(e.periods.month.co2PerKm).toBe(0);
    expect(e.daily.length).toBe(14);
  });
  test("viagem de motorista removido ainda entra na tabela", () => {
    const t = [trip("tx", "fantasma", "v1", NOW - H, 10, 5)];
    const r = core.buildCockpit({trips: t, vehicles: veh, drivers: [], now: NOW});
    expect(r.byDriver.find((d) => d.userId === "fantasma").trips).toBe(1);
  });
});
