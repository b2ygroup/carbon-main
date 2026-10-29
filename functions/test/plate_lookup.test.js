"use strict";

const {FakeDB} = require("./fake_firestore");
const {createPlateHandlers, normalizePlate, mapVehicle, MAX_PER_HOUR} = require("../plate_lookup");

const clock = {t: Date.UTC(2026, 9, 20, 15, 0, 0)};
const rq = (uid, data) => ({auth: uid ? {uid} : null, data});
const API_OK = {
  plate: "ABC1D23",
  vehicle_info: {brand: "VOLVO", model: "FH 540 6X4", year: 2020, model_year: 2021, color: "BRANCA", fuel: "DIESEL", vehicle_type: "CAMINHAO TRATOR", city: "Barueri", state: "SP"},
};

function setup(resp = {status: 200, body: API_OK}) {
  const db = new FakeDB({now: () => clock.t});
  const fetch = jest.fn(async () => ({ok: resp.status < 300, status: resp.status, json: async () => resp.body}));
  const log = {error: jest.fn(), warn: jest.fn()};
  const h = createPlateHandlers({db, FieldValue: db.FieldValue, fetch, getApiKey: () => "k", now: () => clock.t, logger: log});
  return {db, h, fetch};
}

test("normalizePlate aceita hífen, espaço e minúsculas", () => {
  expect(normalizePlate(" abc-1d23 ")).toBe("ABC1D23");
  expect(normalizePlate("abc 1234")).toBe("ABC1234");
});

test("mapVehicle ignora resposta sem marca/modelo", () => {
  expect(mapVehicle({})).toBeNull();
  expect(mapVehicle(null)).toBeNull();
  expect(mapVehicle({brand: "FIAT", model: "UNO", year: "2010"}).year).toBe(2010);
});

test("consulta digitada devolve os dados do veículo e manda só a placa normalizada", async () => {
  const {h, fetch} = setup();
  const r = await h.lookupPlate(rq("U1", {plate: "abc-1d23"}));
  expect(r).toMatchObject({found: true, plate: "ABC1D23", alreadyRegistered: false, cached: false});
  expect(r.vehicle).toMatchObject({brand: "VOLVO", model: "FH 540 6X4", year: 2020, modelYear: 2021, fuel: "DIESEL", vehicleType: "CAMINHAO TRATOR"});
  expect(JSON.parse(fetch.mock.calls[0][1].body)).toEqual({plate: "ABC1D23"});
  expect(fetch.mock.calls[0][1].headers.Authorization).toBe("Bearer k");
});

test("segunda consulta da mesma placa vem do cache e não gasta a API", async () => {
  const {h, fetch} = setup();
  await h.lookupPlate(rq("U1", {plate: "ABC1D23"}));
  const r = await h.lookupPlate(rq("U2", {plate: "ABC1D23"}));
  expect(r.cached).toBe(true);
  expect(fetch).toHaveBeenCalledTimes(1);
});

test("cache vencido (30+ dias) consulta de novo", async () => {
  const {h, fetch} = setup();
  await h.lookupPlate(rq("U1", {plate: "ABC1D23"}));
  clock.t += 31 * 24 * 3600 * 1000;
  await h.lookupPlate(rq("U1", {plate: "ABC1D23"}));
  expect(fetch).toHaveBeenCalledTimes(2);
  clock.t -= 31 * 24 * 3600 * 1000;
});

test("avisa quando a placa já está cadastrada", async () => {
  const {db, h} = setup();
  db.seed("vehicles/v1", {licensePlate: "ABC1D23", userId: "C1"});
  expect((await h.lookupPlate(rq("U1", {plate: "ABC1D23"}))).alreadyRegistered).toBe(true);
});

test("placa inválida não chega na API; visitante é recusado", async () => {
  const {h, fetch} = setup();
  await expect(h.lookupPlate(rq("U1", {plate: "12345"}))).rejects.toMatchObject({code: "invalid-argument"});
  await expect(h.lookupPlate(rq("U1", {plate: ""}))).rejects.toMatchObject({code: "invalid-argument"});
  await expect(h.lookupPlate(rq(null, {plate: "ABC1D23"}))).rejects.toMatchObject({code: "unauthenticated"});
  expect(fetch).not.toHaveBeenCalled();
});

test("placa não encontrada (404/422) devolve found=false sem erro", async () => {
  for (const status of [404, 422]) {
    const {h} = setup({status, body: {message: "x"}});
    expect(await h.lookupPlate(rq("U1", {plate: "ZZZ9Z99"}))).toMatchObject({found: false, vehicle: null});
  }
});

test("falha da API vira erro amigável (o app cai no cadastro manual)", async () => {
  const {h} = setup({status: 500, body: {}});
  await expect(h.lookupPlate(rq("U1", {plate: "ABC1D23"}))).rejects.toMatchObject({code: "unavailable"});
});

test("sem chave configurada, falha-precondição amigável", async () => {
  const db = new FakeDB({now: () => clock.t});
  const h = createPlateHandlers({db, FieldValue: db.FieldValue, fetch: jest.fn(), getApiKey: () => "", now: () => clock.t});
  await expect(h.lookupPlate(rq("U1", {plate: "ABC1D23"}))).rejects.toMatchObject({code: "failed-precondition"});
});

test("teto por hora protege o custo; janela reinicia depois", async () => {
  const {h} = setup();
  const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
  for (let i = 0; i < MAX_PER_HOUR; i++) {
    await h.lookupPlate(rq("U1", {plate: `AAA${i % 10}${letters[i % 26]}${Math.floor(i / 10)}0`}));
  }
  await expect(h.lookupPlate(rq("U1", {plate: "BBB1B11"}))).rejects.toMatchObject({code: "resource-exhausted"});
  await expect(h.lookupPlate(rq("U2", {plate: "BBB1B11"}))).resolves.toBeTruthy();
  clock.t += 3600 * 1000 + 1;
  await expect(h.lookupPlate(rq("U1", {plate: "CCC1C11"}))).resolves.toBeTruthy();
});
