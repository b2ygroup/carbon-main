// functions/vehicles.js
//
// Cadastro de veículo: cria modelos sob demanda (FIPE/digitado) e registra o
// veículo do usuário ou da empresa, com o tipo de emissão certo para a
// categoria e o combustível escolhido.
"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const vc = require("./vehicle_catalog");

const MAX_TEXT = 60;

function cleanText(v) {
  return String(v == null ? "" : v).replace(/\s+/g, " ").trim().slice(0, MAX_TEXT);
}

function createVehicleHandlers(deps) {
  const {db, FieldValue} = deps;

  async function ensureFipeVehicleModel(request) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const d = request.data || {};
    const makeNorm = cleanText(d.make);
    const modelNorm = cleanText(d.model);
    const category = String(d.category || "");
    const fuelKey = String(d.fuelKey || "");
    const yearNum = Number(d.year);

    if (!makeNorm || !modelNorm || !category || !fuelKey || !d.year) {
      throw new HttpsError("invalid-argument", "Dados do veículo incompletos.");
    }
    if (makeNorm.length < 2 || modelNorm.length < 1) {
      throw new HttpsError("invalid-argument", "Informe marca e modelo.");
    }
    if (!Number.isFinite(yearNum) || yearNum < 1950 || yearNum > 2100) {
      throw new HttpsError("invalid-argument", "Ano inválido.");
    }
    if (!vc.FUELS.includes(fuelKey)) {
      throw new HttpsError("invalid-argument", "Combustível não reconhecido.");
    }
    const type = vc.resolveVehicleType({category, fuel: fuelKey, model: modelNorm});
    if (!type) {
      throw new HttpsError("invalid-argument", "Essa combinação de categoria e combustível não é suportada.");
    }

    const existingSnap = await db.collection("vehicle_models")
        .where("make", "==", makeNorm)
        .where("model", "==", modelNorm)
        .where("year", "==", yearNum)
        .where("category", "==", category)
        .limit(1)
        .get();
    if (!existingSnap.empty) {
      return {modelId: existingSnap.docs[0].id, wasCreated: false};
    }

    const ref = db.collection("vehicle_models").doc();
    await ref.set({
      make: makeNorm,
      model: modelNorm,
      version: "",
      year: yearNum,
      category,
      fuel: fuelKey,
      fuels: vc.fuelsCapableOf(fuelKey, category),
      type,
      segment: "",
      source: "fipe_auto",
      createdAt: FieldValue.serverTimestamp(),
    });
    return {modelId: ref.id, wasCreated: true};
  }

  async function registerVehicle(request) {
    if (!request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    const userId = request.auth.uid;
    const {modelId, licensePlate, year, category, nickname, fuel} = request.data || {};

    if (!modelId) throw new HttpsError("invalid-argument", "modelId ausente.");
    if (!licensePlate || typeof licensePlate !== "string") {
      throw new HttpsError("invalid-argument", "Placa ausente.");
    }
    const normalizedPlate = licensePlate.toUpperCase().replace(/[^A-Z0-9]/g, "");
    if (normalizedPlate.length < 7) {
      throw new HttpsError("invalid-argument", "Placa inválida.");
    }
    const yearNum = Number(year);
    if (!Number.isFinite(yearNum) || yearNum <= 0) {
      throw new HttpsError("invalid-argument", "Ano inválido.");
    }

    const vehiclesRef = db.collection("vehicles");
    return db.runTransaction(async (transaction) => {
      const duplicateSnap = await transaction.get(
          vehiclesRef.where("licensePlate", "==", normalizedPlate).limit(1));
      if (!duplicateSnap.empty) {
        throw new HttpsError("already-exists", "Essa placa já está cadastrada no sistema.");
      }

      const ownDocRef = db.collection("users").doc(userId);
      const ownDoc = await transaction.get(ownDocRef);
      const ownData = ownDoc.exists ? ownDoc.data() : {};
      let companyId = null;
      if (ownData.accountType === "PJ") {
        companyId = userId;
      } else if (ownData.companyId) {
        companyId = ownData.companyId;
      }

      // Copia marca/modelo/tipo do catálogo para o cadastro do veículo: as telas
      // de frota e o cockpit leem esses campos direto, sem buscar o catálogo.
      const modelSnap = await transaction.get(db.collection("vehicle_models").doc(String(modelId)));
      const modelData = modelSnap.exists ? modelSnap.data() : {};

      // Combustível que o dono realmente usa (ex.: carro flex rodando só a etanol).
      // Só vale se o modelo aceita esse combustível; muda o tipo de emissão.
      let vehicleType = modelData.type || null;
      let vehicleFuel = modelData.fuel || null;
      if (typeof fuel === "string" && fuel && fuel !== modelData.fuel && vc.FUELS.includes(fuel)) {
        const allowed = Array.isArray(modelData.fuels) ? modelData.fuels : [modelData.fuel];
        if (allowed.includes(fuel)) {
          const t = vc.resolveVehicleType({
            category: modelData.category, fuel, segment: modelData.segment || "", model: modelData.model || "",
          });
          if (t) {
            vehicleType = t;
            vehicleFuel = fuel;
          }
        }
      }

      const newVehicleRef = vehiclesRef.doc();
      transaction.set(newVehicleRef, {
        userId,
        modelId,
        make: modelData.make || null,
        model: modelData.model || null,
        type: vehicleType,
        fuel: vehicleFuel,
        version: modelData.version || null,
        licensePlate: normalizedPlate,
        year: yearNum,
        nickname: nickname || null,
        category: category || null,
        createdAt: FieldValue.serverTimestamp(),
        ...(companyId ? {companyId} : {}),
      });
      return {vehicleId: newVehicleRef.id};
    });
  }

  return {ensureFipeVehicleModel, registerVehicle};
}

function createVehicleFunctions(deps) {
  const h = createVehicleHandlers(deps);
  const opts = {region: "southamerica-east1"};
  return {
    ensureFipeVehicleModel: onCall(opts, (req) => h.ensureFipeVehicleModel(req)),
    registerVehicle: onCall(opts, (req) => h.registerVehicle(req)),
  };
}

module.exports = {createVehicleHandlers, createVehicleFunctions};
