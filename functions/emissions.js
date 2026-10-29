// functions/emissions.js
//
// Fatores e cálculo de emissão por tipo de veículo (estimativa; fatores em
// validação técnica). Separado para ser testado sem Firebase.

"use strict";

const FUEL_FACTORS = {
  gasoline: 2.3, ethanol: 1.5, diesel: 2.7, gnv: 1.9,
};

const COMBUSTION_TABLE = {
  carGasolineSmall: {kmpl: 14.0, fuel: "gasoline"},
  carGasolineMedium: {kmpl: 11.5, fuel: "gasoline"},
  carGasolineLarge: {kmpl: 8.5, fuel: "gasoline"},
  carFlexSmall: {kmpl: 9.8, fuel: "ethanol"},
  carFlexMedium: {kmpl: 8.0, fuel: "ethanol"},
  carFlexLarge: {kmpl: 6.0, fuel: "ethanol"},
  suvGasoline: {kmpl: 9.5, fuel: "gasoline"},
  suvDiesel: {kmpl: 11.0, fuel: "diesel"},
  suvFlex: {kmpl: 8.5, fuel: "ethanol"},
  pickupDiesel: {kmpl: 9.0, fuel: "diesel"},
  motoGasolineLowCc: {kmpl: 40.0, fuel: "gasoline"},
  motoGasolineHighCc: {kmpl: 22.0, fuel: "gasoline"},
  busDieselUrban: {kmpl: 2.8, fuel: "diesel"},
  busDieselRoad: {kmpl: 3.5, fuel: "diesel"},
  lightTruckDiesel: {kmpl: 6.0, fuel: "diesel"},
  heavyTruckDiesel: {kmpl: 2.5, fuel: "diesel"},
  gnv: {kmpl: 13.0, fuel: "gnv"},
  gasoline: {kmpl: 11.5, fuel: "gasoline"},
  alcohol: {kmpl: 8.0, fuel: "ethanol"},
  diesel: {kmpl: 10.0, fuel: "diesel"},
  flex: {kmpl: 10.0, fuel: "ethanol"},
};

const DISTANCE_FACTOR_TABLE = {
  airplaneSingleProp: 0.39,
  airplaneRegionalJet: 1.80,
  airplaneJumboJet: 11.0,
  boatRecreational: 1.7,
  boatYachtDiesel: 20.0,
};

const GRID_EMISSION_FACTOR_BR = 0.075;
const ELECTRIC_TABLE = {
  carElectricCompact: {kwhpkm: 0.13, baseline: "carFlexMedium"},
  electric: {kwhpkm: 0.13, baseline: "carFlexMedium"},
  carElectricSedanSuv: {kwhpkm: 0.18, baseline: "carFlexMedium"},
  suvElectric: {kwhpkm: 0.18, baseline: "carFlexMedium"},
  motoElectric: {kwhpkm: 0.04, baseline: "motoGasolineLowCc"},
  busElectric: {kwhpkm: 1.2, baseline: "busDieselUrban"},
};
const HYBRID_TYPES = ["carHybrid", "suvHybrid"];
const CREDITS_PER_KG_CO2_SAVED = 0.1;

function calculateCombustionEmissionKg(distanceKm, vehicleType) {
  const distEntry = DISTANCE_FACTOR_TABLE[vehicleType];
  if (distEntry) return distanceKm * distEntry;
  const entry = COMBUSTION_TABLE[vehicleType];
  if (!entry) return 0.0;
  return (distanceKm / entry.kmpl) * FUEL_FACTORS[entry.fuel];
}

function calculateTripEmissions(vehicleType, distanceKm) {
  if (HYBRID_TYPES.includes(vehicleType)) {
    const emitted = calculateCombustionEmissionKg(distanceKm, "carGasolineSmall") * 0.5;
    return {co2EmittedKg: emitted, co2SavedKg: 0, creditsEarned: 0, isEmission: true};
  }

  const electricEntry = ELECTRIC_TABLE[vehicleType];
  if (electricEntry) {
    const baselineEmissionKg = calculateCombustionEmissionKg(distanceKm, electricEntry.baseline);
    const actualEmissionKg = distanceKm * electricEntry.kwhpkm * GRID_EMISSION_FACTOR_BR;
    const saved = Math.max(0, baselineEmissionKg - actualEmissionKg);
    const credits = saved * CREDITS_PER_KG_CO2_SAVED;
    return {co2EmittedKg: 0, co2SavedKg: saved, creditsEarned: credits, isEmission: false};
  }

  const emission = calculateCombustionEmissionKg(distanceKm, vehicleType);
  return {co2EmittedKg: emission, co2SavedKg: 0, creditsEarned: 0, isEmission: true};
}

module.exports = {
  FUEL_FACTORS, COMBUSTION_TABLE, DISTANCE_FACTOR_TABLE, ELECTRIC_TABLE, HYBRID_TYPES,
  GRID_EMISSION_FACTOR_BR, CREDITS_PER_KG_CO2_SAVED,
  calculateCombustionEmissionKg, calculateTripEmissions,
};
