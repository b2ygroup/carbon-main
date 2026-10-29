"use strict";
const fs = require("fs");
const path = require("path");
const {calculateTripEmissions, ELECTRIC_TABLE, HYBRID_TYPES} = require("../emissions");

// Lê a lista de tipos de veículo direto do app (Dart): se alguém criar um tipo
// novo no app sem fator de emissão no servidor, este teste quebra.
function appVehicleTypes() {
  const src = fs.readFileSync(path.join(__dirname, "../../lib/models/vehicle_type_enum.dart"), "utf8");
  const body = src.match(/enum VehicleType \{([\s\S]*?)\}/)[1];
  return body.split(",").map((s) => s.trim()).filter(Boolean);
}

describe("fatores de emissão x tipos do app", () => {
  const types = appVehicleTypes();

  test("o app tem os tipos esperados", () => {
    expect(types.length).toBeGreaterThan(30);
    expect(types).toContain("heavyTruckDiesel");
    expect(types).toContain("lightTruckDiesel");
  });

  test.each(types)("tipo %s tem fator e resultado numérico", (type) => {
    const r = calculateTripEmissions(type, 100);
    for (const k of ["co2EmittedKg", "co2SavedKg", "creditsEarned"]) {
      expect(Number.isFinite(r[k])).toBe(true);
      expect(r[k]).toBeGreaterThanOrEqual(0);
    }
    if (ELECTRIC_TABLE[type]) {
      expect(r.isEmission).toBe(false);
      expect(r.co2EmittedKg).toBe(0);
    } else {
      expect(r.isEmission).toBe(true);
      expect(r.co2EmittedKg).toBeGreaterThan(0);
    }
  });

  test("híbrido emite metade de um carro a gasolina pequeno", () => {
    const hy = calculateTripEmissions(HYBRID_TYPES[0], 100).co2EmittedKg;
    const gas = calculateTripEmissions("carGasolineSmall", 100).co2EmittedKg;
    expect(hy).toBeCloseTo(gas * 0.5, 6);
  });

  test("caminhão pesado: 100 km a 2,5 km/l de diesel (2,7 kg/l) = 108 kg", () => {
    expect(calculateTripEmissions("heavyTruckDiesel", 100).co2EmittedKg).toBeCloseTo(108, 6);
  });

  test("tipo desconhecido devolve emissão zero (o servidor precisa barrar)", () => {
    const r = calculateTripEmissions("tipoInexistente", 100);
    expect(r.isEmission).toBe(true);
    expect(r.co2EmittedKg).toBe(0);
  });
});
