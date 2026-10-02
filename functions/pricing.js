// functions/pricing.js
//
// Cálculo de preço do B2Y Coin — nunca hardcoded. O custo do crédito vem
// de configuração atualizável (hoje manual, futuramente puxado direto da
// API do fornecedor certificado). Preço de compensação (o que quem
// compensa paga) e payout do elétrico (o que quem gera recebe) são
// calculados a partir desse valor + margem definida pela plataforma.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const db = getFirestore();
const CONFIG_PATH = "platform_config/carbon_pricing";

// Quanto CO2 (em kg) equivale a 1 B2Y Coin — decisão de negócio, fixa aqui.
const KG_CO2_PER_COIN = 1;

async function requireAdmin(uid) {
  const userDoc = await db.collection("users").doc(uid).get();
  if (!userDoc.exists || userDoc.data().isAdmin !== true) {
    throw new HttpsError(
        "permission-denied",
        "Apenas administradores podem alterar o preço do carbono."
    );
  }
}

/**
 * Atualiza a configuração de preço — chamado manualmente pelo admin hoje;
 * quando a API do fornecedor estiver conectada, uma função agendada
 * substitui essa chamada manual, escrevendo no mesmo documento.
 */
exports.updateCarbonPricing = onCall(
    {region: "southamerica-east1"},
    async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");
  await requireAdmin(request.auth.uid);

  const {
    creditCostPerKgUSD,
    exchangeRateUSDBRL,
    platformMarginPercent,
    electricPayoutPercent,
    source,
  } = request.data;

  if (typeof creditCostPerKgUSD !== "number" || creditCostPerKgUSD <= 0) {
    throw new HttpsError("invalid-argument", "creditCostPerKgUSD inválido.");
  }
  if (typeof exchangeRateUSDBRL !== "number" || exchangeRateUSDBRL <= 0) {
    throw new HttpsError("invalid-argument", "exchangeRateUSDBRL inválido.");
  }

  await db.doc(CONFIG_PATH).set(
      {
        creditCostPerKgUSD,
        exchangeRateUSDBRL,
        platformMarginPercent: platformMarginPercent ?? 20,
        electricPayoutPercent: electricPayoutPercent ?? 60,
        source: source || "manual",
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      },
      {merge: true}
  );

  return {success: true};
});

/**
 * Calcula o preço atual — sempre no servidor, nunca confiando em valor
 * vindo do app. Retorna o preço de compensação (quem compra pra
 * compensar) e o payout do elétrico (quem gerou o coin), calculados a
 * partir da mesma configuração.
 */
exports.getCurrentCoinPrice = onCall(
    {region: "southamerica-east1"},
    async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");

  const snap = await db.doc(CONFIG_PATH).get();
  if (!snap.exists) {
    throw new HttpsError(
        "failed-precondition",
        "Preço de carbono ainda não configurado. Rode updateCarbonPricing primeiro."
    );
  }
  const cfg = snap.data();

  const creditCostPerKgBRL = cfg.creditCostPerKgUSD * cfg.exchangeRateUSDBRL;
  const creditCostPerCoin = creditCostPerKgBRL * KG_CO2_PER_COIN;
  const compensationPricePerCoin =
    creditCostPerCoin * (1 + cfg.platformMarginPercent / 100);
  const electricPayoutPerCoin =
    compensationPricePerCoin * (cfg.electricPayoutPercent / 100);

  return {
    kgCo2PerCoin: KG_CO2_PER_COIN,
    creditCostPerCoin: Number(creditCostPerCoin.toFixed(4)),
    compensationPricePerCoin: Number(compensationPricePerCoin.toFixed(4)),
    electricPayoutPerCoin: Number(electricPayoutPerCoin.toFixed(4)),
    platformMarginPercent: cfg.platformMarginPercent,
    lastUpdatedAt: cfg.updatedAt,
    source: cfg.source,
  };
});
