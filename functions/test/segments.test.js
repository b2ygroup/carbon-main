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

const {getUserSegments, setUserSegments} = require("../segments");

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

describe("jornada Financiamento sustentável", () => {
  test("o segmento finance é aceito ao salvar e aparece na leitura", async () => {
    mockStore.set("u10", {accountType: "PJ"});
    const saved = await setUserSegments.run({auth: {uid: "u10"}, data: {segments: ["finance", "forest"]}});
    expect(saved.segments).toEqual(["forest", "finance"]);
    expect((await call("u10")).segments).toEqual(["forest", "finance"]);
  });
});

describe("jornada Projetos de carbono", () => {
  test("o segmento project é aceito ao salvar e aparece na leitura", async () => {
    mockStore.set("u11", {accountType: "PJ"});
    const saved = await setUserSegments.run({auth: {uid: "u11"}, data: {segments: ["project", "forest"]}});
    expect(saved.segments).toEqual(["forest", "project"]);
    expect((await call("u11")).segments).toEqual(["forest", "project"]);
  });
});

describe("jornada Banco (demonstração)", () => {
  test("o segmento bank é aceito ao salvar e aparece na leitura", async () => {
    mockStore.set("u9", {accountType: "PF"});
    const saved = await setUserSegments.run({auth: {uid: "u9"}, data: {segments: ["forest", "bank"]}});
    expect(saved.segments).toEqual(["forest", "bank"]);
    expect((await call("u9")).segments).toEqual(["forest", "bank"]);
  });

  test("segmento desconhecido continua recusado", async () => {
    mockStore.set("u8", {accountType: "PF"});
    await expect(setUserSegments.run({auth: {uid: "u8"}, data: {segments: ["banco_inexistente"]}})).rejects.toThrow();
  });
});
