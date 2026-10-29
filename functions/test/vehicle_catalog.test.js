"use strict";

const vc = require("../vehicle_catalog");
const em = require("../emissions");

const known = new Set([
  ...Object.keys(em.COMBUSTION_TABLE), ...Object.keys(em.DISTANCE_FACTOR_TABLE),
  ...Object.keys(em.ELECTRIC_TABLE), ...em.HYBRID_TYPES,
]);

describe("resolveVehicleType", () => {
  test("carros genéricos mantêm os tipos antigos", () => {
    expect(vc.resolveVehicleType({category: "Carro", fuel: "flex"})).toBe("flex");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "alcohol"})).toBe("alcohol");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "hybrid"})).toBe("carHybrid");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "gnv"})).toBe("gnv");
  });
  test("porte muda o tipo do carro", () => {
    expect(vc.resolveVehicleType({category: "Carro", fuel: "flex", segment: "S"})).toBe("carFlexSmall");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "gasoline", segment: "U"})).toBe("suvGasoline");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "diesel", segment: "P"})).toBe("pickupDiesel");
    expect(vc.resolveVehicleType({category: "Carro", fuel: "electric", segment: "U"})).toBe("suvElectric");
  });
  test("caminhão a diesel NÃO usa o fator de carro", () => {
    expect(vc.resolveVehicleType({category: "Caminhao", fuel: "diesel", model: "FH 540"})).toBe("heavyTruckDiesel");
    expect(vc.resolveVehicleType({category: "Caminhao", fuel: "diesel", model: "Daily 35-150"})).toBe("lightTruckDiesel");
    expect(vc.resolveVehicleType({category: "Caminhao", fuel: "diesel", model: "Accelo 1016"})).toBe("lightTruckDiesel");
    expect(vc.resolveVehicleType({category: "Caminhao", fuel: "diesel", segment: "T", model: "x"})).toBe("lightTruckDiesel");
  });
  test("moto por cilindrada", () => {
    expect(vc.resolveVehicleType({category: "Moto", fuel: "flex", model: "CG 160 Fan"})).toBe("motoGasolineLowCc");
    expect(vc.resolveVehicleType({category: "Moto", fuel: "gasoline", model: "CB 500F"})).toBe("motoGasolineHighCc");
    expect(vc.resolveVehicleType({category: "Moto", fuel: "electric", model: "Shiver"})).toBe("motoElectric");
  });
  test("ônibus, barco e avião", () => {
    expect(vc.resolveVehicleType({category: "Onibus", fuel: "diesel", model: "Torino"})).toBe("busDieselUrban");
    expect(vc.resolveVehicleType({category: "Onibus", fuel: "diesel", model: "Paradiso 1200"})).toBe("busDieselRoad");
    expect(vc.resolveVehicleType({category: "Onibus", fuel: "electric"})).toBe("busElectric");
    expect(vc.resolveVehicleType({category: "Barco", fuel: "diesel"})).toBe("boatYachtDiesel");
    expect(vc.resolveVehicleType({category: "Barco", fuel: "gasoline"})).toBe("boatRecreational");
    expect(vc.resolveVehicleType({category: "Aviao", fuel: "kerosene", segment: "R"})).toBe("airplaneRegionalJet");
  });
  test("combinação inválida devolve null", () => {
    expect(vc.resolveVehicleType({category: "Moto", fuel: "diesel"})).toBeNull();
    expect(vc.resolveVehicleType({category: "Carro", fuel: "kerosene"})).toBeNull();
    expect(vc.resolveVehicleType({category: "Foguete", fuel: "flex"})).toBeNull();
    expect(vc.resolveVehicleType({category: "Carro", fuel: "agua"})).toBeNull();
  });
  test("todo tipo devolvido tem fator de emissão", () => {
    const segs = ["", "S", "M", "L", "U", "P", "T", "H", "R", "J"];
    const models = ["", "Daily 35-150", "CB 500", "Paradiso 1200", "Hilux"];
    for (const category of vc.CATEGORIES) {
      for (const fuel of vc.FUELS) {
        for (const segment of segs) {
          for (const model of models) {
            const t = vc.resolveVehicleType({category, fuel, segment, model});
            if (t) expect(known.has(t)).toBe(true);
          }
        }
      }
    }
  });
});

describe("fuelsCapableOf", () => {
  test("flex roda em gasolina e etanol", () => {
    expect(vc.fuelsCapableOf("flex", "Carro")).toEqual(["flex", "gasoline", "alcohol"]);
    expect(vc.fuelsCapableOf("diesel", "Caminhao")).toEqual(["diesel"]);
    expect(vc.fuelsCapableOf("hybrid", "Carro")).toEqual(["hybrid", "gasoline"]);
  });
});
