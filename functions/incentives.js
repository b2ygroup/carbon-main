// functions/incentives.js
//
// Hub de incentivos e benefícios para empresas.
//  - getIncentiveHub: catálogo + perfil salvo + avaliação + prontidão dos dados
//  - saveIncentiveProfile: valida o questionário, salva e devolve a avaliação
//  - getIncentiveDossier: dossiê de evidências da frota (números reais do app)
//  - requestIncentiveSupport: pedido de diagnóstico à B2Y (com consentimento)
//  - adminUpdateIncentiveRequest: atendimento do pedido pelo admin
//
// Honestidade: a avaliação é uma ORIENTAÇÃO, nunca uma promessa. Nenhum
// resultado diz "você tem direito"; os status são "vale avaliar", "depende de
// projeto", "improvável" ou "não se aplica". Não citamos valores de editais.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {isApproved} = require("./fleet_core");
const {CATALOG_VERSION, LEGAL_NOTICE, INCENTIVES, VALUE_ITEMS, WHY_MEASURE} = require("./incentives_catalog");

const DAY_MS = 24 * 3600 * 1000;
const REGIMES = ["lucro_real", "lucro_presumido", "simples", "nao_sei"];
const SIZES = ["micro", "pequena", "media", "grande", "nao_sei"];
const YESNO = ["sim", "nao", "nao_sei"];
const RND = ["sim", "planejo", "nao"];
const ACTIVITIES = ["frota", "industria", "reciclagem", "area_ambiental", "obras", "outro"];
const RECYCLING_ROLES = ["nenhum", "patrocinar", "proponente"];
const CARBON_INTEREST = ["nenhum", "compensar", "projeto"];
const UFS = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO"];
const REQUEST_STATUS = ["new", "contacted", "in_progress", "closed"];
const MAX_REQUESTS_PER_DAY = 3;

const STATUS_LABEL = {
  avaliar: "Vale avaliar",
  depende: "Depende de projeto",
  improvavel: "Improvável para o seu perfil",
  nao_se_aplica: "Não se aplica ao seu perfil",
};

function toMs(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (v instanceof Date) return v.getTime();
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v.seconds === "number") return v.seconds * 1000;
  return null;
}

function oneOf(v, list, field) {
  if (!list.includes(v)) throw new HttpsError("invalid-argument", `Resposta inválida em "${field}".`);
  return v;
}

// -------------------------------------------------------------- questionário

function sanitizeProfile(raw) {
  const d = raw && typeof raw === "object" ? raw : {};
  const acts = Array.isArray(d.activities) ? d.activities : [];
  const activities = [...new Set(acts.map(String))];
  for (const a of activities) oneOf(a, ACTIVITIES, "atividades");
  const stateRaw = String(d.state || "").toUpperCase().trim();
  if (stateRaw && !UFS.includes(stateRaw)) throw new HttpsError("invalid-argument", "Estado inválido.");
  return {
    taxRegime: oneOf(d.taxRegime, REGIMES, "regime tributário"),
    size: oneOf(d.size, SIZES, "porte"),
    state: stateRaw,
    taxRegular: oneOf(d.taxRegular, YESNO, "regularidade fiscal"),
    hasRnD: oneOf(d.hasRnD, RND, "projeto de pesquisa e desenvolvimento"),
    activities,
    recyclingRole: oneOf(d.recyclingRole || "nenhum", RECYCLING_ROLES, "reciclagem"),
    carbonInterest: oneOf(d.carbonInterest || "nenhum", CARBON_INTEREST, "carbono"),
  };
}

function result(id, status, reasons, missing = []) {
  return {id, status, statusLabel: STATUS_LABEL[status], reasons, missing};
}

// Avaliação por regras simples e explicáveis. Cada resultado diz o porquê.
function assessIncentives(p) {
  const out = [];
  const lucroReal = p.taxRegime === "lucro_real";
  const regimeIncerto = p.taxRegime === "nao_sei";

  // Lei do Bem
  if (p.taxRegime === "simples" || p.taxRegime === "lucro_presumido") {
    out.push(result("lei_do_bem", "improvavel", ["A Lei do Bem exige empresa tributada pelo lucro real."]));
  } else if (regimeIncerto) {
    out.push(result("lei_do_bem", "depende", ["O benefício só vale para lucro real."], ["Confirmar o regime tributário com o contador."]));
  } else if (p.taxRegular === "nao") {
    out.push(result("lei_do_bem", "improvavel", ["Exige regularidade fiscal."], ["Regularizar a situação fiscal."]));
  } else if (p.hasRnD === "sim") {
    const missing = p.taxRegular === "nao_sei" ? ["Confirmar a regularidade fiscal."] : [];
    out.push(result("lei_do_bem", "avaliar", ["Lucro real e projeto de PD&I em andamento: vale um diagnóstico tributário."], missing));
  } else if (p.hasRnD === "planejo") {
    out.push(result("lei_do_bem", "depende", ["Há projeto planejado; o incentivo vem dos gastos de PD&I comprovados."], ["Estruturar o projeto e a contabilidade por projeto."]));
  } else {
    out.push(result("lei_do_bem", "improvavel",
        ["Sem projeto de PD&I qualificável não há o que incentivar. A licença do app sozinha não conta."],
        ["Um projeto de pesquisa e desenvolvimento tecnológico."]));
  }

  // LIR
  if (p.recyclingRole === "nenhum") {
    out.push(result("lir", "nao_se_aplica", ["Você não indicou interesse em patrocinar nem em propor projeto de reciclagem."]));
  } else if (p.recyclingRole === "proponente") {
    out.push(result("lir", "depende",
        ["Como proponente, o projeto precisa ser aprovado e habilitado; a B2Y pode apoiar com rastreabilidade (MTR e CDF)."],
        ["Projeto de reciclagem aprovado pelo Ministério do Meio Ambiente."]));
  } else if (lucroReal) {
    out.push(result("lir", "avaliar",
        ["Lucro real e interesse em patrocinar: dedução de até 1% do imposto de renda devido em projeto habilitado."],
        ["Escolher um projeto habilitado e validar o limite com o contador."]));
  } else if (regimeIncerto) {
    out.push(result("lir", "depende", ["A dedução vale para lucro real."], ["Confirmar o regime tributário com o contador."]));
  } else {
    out.push(result("lir", "improvavel", ["A dedução para patrocinadores vale para empresas tributadas pelo lucro real."]));
  }

  // PSA
  if (p.activities.includes("area_ambiental")) {
    out.push(result("psa", "depende",
        ["Você tem área ambiental. A remuneração depende de programa ou contrato elegível — não é automática."],
        ["Programa de PSA aberto na sua região.", "Documentos da área e monitoramento ativo."]));
  } else {
    out.push(result("psa", "nao_se_aplica", ["Você não indicou área de conservação ou recuperação."]));
  }

  // Mercado de carbono
  if (p.carbonInterest === "projeto") {
    out.push(result("carbono", "depende",
        ["Crédito só nasce de projeto com metodologia, linha de base, verificação e registro. Medir emissões não gera crédito."],
        ["Projeto de redução ou remoção com metodologia reconhecida.", "Verificação independente."]));
  } else if (p.carbonInterest === "compensar") {
    out.push(result("carbono", "nao_se_aplica",
        ["Seu interesse é compensar emissões. Para isso, use a Compensação certificada do app (cotação sem custo antes do aceite)."]));
  } else {
    out.push(result("carbono", "improvavel", ["Sem projeto de redução ou remoção, não há crédito de carbono a gerar."]));
  }

  // Fomento (PIPE-FAPESP / Finep)
  const sp = p.state === "SP";
  const small = p.size === "micro" || p.size === "pequena";
  if (p.hasRnD === "nao") {
    out.push(result("fomento", "improvavel", ["Fomento apoia projeto de pesquisa e inovação; sem projeto, não há o que submeter."]));
  } else if (p.hasRnD === "sim" && sp && small) {
    out.push(result("fomento", "avaliar",
        ["Pequena empresa em São Paulo com projeto de P&D: vale acompanhar o PIPE-FAPESP e as chamadas da Finep."],
        ["Pesquisador responsável, orçamento e cronograma.", "Conferir prazo e regulamento do edital vigente."]));
  } else {
    out.push(result("fomento", "depende",
        ["Há projeto de inovação, mas a elegibilidade depende de porte, sede e do edital aberto no momento."],
        ["Conferir o edital vigente (Finep ou FAPESP) antes de qualquer promessa."]));
  }

  // Benefícios estaduais para veículos elétricos (IPVA)
  if (p.activities.includes("frota")) {
    out.push(result("ipva_eletricos", "depende",
        ["Vários estados têm isenção ou alíquota reduzida de IPVA para elétricos, com regras, tetos de valor e prazos próprios. Em alguns casos o benefício não vale para pessoa jurídica."],
        ["Confirmar na Sefaz do seu estado se vale para CNPJ e para o tipo de veículo."]));
  } else {
    out.push(result("ipva_eletricos", "nao_se_aplica", ["Você não indicou frota de veículos."]));
  }

  return out;
}

// ----------------------------------------------------------------- prontidão

function readinessChecks({vehicles, drivers, trips, offsets, now}) {
  const since = now - 90 * DAY_MS;
  const recent = trips.filter((t) => (toMs(t.endTime) ?? 0) >= since);
  const withProof = recent.filter((t) => t.plateImageURL && t.odometerStartImageURL && t.odometerEndImageURL);
  const flagged = recent.filter((t) => t.flaggedForReview === true);
  const firstMs = trips.reduce((m, t) => {
    const ms = toMs(t.endTime);
    return ms !== null && (m === null || ms < m) ? ms : m;
  }, null);
  const pct = (a, b) => (b > 0 ? Math.round((a / b) * 100) : 0);
  const offsetKg = offsets.reduce((a, o) => a + Number(o.offsetAmountKg || 0), 0);

  const checks = [
    {id: "frota", label: "Frota cadastrada", ok: vehicles > 0, detail: `${vehicles} veículo(s)`},
    {id: "motoristas", label: "Motoristas vinculados", ok: drivers > 0, detail: `${drivers} motorista(s)`},
    {id: "viagens", label: "Viagens registradas nos últimos 90 dias", ok: recent.length > 0, detail: `${recent.length} viagem(ns)`},
    {id: "prova", label: "Viagens com prova (foto da placa e do hodômetro)", ok: recent.length > 0 && pct(withProof.length, recent.length) >= 80,
      detail: recent.length ? `${pct(withProof.length, recent.length)}% com prova (meta: 80%)` : "sem viagens ainda"},
    {id: "historico", label: "Histórico de 3 meses ou mais", ok: firstMs !== null && now - firstMs >= 90 * DAY_MS,
      detail: firstMs === null ? "sem histórico ainda" : `desde ${new Date(firstMs).toISOString().slice(0, 10)}`},
    {id: "revisao", label: "Poucas viagens para revisar", ok: recent.length > 0 && pct(flagged.length, recent.length) < 10,
      detail: recent.length ? `${pct(flagged.length, recent.length)}% sinalizadas (meta: menos de 10%)` : "sem viagens ainda"},
    {id: "compensacao", label: "Compensação registrada", ok: offsetKg > 0, detail: offsetKg > 0 ? `${Math.round(offsetKg)} kg compensados` : "nenhuma ainda"},
  ];
  return {checks, okCount: checks.filter((c) => c.ok).length, total: checks.length};
}

// -------------------------------------------------------------------- dossiê

function monthKey(ms) {
  const d = new Date(ms);
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
}

function buildDossier({trips, offsets, vehicles, drivers, company, months, now, companyId}) {
  const since = now - months * 30 * DAY_MS;
  const inRange = trips.filter((t) => {
    const ms = toMs(t.endTime);
    return ms !== null && ms >= since && ms <= now + DAY_MS;
  });
  const offsetsIn = offsets.filter((o) => {
    const ms = toMs(o.createdAt);
    return ms !== null && ms >= since;
  });

  const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;
  const totals = {trips: 0, km: 0, co2EmittedKg: 0, co2SavedKg: 0, offsetKg: 0};
  const byMonth = new Map();
  const byType = new Map();
  const byDriverType = {own: 0, third_party: 0};
  const slot = (m) => {
    if (!byMonth.has(m)) byMonth.set(m, {month: m, trips: 0, km: 0, co2EmittedKg: 0, co2SavedKg: 0, offsetKg: 0});
    return byMonth.get(m);
  };
  let withProof = 0;
  let flagged = 0;
  let withRoute = 0;
  // Escopo (indicativo): veículo de propriedade da empresa = Escopo 1 (combustão
  // móvel); veículo de motorista/terceiro = Escopo 3 (transporte contratado).
  const ownerById = new Map(vehicles.map((v) => [v.id, v.userId]));
  const scopes = {scope1Kg: 0, scope3Kg: 0};
  const byVehicle = new Map();

  for (const t of inRange) {
    const km = Number(t.distanceKm || 0);
    const em = Number(t.co2EmittedKg || 0);
    const sv = Number(t.co2SavedKg || 0);
    totals.trips++; totals.km += km; totals.co2EmittedKg += em; totals.co2SavedKg += sv;
    const m = slot(monthKey(toMs(t.endTime)));
    m.trips++; m.km += km; m.co2EmittedKg += em; m.co2SavedKg += sv;
    const typ = t.vehicleType || "desconhecido";
    if (!byType.has(typ)) byType.set(typ, {vehicleType: typ, trips: 0, km: 0, co2EmittedKg: 0});
    const b = byType.get(typ);
    b.trips++; b.km += km; b.co2EmittedKg += em;
    byDriverType[t.driverType === "third_party" ? "third_party" : "own"]++;
    const ownerId = ownerById.get(t.vehicleId);
    if (companyId && ownerId && ownerId !== companyId) scopes.scope3Kg += em;
    else scopes.scope1Kg += em;
    const vk = t.vehicleId || t.licensePlate || "?";
    if (!byVehicle.has(vk)) byVehicle.set(vk, {vehicleId: t.vehicleId || null, licensePlate: t.licensePlate || null, name: t.vehicleName || null, trips: 0, km: 0, co2EmittedKg: 0});
    const bv = byVehicle.get(vk);
    bv.trips++; bv.km += km; bv.co2EmittedKg += em;
    if (t.plateImageURL && t.odometerStartImageURL && t.odometerEndImageURL) withProof++;
    if (t.flaggedForReview === true) flagged++;
    if (Array.isArray(t.routePoints) && t.routePoints.length >= 2) withRoute++;
  }
  for (const o of offsetsIn) {
    const kg = Number(o.offsetAmountKg || 0);
    totals.offsetKg += kg;
    slot(monthKey(toMs(o.createdAt))).offsetKg += kg;
  }

  const pct = (a) => (totals.trips > 0 ? round((a / totals.trips) * 100, 1) : 0);
  const fix = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, typeof v === "number" ? round(v) : v]));
  return {
    company,
    period: {months, fromMs: since, toMs: now},
    fleet: {vehicles: vehicles.length, drivers: drivers.length},
    totals: fix({...totals, netKg: totals.co2EmittedKg - totals.offsetKg}),
    byMonth: [...byMonth.values()].sort((a, b) => a.month.localeCompare(b.month)).map(fix),
    byVehicleType: [...byType.values()].sort((a, b) => b.co2EmittedKg - a.co2EmittedKg).map(fix),
    byDriverType,
    scopes: fix(scopes),
    byVehicle: [...byVehicle.values()].sort((a, b) => b.co2EmittedKg - a.co2EmittedKg).slice(0, 5).map(fix),
    co2PerKm: totals.km > 0 ? round(totals.co2EmittedKg / totals.km, 3) : 0,
    quality: {
      tripsWithProofPct: pct(withProof), flaggedPct: pct(flagged), withRoutePct: pct(withRoute),
    },
    method: [
      "Distância calculada por GPS no servidor e conferida com o hodômetro fotografado no início e no fim da viagem.",
      "Emissões = distância × fator de emissão do tipo de veículo (fatores em validação).",
      "Cada viagem guarda foto da placa e do hodômetro, rota e horário; viagens com divergência ficam sinalizadas para revisão.",
      "Compensações com B2Y Coin são créditos de uso interno da plataforma e não são créditos de carbono certificados.",
    ],
    disclaimers: [
      "Documento gerado pela plataforma B2Y Carbon a partir dos registros da própria empresa.",
      "A B2Y Carbon não é certificadora, auditora nem originadora de créditos de carbono.",
      "Este dossiê organiza evidências; não é relatório auditado nem conforme ao GHG Protocol por si só, e não garante nenhum incentivo ou benefício.",
    ],
    catalogVersion: CATALOG_VERSION,
    generatedAtMs: now,
  };
}

// ---------------------------------------------------------------- insights
// Leitura simples dos números para a empresa entender "quanto polui, de onde
// vem e o que fazer". Só afirma o que os dados mostram.
function buildInsights(d) {
  const out = [];
  if (d.totals.trips === 0) {
    return [{id: "sem_dados", kind: "start", text: "Ainda não há viagens registradas. Cadastre os veículos, vincule os motoristas e faça as primeiras viagens: é a partir delas que a empresa passa a saber quanto emite."}];
  }
  const total = d.totals.co2EmittedKg;
  const top = d.byVehicle[0];
  if (top && total > 0 && d.byVehicle.length > 1) {
    const share = Math.round((top.co2EmittedKg / total) * 100);
    if (share >= 30) {
      out.push({id: "top_veiculo", kind: "reduce", text: `${top.licensePlate || top.name || "Um veículo"} responde por ${share}% das emissões do período. É por onde reduzir primeiro (rota, carga, manutenção ou troca).`});
    }
  }
  if (d.totals.netKg > 0) {
    out.push({id: "compensar", kind: "offset", text: `Falta compensar ${Math.round(d.totals.netKg)} kg de CO₂ do período. Dá para compensar com B2Y Coin (crédito de uso interno) ou cotar crédito certificado.`});
  } else if (total > 0) {
    out.push({id: "coberto", kind: "ok", text: "A compensação registrada cobre as emissões do período."});
  }
  if (d.quality.tripsWithProofPct < 80) {
    out.push({id: "prova", kind: "prove", text: `Só ${d.quality.tripsWithProofPct}% das viagens têm foto da placa e do hodômetro. Para o dado servir de evidência, a meta é 80% ou mais.`});
  }
  if (d.quality.flaggedPct >= 10) {
    out.push({id: "revisao", kind: "prove", text: `${d.quality.flaggedPct}% das viagens estão sinalizadas para revisão (hodômetro, GPS ou horário). Revise antes de usar os números como evidência.`});
  }
  if (d.scopes.scope3Kg > 0) {
    out.push({id: "escopo3", kind: "info", text: "Parte das emissões vem de veículos de motoristas ou terceiros (Escopo 3, indicativo). O enquadramento final depende do critério de controle que a empresa adotar no inventário."});
  }
  return out;
}

// ------------------------------------------------------------------ handlers

function createIncentiveHandlers(deps) {
  const {db, FieldValue} = deps;
  const nowFn = deps.now || (() => Date.now());

  function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    return request.auth.uid;
  }

  async function requireCompany(request) {
    const uid = requireAuth(request);
    const snap = await db.collection("users").doc(uid).get();
    const u = snap.exists ? snap.data() : {};
    if (u.accountType !== "PJ") {
      throw new HttpsError("permission-denied", "Disponível apenas para contas de empresa.");
    }
    return {uid, user: u};
  }

  async function requireAdmin(request) {
    const uid = requireAuth(request);
    const snap = await db.collection("users").doc(uid).get();
    if (!snap.exists || snap.data().isAdmin !== true) throw new HttpsError("permission-denied", "Apenas administradores.");
    return uid;
  }

  async function companyData(companyId) {
    const [tripsSnap, vehiclesSnap, driversSnap, byUser, byCompany] = await Promise.all([
      db.collection("trips").where("companyId", "==", companyId).limit(20000).get(),
      db.collection("vehicles").where("companyId", "==", companyId).get(),
      db.collection("users").where("companyId", "==", companyId).get(),
      db.collection("carbon_offsets").where("userId", "==", companyId).get(),
      db.collection("carbon_offsets").where("companyId", "==", companyId).get(),
    ]);
    const offsets = new Map();
    for (const d of [...byUser.docs, ...byCompany.docs]) offsets.set(d.id, d.data());
    return {
      trips: tripsSnap.docs.map((d) => d.data()).filter(isApproved),
      vehicles: vehiclesSnap.docs.map((d) => ({id: d.id, ...d.data()})),
      drivers: driversSnap.docs.map((d) => ({id: d.id, ...d.data()})).filter((d) => d.accountType !== "PJ"),
      offsets: [...offsets.values()],
    };
  }

  async function loadProfile(companyId) {
    const snap = await db.collection("incentive_profiles").doc(companyId).get();
    return snap.exists ? snap.data().profile || null : null;
  }

  async function getIncentiveHub(request) {
    const {uid} = await requireCompany(request);
    const [data, profile] = await Promise.all([companyData(uid), loadProfile(uid)]);
    const snap = await db.collection("users").doc(uid).get();
    const user = snap.exists ? snap.data() : {};
    const footprint = buildDossier({
      ...data, company: {name: user.tradeName || user.fullName || "Empresa"}, months: 12, now: nowFn(), companyId: uid,
    });
    return {
      footprint,
      insights: buildInsights(footprint),
      whyMeasure: WHY_MEASURE,
      catalogVersion: CATALOG_VERSION,
      legalNotice: LEGAL_NOTICE,
      incentives: INCENTIVES,
      valueItems: VALUE_ITEMS,
      profile,
      assessment: profile ? assessIncentives(profile) : null,
      readiness: readinessChecks({
        vehicles: data.vehicles.length, drivers: data.drivers.length, trips: data.trips, offsets: data.offsets, now: nowFn(),
      }),
    };
  }

  async function saveIncentiveProfile(request) {
    const {uid} = await requireCompany(request);
    const profile = sanitizeProfile((request.data || {}).profile);
    await db.collection("incentive_profiles").doc(uid).set({profile, updatedAt: FieldValue.serverTimestamp()});
    return {profile, assessment: assessIncentives(profile)};
  }

  async function getIncentiveDossier(request) {
    const {uid, user} = await requireCompany(request);
    const months = Number((request.data || {}).months);
    const m = [3, 6, 12].includes(months) ? months : 12;
    const data = await companyData(uid);
    return buildDossier({
      ...data,
      company: {name: user.tradeName || user.fullName || "Empresa", legalName: user.fullName || null, cnpj: user.cnpj || null},
      months: m,
      now: nowFn(),
      companyId: uid,
    });
  }

  async function requestIncentiveSupport(request) {
    const {uid, user} = await requireCompany(request);
    const d = request.data || {};
    if (d.consent !== true) {
      throw new HttpsError("failed-precondition", "É preciso autorizar o contato e o compartilhamento dos dados do pedido.");
    }
    const ids = [...new Set(Array.isArray(d.incentiveIds) ? d.incentiveIds.map(String) : [])];
    const valid = INCENTIVES.map((i) => i.id);
    if (ids.length === 0 || ids.length > 6 || ids.some((i) => !valid.includes(i))) {
      throw new HttpsError("invalid-argument", "Escolha ao menos um tema de incentivo.");
    }
    const contactName = String(d.contactName || "").trim().slice(0, 80);
    if (contactName.length < 2) throw new HttpsError("invalid-argument", "Informe o nome de quem vai conversar com a B2Y.");
    const phone = String(d.phone || "").replace(/\D/g, "");
    if (phone.length < 10 || phone.length > 13) throw new HttpsError("invalid-argument", "Informe um telefone com DDD.");
    const message = String(d.message || "").trim().slice(0, 600);

    const recent = await db.collection("incentive_requests").where("companyId", "==", uid).get();
    const dayAgo = nowFn() - DAY_MS;
    const lastDay = recent.docs.filter((x) => (toMs(x.data().createdAtMs) ?? 0) >= dayAgo).length;
    if (lastDay >= MAX_REQUESTS_PER_DAY) {
      throw new HttpsError("resource-exhausted", "Você já enviou pedidos hoje. A B2Y entra em contato em breve.");
    }

    const profile = await loadProfile(uid);
    const ref = db.collection("incentive_requests").doc();
    await ref.set({
      companyId: uid,
      companyName: user.tradeName || user.fullName || "Empresa",
      cnpj: user.cnpj || null,
      email: user.email || null,
      contactName, phone, message, incentiveIds: ids,
      profile: profile || null,
      assessment: profile ? assessIncentives(profile).map((a) => ({id: a.id, status: a.status})) : null,
      catalogVersion: CATALOG_VERSION,
      consent: true,
      status: "new",
      createdAt: FieldValue.serverTimestamp(),
      createdAtMs: nowFn(),
    });
    return {requestId: ref.id};
  }

  async function adminUpdateIncentiveRequest(request) {
    const adminUid = await requireAdmin(request);
    const d = request.data || {};
    const status = String(d.status || "");
    if (!REQUEST_STATUS.includes(status)) throw new HttpsError("invalid-argument", "Status inválido.");
    const ref = db.collection("incentive_requests").doc(String(d.requestId || "_"));
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Pedido não encontrado.");
    await ref.update({
      status, note: String(d.note || "").trim().slice(0, 500),
      updatedAt: FieldValue.serverTimestamp(), updatedBy: adminUid,
    });
    return {success: true};
  }

  return {getIncentiveHub, saveIncentiveProfile, getIncentiveDossier, requestIncentiveSupport, adminUpdateIncentiveRequest};
}

function createIncentiveFunctions(deps) {
  const h = createIncentiveHandlers(deps);
  const opts = {region: "southamerica-east1", memory: "512MiB"};
  return {
    getIncentiveHub: onCall(opts, (r) => h.getIncentiveHub(r)),
    saveIncentiveProfile: onCall(opts, (r) => h.saveIncentiveProfile(r)),
    getIncentiveDossier: onCall(opts, (r) => h.getIncentiveDossier(r)),
    requestIncentiveSupport: onCall(opts, (r) => h.requestIncentiveSupport(r)),
    adminUpdateIncentiveRequest: onCall(opts, (r) => h.adminUpdateIncentiveRequest(r)),
  };
}

module.exports = {
  createIncentiveHandlers, createIncentiveFunctions,
  sanitizeProfile, assessIncentives, readinessChecks, buildDossier, buildInsights,
  MAX_REQUESTS_PER_DAY,
};
