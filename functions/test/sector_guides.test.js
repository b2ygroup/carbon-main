"use strict";

const rules = require("../inventory_rules");
const {SECTORS, listSectorGuides} = require("../sector_guides");
const {createInventoryHandlers} = require("../inventory_audit");
const {FakeDB, DOC_ID} = require("./fake_firestore");

describe("guias por setor", () => {
  test("cada item aponta para uma categoria que existe e não repete categoria no setor", () => {
    for (const s of SECTORS) {
      expect(s.items.length).toBeGreaterThan(3);
      const seen = new Set();
      for (const i of s.items) {
        expect(Object.keys(rules.CATEGORY_SCOPE)).toContain(i.category);
        expect(["core", "common", "check"]).toContain(i.relevance);
        expect(i.collect.length).toBeGreaterThan(10);
        expect(i.documents.length).toBeGreaterThan(5);
        expect(i.factorFrom.length).toBeGreaterThan(5);
        expect(seen.has(i.category)).toBe(false);
        seen.add(i.category);
      }
    }
  });

  test("todo setor tem ao menos um item de peso e ids são únicos", () => {
    const ids = SECTORS.map((s) => s.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const s of SECTORS) expect(s.items.some((i) => i.relevance === "core")).toBe(true);
  });

  test("os guias não trazem números de emissão (fatores vêm de fonte ou do fornecedor)", () => {
    const text = JSON.stringify(SECTORS);
    expect(text).not.toMatch(/\d+[.,]\d+\s*(kg|t)\s*CO2/i);
    expect(text).not.toMatch(/tCO2e\/t|kgCO2e\/(kWh|L)/i);
  });

  test("listagem traz o escopo de cada categoria", () => {
    const out = listSectorGuides(rules.CATEGORY_SCOPE);
    const metal = out.find((s) => s.id === "metalurgia");
    expect(metal.items.find((i) => i.category === "s2_localizacao").scope).toBe(2);
    expect(metal.items.find((i) => i.category === "processos" || i.category === "s1_processos").scope).toBe(1);
  });

  test("getInventoryReferences entrega os guias a qualquer usuário logado", async () => {
    const db = new FakeDB({});
    const h = createInventoryHandlers({db, FieldValue: db.FieldValue, Timestamp: {}, FieldPath: {documentId: () => DOC_ID}, bucket: () => ({})});
    const r = await h.getInventoryReferences({auth: {uid: "U"}, data: {}});
    expect(r.sectorGuides.map((s) => s.id)).toContain("metalurgia");
    await expect(h.getInventoryReferences({auth: null, data: {}})).rejects.toMatchObject({code: "unauthenticated"});
  });
});
