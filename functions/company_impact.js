// functions/company_impact.js
//
// Compensação com B2Y Coin, Selo Verde e ranking de empresas.
//
// Regra única de impacto (usada pelo selo e pelo ranking, para os dois nunca
// divergirem): CO₂ evitado (créditos de viagens elétricas da empresa) +
// CO₂ compensado com B2Y Coin. A compensação conta quando foi feita pela conta
// da empresa (userId) OU por um motorista em nome dela (companyId).
//
// A lógica fica em createImpactHandlers(deps) (testável com banco falso);
// createImpactFunctions(deps) só embrulha cada handler em onCall.

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {isApproved} = require("./fleet_core");

const GREEN_SEAL_MIN_CO2_KG = 10000;
const GREEN_SEAL_MIN_MONITORED_DAYS = 90;
const COMPANY_TREE_KG_PER_TREE = 22.0;
const DAY_MS = 24 * 3600 * 1000;

function toMs(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (v instanceof Date) return v.getTime();
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v.seconds === "number") return v.seconds * 1000;
  return null;
}

// Regra: quem dirige a serviço de uma empresa (motorista próprio ou terceiro)
// não compensa por conta própria. A emissão da viagem já entra nos indicadores
// da empresa e a compensação é feita pelo gestor. O terceiro faz uma rota
// contratada pela empresa, então vale a mesma regra; troque para true para
// liberar o terceiro (e a mesma chave em lib/providers/user_provider.dart).
const THIRD_PARTY_CAN_OFFSET = false;

function createImpactHandlers(deps) {
  const {db, FieldValue} = deps;
  const nowFn = deps.now || (() => Date.now());

  function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    return request.auth.uid;
  }

  async function resolveCompanyId(userId) {
    const ownDoc = await db.collection("users").doc(userId).get();
    const ownData = ownDoc.exists ? ownDoc.data() : {};
    if (ownData.accountType === "PJ") return userId;
    if (ownData.companyId) return ownData.companyId;
    return null;
  }

  // ------------------------------------------------------------ compensação

  async function compensateCo2WithCoins(request) {
    const userId = requireAuth(request);
    const {co2ToOffset, tripId} = request.data || {};
    const coinsNeeded = Math.round(Number(co2ToOffset) * 10000) / 10000;
    if (!coinsNeeded || coinsNeeded <= 0 || !Number.isFinite(coinsNeeded)) {
      throw new HttpsError("invalid-argument", "co2ToOffset inválido.");
    }

    const ownSnap = await db.collection("users").doc(userId).get();
    const own = ownSnap.exists ? ownSnap.data() : {};
    if (own.accountType !== "PJ" && own.companyId) {
      const third = own.driverType === "third_party";
      if (!(third && THIRD_PARTY_CAN_OFFSET)) {
        throw new HttpsError("permission-denied",
            "A compensação é feita pela sua empresa, no Cockpit da Frota. As emissões das suas viagens já entram nos indicadores da empresa.");
      }
    }

    const walletRef = db.collection("wallets").doc(userId);
    const offsetCompanyId = await resolveCompanyId(userId);

    return db.runTransaction(async (transaction) => {
      const walletSnap = await transaction.get(walletRef);
      if (!walletSnap.exists) throw new HttpsError("not-found", "Carteira não encontrada.");
      const balance = Number(walletSnap.data().balance || 0);
      if (balance < coinsNeeded) throw new HttpsError("failed-precondition", "Saldo de B2Y Coins insuficiente.");

      transaction.update(walletRef, {balance: FieldValue.increment(-coinsNeeded)});

      const offsetRef = db.collection("carbon_offsets").doc();
      transaction.set(offsetRef, {
        userId, offsetAmountKg: coinsNeeded, coinsUsed: coinsNeeded,
        method: "b2y_coins", tripId: tripId || null, createdAt: FieldValue.serverTimestamp(),
        ...(offsetCompanyId ? {companyId: offsetCompanyId} : {}),
      });

      const txRef = db.collection("users").doc(userId).collection("transactions").doc();
      transaction.set(txRef, {
        userId, amount: -coinsNeeded, type: "carbon_offset",
        description: `Compensação de ${coinsNeeded.toFixed(2)} kg de CO₂`, createdAt: FieldValue.serverTimestamp(),
      });

      return {success: true, coinsUsed: coinsNeeded};
    });
  }

  // ---------------------------------------------------------------- impacto

  // Compensações de uma empresa: da própria conta + feitas pelos motoristas.
  async function companyOffsets(companyId) {
    const col = db.collection("carbon_offsets");
    const [byUser, byCompany] = await Promise.all([
      col.where("userId", "==", companyId).get(),
      col.where("companyId", "==", companyId).get(),
    ]);
    const seen = new Map();
    for (const d of [...byUser.docs, ...byCompany.docs]) seen.set(d.id, d.data());
    return [...seen.values()];
  }

  async function companyAvoidedKg(companyId) {
    const snap = await db.collection("trips").where("companyId", "==", companyId).get();
    return snap.docs.reduce((acc, d) => (isApproved(d.data()) ? acc + Number(d.data().co2SavedKg || 0) : acc), 0);
  }

  function qualifyingArea(areas, nowMs) {
    for (const area of areas) {
      const created = toMs(area.createdAt);
      if (area.totalAlertsFound === 0 && area.lastCheckedAt && created !== null &&
          (nowMs - created) / DAY_MS >= GREEN_SEAL_MIN_MONITORED_DAYS) {
        return area;
      }
    }
    return null;
  }

  async function checkGreenSealEligibility(request) {
    const uid = requireAuth(request);
    const data = request.data || {};
    const targetCompanyId = data.companyId || uid;
    if (targetCompanyId !== uid && !(request.auth.token && request.auth.token.admin === true)) {
      throw new HttpsError("permission-denied", "Sem permissão pra consultar essa empresa.");
    }

    const [offsets, avoidedKg] = await Promise.all([companyOffsets(targetCompanyId), companyAvoidedKg(targetCompanyId)]);
    const offsetKg = offsets.reduce((a, o) => a + Number(o.offsetAmountKg || 0), 0);
    const totalCo2Kg = offsetKg + avoidedKg;
    const meetsCo2Criteria = totalCo2Kg >= GREEN_SEAL_MIN_CO2_KG;

    const areasSnap = await db.collection("forest_areas").where("companyId", "==", targetCompanyId).get();
    const area = qualifyingArea(areasSnap.docs.map((d) => d.data()), nowFn());

    return {
      isEligible: meetsCo2Criteria && !!area,
      totalCo2Kg,
      offsetKg,
      avoidedKg,
      meetsCo2Criteria,
      co2ThresholdKg: GREEN_SEAL_MIN_CO2_KG,
      hasQualifyingArea: !!area,
      qualifyingAreaName: area ? area.name : null,
      monitoredDaysThreshold: GREEN_SEAL_MIN_MONITORED_DAYS,
    };
  }

  async function getCompanyImpactRanking(request) {
    requireAuth(request);

    const companiesSnap = await db.collection("users").where("accountType", "==", "PJ").get();
    if (companiesSnap.empty) return {ranking: []};

    const companyIds = companiesSnap.docs.map((d) => d.id);
    const companyNames = {};
    const companyIdSet = new Set(companyIds);
    for (const doc of companiesSnap.docs) companyNames[doc.id] = doc.data().fullName || "Empresa";

    const impact = {};
    for (const id of companyIds) impact[id] = {co2SavedKg: 0, offsetKg: 0};

    // "in" aceita no máximo 30 valores por consulta.
    for (let i = 0; i < companyIds.length; i += 30) {
      const batch = companyIds.slice(i, i + 30);
      const [tripsSnap, byUser, byCompany] = await Promise.all([
        db.collection("trips").where("companyId", "in", batch).get(),
        db.collection("carbon_offsets").where("userId", "in", batch).get(),
        db.collection("carbon_offsets").where("companyId", "in", batch).get(),
      ]);
      for (const doc of tripsSnap.docs) {
        const t = doc.data();
        if (impact[t.companyId] && isApproved(t)) impact[t.companyId].co2SavedKg += Number(t.co2SavedKg || 0);
      }
      const seen = new Set();
      for (const doc of [...byUser.docs, ...byCompany.docs]) {
        if (seen.has(doc.id)) continue;
        seen.add(doc.id);
        const o = doc.data();
        const owner = companyIdSet.has(o.companyId) ? o.companyId : o.userId;
        if (impact[owner]) impact[owner].offsetKg += Number(o.offsetAmountKg || 0);
      }
    }

    const areasSnap = await db.collection("forest_areas").get();
    const areasByCompany = new Map();
    for (const doc of areasSnap.docs) {
      const a = doc.data();
      if (!a.companyId || !impact[a.companyId]) continue;
      if (!areasByCompany.has(a.companyId)) areasByCompany.set(a.companyId, []);
      areasByCompany.get(a.companyId).push(a);
    }

    const nowMs = nowFn();
    const ranking = companyIds.map((id) => {
      const totalCo2Kg = impact[id].co2SavedKg + impact[id].offsetKg;
      const hasGreenSeal = totalCo2Kg >= GREEN_SEAL_MIN_CO2_KG &&
          !!qualifyingArea(areasByCompany.get(id) || [], nowMs);
      return {
        companyId: id,
        companyName: companyNames[id],
        totalCo2Kg,
        treesEquivalent: Math.floor(totalCo2Kg / COMPANY_TREE_KG_PER_TREE),
        treesExact: Math.round((totalCo2Kg / COMPANY_TREE_KG_PER_TREE) * 100) / 100,
        hasGreenSeal,
      };
    }).filter((c) => c.totalCo2Kg > 0)
        .sort((a, b) => b.totalCo2Kg - a.totalCo2Kg)
        .slice(0, 20);

    return {ranking};
  }

  return {compensateCo2WithCoins, checkGreenSealEligibility, getCompanyImpactRanking};
}

function createImpactFunctions(deps) {
  const h = createImpactHandlers(deps);
  const opts = {region: "southamerica-east1"};
  return {
    compensateCo2WithCoins: onCall(opts, (req) => h.compensateCo2WithCoins(req)),
    checkGreenSealEligibility: onCall(opts, (req) => h.checkGreenSealEligibility(req)),
    getCompanyImpactRanking: onCall(opts, (req) => h.getCompanyImpactRanking(req)),
  };
}

module.exports = {
  createImpactHandlers, createImpactFunctions,
  GREEN_SEAL_MIN_CO2_KG, GREEN_SEAL_MIN_MONITORED_DAYS, COMPANY_TREE_KG_PER_TREE,
};
