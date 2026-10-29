"use strict";

// Valida o arquivo de dados do catálogo de veículos (scripts/catalog).
const {buildDocs, fuelsFor} = require("../../scripts/catalog/build_catalog");
const em = require("../emissions");

const known = new Set([
  ...Object.keys(em.COMBUSTION_TABLE), ...Object.keys(em.DISTANCE_FACTOR_TABLE),
  ...Object.keys(em.ELECTRIC_TABLE), ...em.HYBRID_TYPES,
]);

const {docs, errors} = buildDocs();

describe("catálogo de veículos", () => {
  test("arquivo de dados sem erros", () => {
    expect(errors).toEqual([]);
  });
  test("ids únicos e campos obrigatórios", () => {
    const ids = new Set(docs.map((d) => d.id));
    expect(ids.size).toBe(docs.length);
    for (const d of docs) {
      expect(d.data.make).toBeTruthy();
      expect(d.data.model).toBeTruthy();
      expect(d.data.year).toBeGreaterThanOrEqual(1950);
      expect(d.data.year).toBeLessThanOrEqual(2027);
      expect(d.data.fuels).toContain(d.data.fuel);
      expect(Object.values(d.data).includes(undefined)).toBe(false);
      expect(JSON.stringify(d.id)).toMatch(/^"b2y_[a-z0-9_]+"$/);
    }
  });
  test("todo modelo tem tipo com fator de emissão", () => {
    for (const d of docs) expect(known.has(d.data.type)).toBe(true);
  });
  test("cobertura mínima: toda categoria x combustível relevante tem várias marcas e modelos", () => {
    const need = {
      "Carro/gasoline": [20, 150], "Carro/alcohol": [10, 80], "Carro/flex": [10, 80], "Carro/diesel": [6, 15],
      "Carro/electric": [8, 20], "Carro/hybrid": [6, 10], "Carro/gnv": [3, 10],
      "Moto/gasoline": [8, 60], "Moto/flex": [1, 10], "Moto/electric": [3, 4],
      "Caminhao/diesel": [8, 50], "Onibus/diesel": [6, 30], "Onibus/electric": [3, 4],
      "Barco/gasoline": [3, 5], "Barco/diesel": [3, 5], "Aviao/kerosene": [5, 20],
    };
    for (const [key, [minMakes, minModels]] of Object.entries(need)) {
      const [category, fuel] = key.split("/");
      const sel = docs.filter((d) => d.data.category === category && d.data.fuels.includes(fuel));
      expect(new Set(sel.map((d) => d.data.make)).size).toBeGreaterThanOrEqual(minMakes);
      expect(new Set(sel.map((d) => d.data.model)).size).toBeGreaterThanOrEqual(minModels);
    }
  });
  test("etanol e gasolina têm marcas e modelos grandes e conhecidos", () => {
    const has = (make, model, fuel) => docs.some((d) => d.data.make === make && d.data.model === model && d.data.fuels.includes(fuel));
    expect(has("Volkswagen", "Gol", "alcohol")).toBe(true);
    expect(has("Fiat", "Uno", "alcohol")).toBe(true);
    expect(has("Chevrolet", "Onix", "alcohol")).toBe(true);
    expect(has("Honda", "Civic Flex", "gasoline")).toBe(true);
    expect(has("Toyota", "Corolla", "gasoline")).toBe(true);
    expect(has("Honda", "CG 160 Fan", "alcohol")).toBe(true);
  });
  test("regras de combustível por ano: antes de 2003 não existia flex", () => {
    const row = {category: "Carro", code: "Fg"};
    expect(fuelsFor(row, 1999)).toEqual({primary: "gasoline", fuels: ["gasoline", "alcohol", "gnv"]});
    expect(fuelsFor(row, 2010).primary).toBe("flex");
  });
  test("caminhão e ônibus nunca usam fator de carro", () => {
    for (const d of docs.filter((x) => ["Caminhao", "Onibus"].includes(x.data.category) && x.data.fuel === "diesel")) {
      expect(["heavyTruckDiesel", "lightTruckDiesel", "busDieselUrban", "busDieselRoad"]).toContain(d.data.type);
    }
  });
});
