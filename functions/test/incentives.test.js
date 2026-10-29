"use strict";

const {FakeDB} = require("./fake_firestore");
const {
  createIncentiveHandlers, sanitizeProfile, assessIncentives, readinessChecks, buildDossier, buildInsights, MAX_REQUESTS_PER_DAY,
} = require("../incentives");
const {INCENTIVES, VALUE_ITEMS, LEGAL_NOTICE, WHY_MEASURE} = require("../incentives_catalog");

const NOW = Date.UTC(2026, 9, 20, 15, 0, 0);
const DAY = 24 * 3600 * 1000;
const clock = {t: NOW};
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});

const base = {
  taxRegime: "lucro_real", size: "pequena", state: "SP", taxRegular: "sim", hasRnD: "sim",
  activities: ["frota"], recyclingRole: "nenhum", carbonInterest: "nenhum",
};
const status = (p, id) => assessIncentives(p).find((a) => a.id === id).status;

function setup() {
  clock.t = NOW;
  const db = new FakeDB({now: () => clock.t});
  const h = createIncentiveHandlers({db, FieldValue: db.FieldValue, now: () => clock.t});
  db.seed("users/C1", {accountType: "PJ", fullName: "TransLog Transportes SA", tradeName: "TransLog", cnpj: "11222333000181", email: "g@t.com"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Outra"});
  db.seed("users/D1", {accountType: "PF", companyId: "C1", fullName: "João"});
  db.seed("users/ADM", {accountType: "PF", isAdmin: true});
  db.seed("vehicles/v1", {userId: "C1", companyId: "C1", licensePlate: "ABC1D23"});
  return {db, h};
}

function trip(over = {}) {
  return {
    userId: "D1", companyId: "C1", vehicleType: "heavyTruckDiesel", driverType: "own", distanceKm: 100,
    co2EmittedKg: 108, co2SavedKg: 0, endTime: new Date(NOW - 10 * DAY), plateImageURL: "p", odometerStartImageURL: "a",
    odometerEndImageURL: "b", flaggedForReview: false, routePoints: [{lat: 1, lng: 1}, {lat: 2, lng: 2}], ...over,
  };
}

describe("catálogo: linguagem segura", () => {
  test("nenhum texto promete benefício automático nem cita valores de edital", () => {
    const all = JSON.stringify([INCENTIVES, VALUE_ITEMS]).toLowerCase();
    expect(all).not.toMatch(/r\$\s?\d/);
    expect(all).not.toMatch(/garantid[oa]s? (de )?(desconto|economia|recurso)/);
    expect(LEGAL_NOTICE).toMatch(/Não prometemos créditos de carbono, redução tributária ou recursos públicos automáticos/);
    for (const i of INCENTIVES) {
      expect(i.notThis.length).toBeGreaterThan(0);
      expect(i.links.every((l) => l.url.startsWith("https://"))).toBe(true);
    }
  });
  test("seis incentivos, quatro ganhos operacionais separados e três motivos para medir", () => {
    expect(INCENTIVES.map((i) => i.id)).toEqual(["lei_do_bem", "lir", "psa", "carbono", "fomento", "ipva_eletricos"]);
    expect(VALUE_ITEMS).toHaveLength(4);
    expect(WHY_MEASURE.map((w) => w.id)).toEqual(["sbce", "ghg", "cadeia"]);
    expect(JSON.stringify(WHY_MEASURE)).not.toMatch(/obrigatório para (toda|todas)/i);
    for (const w of WHY_MEASURE) if (w.link) expect(w.link.url.startsWith("https://")).toBe(true);
  });
});

describe("questionário e avaliação", () => {
  test("perfil válido é normalizado", () => {
    expect(sanitizeProfile({...base, state: "sp", activities: ["frota", "frota"]})).toMatchObject({state: "SP", activities: ["frota"]});
  });
  test("respostas inválidas são recusadas", () => {
    for (const bad of [{taxRegime: "x"}, {size: "gigante"}, {state: "ZZ"}, {activities: ["foguete"]}, {hasRnD: "talvez"}]) {
      expect(() => sanitizeProfile({...base, ...bad})).toThrow();
    }
    expect(() => sanitizeProfile(null)).toThrow();
  });

  test("Lei do Bem: só lucro real; precisa de projeto; licença do app não basta", () => {
    expect(status(base, "lei_do_bem")).toBe("avaliar");
    expect(status({...base, taxRegime: "simples"}, "lei_do_bem")).toBe("improvavel");
    expect(status({...base, taxRegime: "lucro_presumido"}, "lei_do_bem")).toBe("improvavel");
    expect(status({...base, taxRegime: "nao_sei"}, "lei_do_bem")).toBe("depende");
    expect(status({...base, hasRnD: "planejo"}, "lei_do_bem")).toBe("depende");
    expect(status({...base, hasRnD: "nao"}, "lei_do_bem")).toBe("improvavel");
    expect(status({...base, taxRegular: "nao"}, "lei_do_bem")).toBe("improvavel");
    const semProjeto = assessIncentives({...base, hasRnD: "nao"}).find((a) => a.id === "lei_do_bem");
    expect(semProjeto.reasons.join(" ")).toMatch(/licença do app/);
  });

  test("LIR: patrocinador precisa de lucro real; proponente depende de projeto aprovado", () => {
    expect(status(base, "lir")).toBe("nao_se_aplica");
    expect(status({...base, recyclingRole: "patrocinar"}, "lir")).toBe("avaliar");
    expect(status({...base, recyclingRole: "patrocinar", taxRegime: "simples"}, "lir")).toBe("improvavel");
    expect(status({...base, recyclingRole: "patrocinar", taxRegime: "nao_sei"}, "lir")).toBe("depende");
    expect(status({...base, recyclingRole: "proponente", taxRegime: "simples"}, "lir")).toBe("depende");
  });

  test("PSA só com área ambiental e nunca como 'vale avaliar' automático", () => {
    expect(status(base, "psa")).toBe("nao_se_aplica");
    expect(status({...base, activities: ["area_ambiental"]}, "psa")).toBe("depende");
  });

  test("Carbono: medir não gera crédito; compensar leva para a compensação certificada", () => {
    expect(status(base, "carbono")).toBe("improvavel");
    expect(status({...base, carbonInterest: "projeto"}, "carbono")).toBe("depende");
    const comp = assessIncentives({...base, carbonInterest: "compensar"}).find((a) => a.id === "carbono");
    expect(comp.status).toBe("nao_se_aplica");
    expect(comp.reasons.join(" ")).toMatch(/Compensação certificada/);
  });

  test("Fomento: pequena empresa de SP com P&D vale avaliar; fora disso depende; sem P&D improvável", () => {
    expect(status(base, "fomento")).toBe("avaliar");
    expect(status({...base, state: "MG"}, "fomento")).toBe("depende");
    expect(status({...base, size: "grande"}, "fomento")).toBe("depende");
    expect(status({...base, hasRnD: "planejo"}, "fomento")).toBe("depende");
    expect(status({...base, hasRnD: "nao"}, "fomento")).toBe("improvavel");
  });

  test("IPVA de elétricos: só para quem tem frota e sempre 'depende' (varia por estado e pode não valer para CNPJ)", () => {
    expect(status(base, "ipva_eletricos")).toBe("depende");
    expect(status({...base, activities: ["obras"]}, "ipva_eletricos")).toBe("nao_se_aplica");
    const r = assessIncentives(base).find((a) => a.id === "ipva_eletricos");
    expect(r.missing.join(" ")).toMatch(/Sefaz/);
  });

  test("nenhum resultado afirma direito ao benefício", () => {
    const labels = new Set();
    for (const regime of ["lucro_real", "simples", "nao_sei"]) {
      for (const hasRnD of ["sim", "planejo", "nao"]) {
        assessIncentives({...base, taxRegime: regime, hasRnD, recyclingRole: "patrocinar", carbonInterest: "projeto", activities: ["area_ambiental"]})
            .forEach((a) => labels.add(a.statusLabel));
      }
    }
    const allowed = ["Depende de projeto", "Improvável para o seu perfil", "Não se aplica ao seu perfil", "Vale avaliar"];
    for (const l of labels) expect(allowed).toContain(l);
    expect([...labels].join(" ")).not.toMatch(/direito|garant|aprovad|elegível/i);
  });
});

describe("pegada e leitura dos números", () => {
  const vehicles = [{id: "v1", userId: "C1"}, {id: "v2", userId: "D9"}];
  test("separa Escopo 1 (veículo da empresa) e Escopo 3 (veículo de motorista) e lista os maiores emissores", () => {
    const trips = [
      trip({vehicleId: "v1", licensePlate: "AAA1A11", co2EmittedKg: 300}),
      trip({vehicleId: "v2", licensePlate: "BBB2B22", co2EmittedKg: 100}),
    ];
    const d = buildDossier({trips, offsets: [], vehicles, drivers: [], company: {}, months: 12, now: NOW, companyId: "C1"});
    expect(d.scopes).toEqual({scope1Kg: 300, scope3Kg: 100});
    expect(d.byVehicle[0].licensePlate).toBe("AAA1A11");
    expect(d.co2PerKm).toBe(2);
  });
  test("insights apontam o maior emissor, o que falta compensar, a prova e o Escopo 3 — só com base nos dados", () => {
    const trips = [
      trip({vehicleId: "v1", licensePlate: "AAA1A11", co2EmittedKg: 300, plateImageURL: null}),
      trip({vehicleId: "v2", licensePlate: "BBB2B22", co2EmittedKg: 100}),
    ];
    const d = buildDossier({trips, offsets: [{offsetAmountKg: 100, createdAt: new Date(NOW - DAY)}], vehicles, drivers: [], company: {}, months: 12, now: NOW, companyId: "C1"});
    const ids = buildInsights(d).map((i) => i.id);
    expect(ids).toEqual(expect.arrayContaining(["top_veiculo", "compensar", "prova", "escopo3"]));
    const top = buildInsights(d).find((i) => i.id === "top_veiculo");
    expect(top.text).toMatch(/AAA1A11 responde por 75%/);
  });
  test("sem viagens: orienta o primeiro passo", () => {
    const d = buildDossier({trips: [], offsets: [], vehicles: [], drivers: [], company: {}, months: 12, now: NOW, companyId: "C1"});
    const ins = buildInsights(d);
    expect(ins).toHaveLength(1);
    expect(ins[0].kind).toBe("start");
  });
  test("emissão totalmente compensada vira mensagem positiva, sem exagero", () => {
    const d = buildDossier({trips: [trip({vehicleId: "v1"})], offsets: [{offsetAmountKg: 500, createdAt: new Date(NOW - DAY)}], vehicles, drivers: [], company: {}, months: 12, now: NOW, companyId: "C1"});
    expect(buildInsights(d).map((i) => i.id)).toContain("coberto");
  });
  test("hub devolve pegada, leitura e motivos para medir", async () => {
    const {db, h} = setup();
    db.seed("trips/t1", trip({vehicleId: "v1"}));
    const hub = await h.getIncentiveHub(rq("C1", {}));
    expect(hub.footprint.totals.trips).toBe(1);
    expect(hub.insights.length).toBeGreaterThan(0);
    expect(hub.whyMeasure).toHaveLength(3);
  });
});

describe("prontidão dos dados", () => {
  test("empresa nova: nada marcado, sem divisão por zero", () => {
    const r = readinessChecks({vehicles: 0, drivers: 0, trips: [], offsets: [], now: NOW});
    expect(r.okCount).toBe(0);
    expect(r.total).toBe(7);
  });
  test("empresa com 4 meses de histórico, prova e compensação: tudo ok", () => {
    const trips = [trip({endTime: new Date(NOW - 120 * DAY)}), trip(), trip({endTime: new Date(NOW - 5 * DAY)})];
    const r = readinessChecks({vehicles: 2, drivers: 3, trips, offsets: [{offsetAmountKg: 50}], now: NOW});
    expect(r.okCount).toBe(7);
  });
  test("viagens sem foto ou muito sinalizadas derrubam os critérios de prova e revisão", () => {
    const trips = [trip({plateImageURL: null}), trip({flaggedForReview: true}), trip()];
    const r = readinessChecks({vehicles: 1, drivers: 1, trips, offsets: [], now: NOW});
    expect(r.checks.find((c) => c.id === "prova").ok).toBe(false);
    expect(r.checks.find((c) => c.id === "revisao").ok).toBe(false);
  });
});

describe("dossiê", () => {
  test("soma por mês, tipo e qualidade; ignora fora do período", () => {
    const trips = [
      trip({endTime: new Date(NOW - 10 * DAY)}),
      trip({endTime: new Date(NOW - 40 * DAY), co2SavedKg: 30, vehicleType: "busElectric", co2EmittedKg: 0, driverType: "third_party", plateImageURL: null}),
      trip({endTime: new Date(NOW - 500 * DAY)}),
    ];
    const offsets = [{offsetAmountKg: 20, createdAt: new Date(NOW - 5 * DAY)}, {offsetAmountKg: 999, createdAt: new Date(NOW - 600 * DAY)}];
    const d = buildDossier({trips, offsets, vehicles: [1, 2], drivers: [1], company: {name: "X"}, months: 12, now: NOW});
    expect(d.totals).toMatchObject({trips: 2, km: 200, co2EmittedKg: 108, co2SavedKg: 30, offsetKg: 20, netKg: 88});
    expect(d.byMonth.length).toBe(2);
    expect(d.byVehicleType[0].vehicleType).toBe("heavyTruckDiesel");
    expect(d.byDriverType).toEqual({own: 1, third_party: 1});
    expect(d.quality.tripsWithProofPct).toBe(50);
    expect(d.disclaimers.join(" ")).toMatch(/não é certificadora/);
    expect(d.method.join(" ")).toMatch(/não são créditos de carbono certificados/);
  });
  test("sem dados devolve zeros", () => {
    const d = buildDossier({trips: [], offsets: [], vehicles: [], drivers: [], company: {}, months: 3, now: NOW});
    expect(d.totals.trips).toBe(0);
    expect(d.quality.tripsWithProofPct).toBe(0);
  });
});

describe("callables", () => {
  test("só empresa acessa; motorista, PF e visitante são recusados", async () => {
    const {h} = setup();
    await expect(h.getIncentiveHub(rq("D1", {}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(h.getIncentiveHub(rq(null, {}))).rejects.toMatchObject({code: "unauthenticated"});
    await expect(h.getIncentiveDossier(rq("D1", {}))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("hub sem perfil: catálogo, sem avaliação; depois de salvar, volta a avaliação", async () => {
    const {h} = setup();
    const a = await h.getIncentiveHub(rq("C1", {}));
    expect(a.profile).toBeNull();
    expect(a.assessment).toBeNull();
    expect(a.incentives).toHaveLength(6);
    expect(a.readiness.total).toBe(7);
    const saved = await h.saveIncentiveProfile(rq("C1", {profile: base}));
    expect(saved.assessment).toHaveLength(6);
    const b = await h.getIncentiveHub(rq("C1", {}));
    expect(b.profile).toMatchObject({taxRegime: "lucro_real"});
    expect(b.assessment).toHaveLength(6);
  });

  test("perfil de uma empresa não vaza para outra", async () => {
    const {h} = setup();
    await h.saveIncentiveProfile(rq("C1", {profile: base}));
    expect((await h.getIncentiveHub(rq("C2", {}))).profile).toBeNull();
  });

  test("dossiê usa só os dados da própria empresa", async () => {
    const {db, h} = setup();
    db.seed("trips/t1", trip());
    db.seed("trips/t2", trip({companyId: "C2", distanceKm: 9999}));
    db.seed("carbon_offsets/o1", {userId: "D1", companyId: "C1", offsetAmountKg: 12, createdAt: new Date(NOW - DAY)});
    const d = await h.getIncentiveDossier(rq("C1", {months: 6}));
    expect(d.period.months).toBe(6);
    expect(d.totals.km).toBe(100);
    expect(d.totals.offsetKg).toBe(12);
    expect(d.company).toMatchObject({name: "TransLog", cnpj: "11222333000181"});
    expect(d.fleet).toEqual({vehicles: 1, drivers: 1});
    expect((await h.getIncentiveDossier(rq("C1", {months: 99}))).period.months).toBe(12);
  });

  const okReq = {incentiveIds: ["lei_do_bem", "fomento"], contactName: "Ana Souza", phone: "(11) 98232-3459", message: "Queremos entender.", consent: true};

  test("pedido de apoio exige consentimento, tema, nome e telefone", async () => {
    const {h} = setup();
    await expect(h.requestIncentiveSupport(rq("C1", {...okReq, consent: false}))).rejects.toMatchObject({code: "failed-precondition"});
    await expect(h.requestIncentiveSupport(rq("C1", {...okReq, incentiveIds: []}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.requestIncentiveSupport(rq("C1", {...okReq, incentiveIds: ["inexistente"]}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.requestIncentiveSupport(rq("C1", {...okReq, contactName: "A"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.requestIncentiveSupport(rq("C1", {...okReq, phone: "123"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.requestIncentiveSupport(rq("D1", okReq))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("pedido grava empresa, perfil e avaliação; limite de pedidos por dia", async () => {
    const {db, h} = setup();
    await h.saveIncentiveProfile(rq("C1", {profile: base}));
    const r = await h.requestIncentiveSupport(rq("C1", okReq));
    const saved = db.read(`incentive_requests/${r.requestId}`);
    expect(saved).toMatchObject({companyId: "C1", companyName: "TransLog", cnpj: "11222333000181", status: "new", consent: true, phone: "11982323459"});
    expect(saved.assessment).toHaveLength(6);
    for (let i = 1; i < MAX_REQUESTS_PER_DAY; i++) await h.requestIncentiveSupport(rq("C1", okReq));
    await expect(h.requestIncentiveSupport(rq("C1", okReq))).rejects.toMatchObject({code: "resource-exhausted"});
    clock.t += DAY + 1;
    await expect(h.requestIncentiveSupport(rq("C1", okReq))).resolves.toBeTruthy();
  });

  test("admin atualiza o status; outros não", async () => {
    const {db, h} = setup();
    const r = await h.requestIncentiveSupport(rq("C1", okReq));
    await expect(h.adminUpdateIncentiveRequest(rq("C1", {requestId: r.requestId, status: "closed"}))).rejects.toMatchObject({code: "permission-denied"});
    await expect(h.adminUpdateIncentiveRequest(rq("ADM", {requestId: r.requestId, status: "xx"}))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(h.adminUpdateIncentiveRequest(rq("ADM", {requestId: "nada", status: "closed"}))).rejects.toMatchObject({code: "not-found"});
    await h.adminUpdateIncentiveRequest(rq("ADM", {requestId: r.requestId, status: "contacted", note: "Liguei"}));
    expect(db.read(`incentive_requests/${r.requestId}`)).toMatchObject({status: "contacted", note: "Liguei", updatedBy: "ADM"});
  });
});
