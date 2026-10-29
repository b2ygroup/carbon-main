// Testa getUserSegments sem Firebase real (firebase-admin é simulado).
const mockStore = new Map();

jest.mock("firebase-admin", () => {
  const firestore = () => ({
    collection: () => ({
      doc: (id) => ({
        get: async () => ({exists: mockStore.has(id), data: () => mockStore.get(id)}),
        set: async (patch) => {
          mockStore.set(id, {...(mockStore.get(id) || {}), ...patch});
        },
      }),
    }),
  });
  firestore.FieldValue = {serverTimestamp: () => "TS"};
  return {apps: [{}], initializeApp: () => {}, firestore};
});

const {getUserSegments} = require("../segments");

const call = (uid) => getUserSegments.run({auth: uid ? {uid} : null, data: {}});

beforeEach(() => mockStore.clear());

describe("getUserSegments", () => {
  test("exige login", async () => {
    await expect(call(null)).rejects.toThrow();
  });

  test("motorista cadastrado pela empresa recebe a jornada de veículos e não vê o seletor", async () => {
    mockStore.set("drv1", {accountType: "PF", companyId: "comp1"});
    const r = await call("drv1");
    expect(r.segments).toEqual(["vehicle"]);
    expect(mockStore.get("drv1").segments).toEqual(["vehicle"]);
    expect(mockStore.get("drv1").segmentsSource).toBe("company_driver");
  });

  test("conta da empresa (companyId == uid) NÃO é tratada como motorista", async () => {
    mockStore.set("comp1", {accountType: "PJ", companyId: "comp1"});
    const r = await call("comp1");
    expect(r.segments).toEqual([]);
  });

  test("segmentos já salvos têm prioridade", async () => {
    mockStore.set("u1", {accountType: "PF", companyId: "comp1", segments: ["forest", "xyz"]});
    expect((await call("u1")).segments).toEqual(["forest"]);
  });

  test("usuário comum deriva do cadastro", async () => {
    mockStore.set("u2", {accountType: "PF", discoveryData: {initialJourneySelection: ["reciclagem", "dirigir_ganhar"]}});
    expect((await call("u2")).segments).toEqual(["vehicle", "recycling"]);
  });

  test("usuário sem nada volta lista vazia", async () => {
    expect((await call("u3")).segments).toEqual([]);
  });
});
