// functions/segments.js
//
// Segmentos de uso do usuário: vehicle (veículos/frota), construction (obras), forest (área de mata), flight (voos), recycling (reciclagem), inventory (inventário de emissões da empresa), bank (demonstração do extrato de carbono para bancos), finance (financiamento sustentável: dossiê de provas para crédito verde), project (projetos de carbono: estruturar, pedir documentos, controlar e entregar o projeto).
// Guardados em users/{uid}.segments. Leitura e escrita passam por aqui para não depender das regras do Firestore.
// Se a conta ainda não tem segmentos, deriva da escolha de jornada feita no cadastro
// (users/{uid}.discoveryData.initialJourneySelection).

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

if (!admin.apps.length) {
  admin.initializeApp();
}
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

const VALID_SEGMENTS = ["vehicle", "construction", "forest", "flight", "recycling", "inventory", "bank", "finance", "project"];

// Jornadas do cadastro -> segmentos do app.
const JOURNEY_TO_SEGMENT = {
  dirigir_ganhar: "vehicle",
  empresas_frota: "vehicle",
  area_de_mata: "forest",
  obras_construcao: "construction",
  viagens_aereas: "flight",
  reciclagem: "recycling",
  empresas_inventario: "inventory",
  projetos_carbono: "project",
  banco_extrato: "bank",
  financiamento: "finance",
};

function segmentsFromJourneys(journeys) {
  if (!Array.isArray(journeys)) {
    return [];
  }
  const found = new Set();
  journeys.forEach((journey) => {
    if (Object.prototype.hasOwnProperty.call(JOURNEY_TO_SEGMENT, journey)) {
      found.add(JOURNEY_TO_SEGMENT[journey]);
    }
  });
  return VALID_SEGMENTS.filter((key) => found.has(key));
}

exports.getUserSegments = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Faça login para continuar.");
  }
  const ref = db.collection("users").doc(request.auth.uid);
  const snap = await ref.get();
  const data = snap.exists ? snap.data() : {};

  const stored = Array.isArray(data.segments) ?
    VALID_SEGMENTS.filter((key) => data.segments.includes(key)) :
    [];
  if (stored.length > 0) {
    return {segments: stored};
  }

  // Motorista cadastrado por uma empresa (PF com companyId de outra conta):
  // entra direto na jornada de veículos, sem passar pelo seletor de segmentos.
  if (data.companyId && data.companyId !== request.auth.uid && data.accountType !== "PJ") {
    await ref.set({
      segments: ["vehicle"],
      segmentsUpdatedAt: FieldValue.serverTimestamp(),
      segmentsSource: "company_driver",
    }, {merge: true});
    return {segments: ["vehicle"]};
  }

  const discovery = data.discoveryData || {};
  const derived = segmentsFromJourneys(discovery.initialJourneySelection);
  if (derived.length > 0) {
    await ref.set({
      segments: derived,
      segmentsUpdatedAt: FieldValue.serverTimestamp(),
      segmentsSource: "signup_journey",
    }, {merge: true});
    return {segments: derived};
  }

  return {segments: []};
});

exports.setUserSegments = onCall({region: "southamerica-east1"}, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Faça login para continuar.");
  }
  const raw = request.data && request.data.segments;
  if (!Array.isArray(raw) || raw.length > VALID_SEGMENTS.length) {
    throw new HttpsError("invalid-argument", "Seleção inválida.");
  }
  if (raw.some((key) => !VALID_SEGMENTS.includes(key))) {
    throw new HttpsError("invalid-argument", "Segmento desconhecido.");
  }
  const segments = VALID_SEGMENTS.filter((key) => raw.includes(key));
  if (segments.length === 0) {
    throw new HttpsError("invalid-argument", "Escolha ao menos uma opção.");
  }
  await db.collection("users").doc(request.auth.uid).set({
    segments,
    segmentsUpdatedAt: FieldValue.serverTimestamp(),
  }, {merge: true});
  return {segments};
});
