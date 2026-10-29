// functions/vehicle_catalog.js
//
// Regras do catálogo de veículos: combustíveis aceitos e como escolher o "tipo"
// de emissão (chave de COMBUSTION_TABLE/ELECTRIC_TABLE em emissions.js) a partir
// de categoria + combustível + porte + nome do modelo.
// O tipo é uma ESTIMATIVA por classe de veículo (fatores em validação técnica).

"use strict";

const CATEGORIES = ["Carro", "Moto", "Onibus", "Caminhao", "Barco", "Aviao"];
const FUELS = ["gasoline", "alcohol", "flex", "diesel", "electric", "gnv", "hybrid", "kerosene"];

const LIGHT_TRUCK_RE = /(daily|\bhr\b|accelo|delivery|master|ducato|boxer|sprinter|vuc|express|bongo|k2500|transit|\b3[0-9]\.[0-9]{2,3}\b|\b3[0-9]-[0-9]{2}\b)/i;
const ROAD_BUS_RE = /(rodovi|paradiso|\bdd\b|g7|g8|1200|1600|1800|viaggio|travel|\bo[ -]?500\s?r|k360|k400|k440|k460)/i;
const PICKUP_DIESEL_RE = /(hilux|s10|ranger|amarok|frontier|l200|triton|toro|ram\s?\d|strada|saveiro)/i;

const CAR_FUEL_TYPE = {
  gasoline: "gasoline",
  alcohol: "alcohol",
  flex: "flex",
  diesel: "diesel",
  electric: "electric",
  gnv: "gnv",
  hybrid: "carHybrid",
};

const SEGMENT_TYPE = {
  gasoline: {S: "carGasolineSmall", M: "carGasolineMedium", L: "carGasolineLarge", U: "suvGasoline", P: "carGasolineLarge"},
  flex: {S: "carFlexSmall", M: "carFlexMedium", L: "carFlexLarge", U: "suvFlex", P: "carFlexLarge"},
  diesel: {U: "suvDiesel", P: "pickupDiesel"},
  hybrid: {U: "suvHybrid"},
  electric: {S: "carElectricCompact", M: "carElectricCompact", L: "carElectricSedanSuv", U: "suvElectric", P: "carElectricSedanSuv"},
};

function motoIsHighCc(model) {
  const m = String(model || "").match(/(\d{3,4})/);
  if (!m) return false;
  const cc = Number(m[1]);
  return cc >= 200 && cc <= 2500;
}

// Escolhe o tipo de emissão do veículo (categoria + combustível + porte + nome).
// Devolve null se não houver combinação válida.
function resolveVehicleType(v) {
  const category = v.category;
  const fuel = v.fuel;
  const seg = v.segment || "";
  const model = v.model || "";
  if (!CATEGORIES.includes(category) || !FUELS.includes(fuel)) return null;

  if (category === "Carro") {
    if (fuel === "kerosene") return null;
    if (fuel === "diesel" && !seg && PICKUP_DIESEL_RE.test(model)) return "pickupDiesel";
    const bySeg = SEGMENT_TYPE[fuel] && SEGMENT_TYPE[fuel][seg];
    return bySeg || CAR_FUEL_TYPE[fuel] || null;
  }
  if (category === "Moto") {
    if (fuel === "electric") return "motoElectric";
    if (fuel === "kerosene" || fuel === "diesel") return null;
    return motoIsHighCc(model) ? "motoGasolineHighCc" : "motoGasolineLowCc";
  }
  if (category === "Caminhao") {
    if (fuel === "diesel") {
      if (seg === "T") return "lightTruckDiesel";
      if (seg === "H") return "heavyTruckDiesel";
      return LIGHT_TRUCK_RE.test(model) ? "lightTruckDiesel" : "heavyTruckDiesel";
    }
    if (fuel === "electric") return "electric";
    if (fuel === "gnv") return "gnv";
    return null;
  }
  if (category === "Onibus") {
    if (fuel === "electric") return "busElectric";
    if (fuel === "diesel") {
      if (seg === "R") return "busDieselRoad";
      if (seg === "U") return "busDieselUrban";
      return ROAD_BUS_RE.test(model) ? "busDieselRoad" : "busDieselUrban";
    }
    return null;
  }
  if (category === "Barco") {
    if (fuel === "diesel") return "boatYachtDiesel";
    if (fuel === "gasoline" || fuel === "flex" || fuel === "alcohol") return "boatRecreational";
    return null;
  }
  if (category === "Aviao") {
    if (fuel !== "kerosene" && fuel !== "gasoline") return null;
    const s = seg || "P";
    return {P: "airplaneSingleProp", R: "airplaneRegionalJet", J: "airplaneJumboJet"}[s] || null;
  }
  return null;
}

// Combustíveis em que o modelo pode ser usado (filtro "por combustível"):
// um carro flex roda em gasolina e etanol; o primário fica na frente.
function fuelsCapableOf(primary, category) {
  const set = [primary];
  if (primary === "flex") set.push("gasoline", "alcohol");
  if (primary === "hybrid" && category === "Carro") set.push("gasoline");
  return [...new Set(set)];
}

module.exports = {CATEGORIES, FUELS, resolveVehicleType, fuelsCapableOf, motoIsHighCc};
