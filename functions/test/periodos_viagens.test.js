"use strict";

// Períodos da lista de viagens e do cockpit (Hoje, 7 dias, Mês, Tudo).
// Reproduz o bug da segunda-feira: a "Semana" de calendário começava hoje e a
// lista aparecia vazia; e o "Tudo" precisa trazer qualquer viagem, em qualquer
// formato de data gravado.

const {FakeDB} = require("./fake_firestore");
const {createFleetHandlers} = require("../fleet");
const {calculateTripEmissions} = require("../emissions");

const H = 3600000;
const D = 24 * H;
// Segunda-feira 26/10/2026, 12:00 em Brasília.
const NOW = Date.UTC(2026, 9, 26, 15, 0, 0);
const rq = (uid, data) => ({auth: {uid}, data});

function setup(now = NOW) {
  const db = new FakeDB({now: () => now});
  const log = {warn() {}, error() {}, info() {}};
  const h = createFleetHandlers({db, FieldValue: db.FieldValue, calculateTripEmissions, logger: log, now: () => now});
  db.seed("users/C1", {accountType: "PJ", fullName: "Logística Tammys"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "Motorista", driverType: "own"});
  db.seed("vehicles/vEV", {userId: "C1", companyId: "C1", licensePlate: "EVC0B27", type: "carElectricCompact"});
  db.seed("vehicles/vD", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23", type: "heavyTruckDiesel"});
  return {db, h};
}

let n = 0;
function seedTrip(db, endMs, over = {}) {
  n++;
  const id = over.id || `tr${n}`;
  db.seed(`trips/${id}`, {
    userId: "D1", companyId: "C1", vehicleId: "vEV", licensePlate: "EVC0B27", vehicleName: "Carro elétrico",
    driverName: "Motorista", driverType: "own", distanceKm: 20,
    startTime: new Date(endMs - H), endTime: new Date(endMs),
    co2EmittedKg: 0, co2SavedKg: 3, isEmission: false, approvalStatus: "approved",
    origin: "A", destination: "B", ...over,
  });
  return id;
}

// Dias atrás, às 10:00 de Brasília.
const ago = (days) => Date.UTC(2026, 9, 26 - days, 13, 0, 0);

function world(db) {
  const ids = {
    hoje: seedTrip(db, ago(0) - 2 * H),          // hoje 08:00 BRT
    domingo: seedTrip(db, ago(1)),               // 25/10
    quinta: seedTrip(db, ago(4)),                // 22/10
    quartaAnt: seedTrip(db, ago(5)),             // 21/10
    seisDias: seedTrip(db, ago(6)),              // 20/10 (ainda dentro dos 7 dias)
    seteDias: seedTrip(db, ago(7)),              // 19/10 (fora dos 7 dias, dentro do mês)
    inicioMes: seedTrip(db, Date.UTC(2026, 9, 1, 13, 0, 0)), // 01/10
    mesPassado: seedTrip(db, Date.UTC(2026, 8, 30, 13, 0, 0)), // 30/09
    antiga: seedTrip(db, Date.UTC(2025, 5, 10, 13, 0, 0)),     // 2025
    textoIso: seedTrip(db, 0, {endTime: new Date(ago(2)).toISOString()}),   // endTime em texto
    textoNaive: seedTrip(db, 0, {endTime: "2026-10-23T10:00:00"}),           // sem fuso
    pendHoje: seedTrip(db, ago(0) - H, {approvalStatus: "pending"}),
    pendAntiga: seedTrip(db, ago(40), {approvalStatus: "pending"}),
    recusada: seedTrip(db, ago(1), {approvalStatus: "rejected"}),
    outraEmpresa: seedTrip(db, ago(0) - H, {companyId: "C2", userId: "X"}),
  };
  return ids;
}

const idsOf = (l) => l.trips.map((t) => t.id).sort();
const want = (ids, ...keys) => keys.map((k) => ids[k]).sort();

describe("lista de viagens por período — segunda-feira 26/10", () => {
  test("Hoje: só as de hoje", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "day", status: "approved"}));
    expect(idsOf(l)).toEqual(want(ids, "hoje"));
  });

  test("7 dias: não zera na segunda e traz de 20/10 a hoje", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "week", status: "approved"}));
    expect(l.total).toBeGreaterThan(1);
    expect(idsOf(l)).toEqual(want(ids, "hoje", "domingo", "quinta", "quartaAnt", "seisDias", "textoIso", "textoNaive"));
  });

  test("Mês: de 01/10 até hoje", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "month", status: "approved"}));
    expect(idsOf(l)).toEqual(want(ids, "hoje", "domingo", "quinta", "quartaAnt", "seisDias", "seteDias", "inicioMes", "textoIso", "textoNaive"));
  });

  test("Tudo: histórico inteiro, inclusive datas em texto e viagens de 2025", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "all", status: "approved"}));
    expect(idsOf(l)).toEqual(want(ids, "hoje", "domingo", "quinta", "quartaAnt", "seisDias", "seteDias",
        "inicioMes", "mesPassado", "antiga", "textoIso", "textoNaive"));
  });

  test("Tudo sem filtro de status traz também pendentes e recusadas, nunca de outra empresa", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "all", limit: 200}));
    const got = idsOf(l);
    for (const k of ["pendHoje", "pendAntiga", "recusada", "hoje", "antiga"]) expect(got).toContain(ids[k]);
    expect(got).not.toContain(ids.outraEmpresa);
    expect(l.total).toBe(14);
  });

  test("Aguardando ignora o período (pendente antiga aparece em qualquer chip)", async () => {
    const {db, h} = setup();
    const ids = world(db);
    for (const range of ["day", "week", "month", "all"]) {
      const l = await h.getFleetTrips(rq("C1", {range, status: "pending"}));
      expect(idsOf(l)).toEqual(want(ids, "pendHoje", "pendAntiga"));
    }
  });

  test("período inválido ou ausente cai em Mês; Tudo nunca devolve menos que Mês", async () => {
    const {db, h} = setup();
    world(db);
    const m = await h.getFleetTrips(rq("C1", {range: "month"}));
    expect((await h.getFleetTrips(rq("C1", {}))).total).toBe(m.total);
    expect((await h.getFleetTrips(rq("C1", {range: "xyz"}))).total).toBe(m.total);
    const order = [];
    for (const range of ["day", "week", "month", "all"]) order.push((await h.getFleetTrips(rq("C1", {range}))).total);
    for (let i = 1; i < order.length; i++) expect(order[i]).toBeGreaterThanOrEqual(order[i - 1]);
  });

  test("ordenação: mais recente primeiro", async () => {
    const {db, h} = setup();
    world(db);
    const l = await h.getFleetTrips(rq("C1", {range: "all"}));
    for (let i = 1; i < l.trips.length; i++) expect(l.trips[i - 1].endMs).toBeGreaterThanOrEqual(l.trips[i].endMs);
  });

  test("a empresa C2 só enxerga as próprias viagens", async () => {
    const {db, h} = setup();
    const ids = world(db);
    const l = await h.getFleetTrips(rq("C2", {range: "all"}));
    expect(idsOf(l)).toEqual([ids.outraEmpresa]);
  });
});

describe("cockpit por período — segunda-feira 26/10", () => {
  test("indicadores: hoje ⊂ 7 dias ⊂ mês, só aprovadas", async () => {
    const {db, h} = setup();
    world(db);
    const c = await h.getFleetCockpit(rq("C1", {range: "week"}));
    expect(c.periods.day.trips).toBe(1);
    expect(c.periods.week.trips).toBe(7);
    expect(c.periods.month.trips).toBe(9);
    expect(c.periods.day.trips).toBeLessThanOrEqual(c.periods.week.trips);
    expect(c.periods.week.trips).toBeLessThanOrEqual(c.periods.month.trips);
    // elétrico: CO₂ evitado visível em todos os períodos
    expect(c.periods.week.co2SavedKg).toBeCloseTo(21, 4);
    expect(c.periods.week.co2Kg).toBe(0);
    expect(c.benefits.cleanTrips).toBe(11); // histórico inteiro aprovado
    expect(c.benefits.co2AvoidedKg).toBeCloseTo(33, 4);
  });

  test("pendentes aparecem à parte e não entram nos números", async () => {
    const {db, h} = setup();
    world(db);
    const c = await h.getFleetCockpit(rq("C1", {range: "month"}));
    expect(c.pending.trips).toBe(2); // a de hoje e a de 40 dias atrás
    expect(c.periods.month.trips).toBe(9);
  });
});

describe("virada de período", () => {
  test("dia 1º do mês: Mês mostra o dia 1º e 7 dias mostra o mês anterior", async () => {
    const now = Date.UTC(2026, 10, 1, 15, 0, 0); // domingo 01/11 12:00 BRT
    const {db, h} = setup(now);
    const a = seedTrip(db, Date.UTC(2026, 10, 1, 14, 0, 0));
    const b = seedTrip(db, Date.UTC(2026, 9, 30, 14, 0, 0));
    const month = await h.getFleetTrips(rq("C1", {range: "month"}));
    const week = await h.getFleetTrips(rq("C1", {range: "week"}));
    expect(idsOf(month)).toEqual([a]);
    expect(idsOf(week)).toEqual([a, b].sort());
  });

  test("virada de dia em Brasília: 01:00 UTC ainda é o dia anterior", async () => {
    const now = Date.UTC(2026, 9, 27, 1, 0, 0); // 26/10 22:00 BRT
    const {db, h} = setup(now);
    const a = seedTrip(db, Date.UTC(2026, 9, 26, 12, 0, 0)); // 26/10 09:00 BRT
    const day = await h.getFleetTrips(rq("C1", {range: "day"}));
    expect(idsOf(day)).toEqual([a]);
  });
});
