// functions/fleet.js
//
// Jornada de frota: viagem em andamento visível ao gestor, motorista próprio
// ou terceiro usando veículo da empresa, cockpit com KPIs e lista de viagens.
//
// A lógica fica em createFleetHandlers(deps) (testável com banco falso);
// createFleetFunctions(deps) só embrulha cada handler em onCall.

"use strict";

const crypto = require("crypto");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const core = require("./fleet_core");
const emissionTables = require("./emissions");

const OPTS = {region: "southamerica-east1", memory: "512MiB", timeoutSeconds: 60};
const MAX_TRIPS_LIST = 300;
const RANGES = ["day", "week", "month"];

function createFleetHandlers(deps) {
  const {db, FieldValue, calculateTripEmissions, logger} = deps;
  const nowFn = deps.now || (() => Date.now());
  const log = logger || {warn() {}, error() {}, info() {}};

  // ------------------------------------------------------------------ helpers

  function requireAuth(request) {
    if (!request || !request.auth) throw new HttpsError("unauthenticated", "Você precisa estar logado.");
    return request.auth.uid;
  }

  async function getUserCtx(uid) {
    const snap = await db.collection("users").doc(uid).get();
    const data = snap.exists ? snap.data() : {};
    const isCompany = data.accountType === "PJ";
    return {
      uid,
      data,
      isCompany,
      companyId: isCompany ? uid : (data.companyId || null),
      name: data.fullName || data.tradeName || "Motorista",
      driverType: normDriverType(data.driverType),
      thirdPartyCompany: data.thirdPartyCompany || null,
      active: data.driverActive !== false,
    };
  }

  function normDriverType(t) {
    return core.DRIVER_TYPES.includes(t) ? t : "own";
  }

  async function requireCompany(request) {
    const uid = requireAuth(request);
    const ctx = await getUserCtx(uid);
    if (!ctx.isCompany) {
      throw new HttpsError("permission-denied", "Apenas contas de empresa acessam o cockpit da frota.");
    }
    return ctx;
  }

  async function loadVehicle(vehicleId) {
    if (!vehicleId) throw new HttpsError("invalid-argument", "vehicleId ausente.");
    const snap = await db.collection("vehicles").doc(String(vehicleId)).get();
    if (!snap.exists) throw new HttpsError("not-found", "Veículo não encontrado.");
    return {id: snap.id, ...snap.data()};
  }

  async function loadModel(modelId) {
    if (!modelId) return null;
    const snap = await db.collection("vehicle_models").doc(String(modelId)).get();
    return snap.exists ? snap.data() : null;
  }

  function vehicleDisplayName(vehicle, model) {
    const make = vehicle.make || (model && model.make) || "";
    const name = vehicle.model || (model && model.model) || "";
    return `${make} ${name}`.trim() || vehicle.nickname || "Veículo";
  }

  async function resolveVehicleType(vehicle) {
    if (vehicle.type) return {type: vehicle.type, model: null};
    const model = await loadModel(vehicle.modelId);
    return {type: model ? (model.type || null) : null, model};
  }

  async function assertPlate(vehicle, recognizedPlateText) {
    const registered = core.normPlate(vehicle.licensePlate);
    const ocr = core.normPlate(recognizedPlateText);
    if (!registered || ocr !== registered) {
      throw new HttpsError("failed-precondition", "A placa fotografada não corresponde à do veículo cadastrado.");
    }
  }

  async function assertCanDrive(ctx, vehicle) {
    if (!ctx.active) {
      throw new HttpsError("permission-denied", "Seu acesso como motorista foi desativado pela empresa. Fale com o gestor da frota.");
    }
    const access = core.canUseVehicle(vehicle, ctx.uid, ctx.companyId);
    if (!access.allowed) {
      throw new HttpsError("permission-denied", "Esse veículo não pertence a você nem à frota da sua empresa.");
    }
    return access;
  }

  // Viagens da empresa a partir de uma data (filtro aplicado em memória, ver abaixo).
  async function queryTrips(companyId, sinceMs, limit = 5000) {
    const col = db.collection("trips");
    let docs;
    // Consulta só pela empresa e filtra a data aqui. O filtro de data do
    // Firestore ignora viagens com endTime em outro formato (texto ou número) ou
    // sem endTime: elas sumiam de "Semana"/"Mês" e do "Tudo" mesmo existindo.
    // Os períodos são aplicados em memória por core.toMs (aceita todos os formatos).
    const snap = await col.where("companyId", "==", companyId).limit(limit).get();
    docs = snap.docs;
    if (sinceMs > 0) {
      docs = docs.filter((d) => {
        const x = d.data();
        const ms = core.toMs(x.endTime) ?? core.toMs(x.createdAt);
        return ms !== null && ms >= sinceMs;
      });
    }
    return docs.map((d) => ({id: d.id, ...d.data()}));
  }

  // Viagens aguardando aprovação (sem limite de data: pendente antiga também aparece).
  async function queryPendingTrips(companyId, limit = 1000) {
    const snap = await db.collection("trips").where("companyId", "==", companyId)
        .where("approvalStatus", "==", "pending").limit(limit).get();
    return snap.docs.map((d) => ({id: d.id, ...d.data()}));
  }

  async function queryOffsets(companyId, sinceMs) {
    const col = db.collection("carbon_offsets");
    const [byCompany, byUser] = await Promise.all([
      col.where("companyId", "==", companyId).limit(5000).get(),
      col.where("userId", "==", companyId).limit(5000).get(),
    ]);
    const seen = new Map();
    for (const d of [...byCompany.docs, ...byUser.docs]) {
      const data = d.data();
      const ms = core.toMs(data.createdAt);
      if (ms !== null && ms >= sinceMs) seen.set(d.id, {id: d.id, ...data});
    }
    return [...seen.values()];
  }

  // Completa make/model/type de cadastros antigos a partir de vehicle_models.
  async function mapVehicles(rawVehicles) {
    const needModel = [...new Set(rawVehicles
        .filter((v) => (!v.make || !v.type) && v.modelId).map((v) => v.modelId))];
    const models = new Map();
    await Promise.all(needModel.map(async (mid) => {
      const m = await loadModel(mid);
      if (m) models.set(mid, m);
    }));
    return rawVehicles.map((v) => {
      const m = models.get(v.modelId) || null;
      return {
        id: v.id,
        userId: v.userId,
        licensePlate: v.licensePlate || "",
        name: vehicleDisplayName(v, m),
        type: v.type || (m && m.type) || null,
        category: v.category || (m && m.category) || null,
        ownedByCompany: core.isCompanyOwned(v),
        assignedDriverId: v.assignedDriverId || null,
        assignedDriverName: v.assignedDriverName || null,
      };
    });
  }

  async function loadFleetContext(company) {
    const [vehSnap, drvSnap, actSnap] = await Promise.all([
      db.collection("vehicles").where("companyId", "==", company.uid).limit(2000).get(),
      db.collection("users").where("companyId", "==", company.uid).limit(2000).get(),
      db.collection("active_trips").where("companyId", "==", company.uid).limit(2000).get(),
    ]);
    const vehicles = await mapVehicles(vehSnap.docs.map((d) => ({id: d.id, ...d.data()})));
    const drivers = drvSnap.docs.map((d) => {
      const u = d.data();
      return {
        id: d.id,
        fullName: u.fullName || "Motorista",
        driverType: normDriverType(u.driverType),
        thirdPartyCompany: u.thirdPartyCompany || null,
        driverActive: u.driverActive !== false,
        phone: u.phone || null,
        email: u.email || null,
      };
    });
    const active = actSnap.docs.map((d) => ({id: d.id, ...d.data()}));
    return {vehicles, drivers, active};
  }

  function addManagerAsDriver(company, drivers, trips, active) {
    const has = (a) => a.some((x) => x.userId === company.uid);
    if (has(trips) || has(active)) {
      drivers.push({
        id: company.uid, fullName: `${company.name} (gestor)`, driverType: "own",
        thirdPartyCompany: null, driverActive: true, phone: null, email: null,
      });
    }
  }

  // ------------------------------------------------------------ viagem ao vivo

  async function startTrip(request) {
    const uid = requireAuth(request);
    const d = request.data || {};
    const ctx = await getUserCtx(uid);
    const vehicle = await loadVehicle(d.vehicleId);
    const access = await assertCanDrive(ctx, vehicle);
    if (access.via === "company_fleet" && vehicle.assignedDriverId &&
        vehicle.assignedDriverId !== uid && uid !== ctx.companyId) {
      throw new HttpsError("failed-precondition",
          `Este veículo está reservado para ${vehicle.assignedDriverName || "outro motorista"} pelo gestor da frota. ` +
          "Escolha outro veículo disponível ou fale com o gestor.");
    }
    const pilot = core.isPilotPlate(vehicle.licensePlate);
    if (!pilot) await assertPlate(vehicle, d.recognizedPlateText);

    const now = nowFn();
    const sameVehicle = await db.collection("active_trips").where("vehicleId", "==", vehicle.id).limit(10).get();
    for (const doc of sameVehicle.docs) {
      if (doc.id === uid) continue;
      const a = doc.data();
      const last = core.toMs(a.lastPingAt) ?? core.toMs(a.startTime);
      if (last !== null && now - last < core.ABANDONED_MS) {
        throw new HttpsError("failed-precondition",
            `Este veículo está em viagem com ${a.driverName || "outro motorista"}. ` +
            "Peça para ele encerrar ou fale com o gestor da frota.");
      }
    }

    const {type, model} = await resolveVehicleType(vehicle);
    const ref = db.collection("active_trips").doc(uid);
    const lat = Number(d.lat);
    const lng = Number(d.lng);
    const coordsOk = core.validCoord(lat, lng);
    await ref.set({
      userId: uid,
      companyId: ctx.companyId || null,
      driverName: ctx.name,
      driverType: ctx.driverType,
      thirdPartyCompany: ctx.thirdPartyCompany,
      vehicleId: vehicle.id,
      licensePlate: core.normPlate(vehicle.licensePlate),
      vehicleName: vehicleDisplayName(vehicle, model),
      vehicleType: type || null,
      origin: String(d.origin || "").slice(0, 120) || "Origem desconhecida",
      startLat: coordsOk ? lat : null,
      startLng: coordsOk ? lng : null,
      lastLat: coordsOk ? lat : null,
      lastLng: coordsOk ? lng : null,
      startTime: new Date(now),
      lastPingAt: new Date(now),
      distanceKm: 0,
      clientTripId: d.clientTripId ? String(d.clientTripId).slice(0, 60) : null,
      plateImageURL: d.plateImageURL || null,
      odometerStartImageURL: d.odometerStartImageURL || null,
      recognizedOdometerStart: d.recognizedOdometerStartText ? String(d.recognizedOdometerStartText).slice(0, 12) : null,
      ...(pilot ? {pilotMode: true} : {}),
      status: "in_progress",
    });
    return {ok: true, startedAt: now};
  }

  async function pingTrip(request) {
    const uid = requireAuth(request);
    const d = request.data || {};
    const ref = db.collection("active_trips").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) return {ok: false, active: false};
    const patch = {lastPingAt: new Date(nowFn())};
    const km = Number(d.distanceKm);
    if (Number.isFinite(km) && km >= 0 && km < 5000) patch.distanceKm = Math.round(km * 100) / 100;
    if (core.validCoord(d.lat, d.lng)) {
      patch.lastLat = Number(d.lat);
      patch.lastLng = Number(d.lng);
    }
    await ref.update(patch);
    return {ok: true, active: true};
  }

  // Motorista cancela a própria viagem; gestor encerra a viagem travada de um motorista.
  async function cancelTrip(request) {
    const uid = requireAuth(request);
    const d = request.data || {};
    const targetId = d.driverId ? String(d.driverId) : uid;
    const ref = db.collection("active_trips").doc(targetId);
    const snap = await ref.get();
    if (!snap.exists) return {ok: true, existed: false};
    const a = snap.data();
    if (targetId !== uid && a.companyId !== uid) {
      throw new HttpsError("permission-denied", "Você não pode encerrar a viagem de outro motorista.");
    }
    await ref.delete();
    await db.collection("fleet_audit").add({
      type: "trip_cancelled",
      by: uid,
      driverId: targetId,
      companyId: a.companyId || null,
      vehicleId: a.vehicleId || null,
      licensePlate: a.licensePlate || null,
      reason: d.reason ? String(d.reason).slice(0, 200) : (targetId === uid ? "Cancelada pelo motorista" : "Encerrada pelo gestor"),
      at: FieldValue.serverTimestamp(),
    });
    return {ok: true, existed: true};
  }

  // ---------------------------------------------------------------- finalizar

  async function finalizeTrip(request) {
    const uid = requireAuth(request);
    const d = request.data || {};
    const distance = Number(d.distanceKm);
    if (!d.vehicleId) throw new HttpsError("invalid-argument", "vehicleId ausente.");
    if (!distance || distance <= 0.01) throw new HttpsError("invalid-argument", "Distância inválida.");
    if (distance > 3000) {
      throw new HttpsError("invalid-argument", "Distância implausível para uma única viagem — verifique o GPS.");
    }

    const ctx = await getUserCtx(uid);
    const vehicle = await loadVehicle(d.vehicleId);
    await assertCanDrive(ctx, vehicle);
    const pilot = core.isPilotPlate(vehicle.licensePlate);
    if (!pilot) await assertPlate(vehicle, d.recognizedPlateText);

    const {type: vehicleType, model} = await resolveVehicleType(vehicle);
    if (!vehicleType) {
      throw new HttpsError("failed-precondition", "Não foi possível determinar o tipo do veículo para calcular a emissão.");
    }

    const results = calculateTripEmissions(vehicleType, distance);
    if (results.isEmission && !(results.co2EmittedKg > 0)) {
      throw new HttpsError("failed-precondition", `Tipo de veículo sem fator de emissão cadastrado (${vehicleType}).`);
    }

    // Continuidade do hodômetro entre viagens do mesmo veículo (nunca bloqueia).
    let continuity = null;
    if (d.recognizedOdometerStartText) {
      try {
        const prior = await db.collection("trips").where("vehicleId", "==", vehicle.id)
            .orderBy("endTime", "desc").limit(1).get();
        if (!prior.empty) {
          continuity = core.odometerContinuityReason(d.recognizedOdometerStartText, prior.docs[0].data().recognizedOdometerEnd);
        }
      } catch (e) {
        log.error(`finalizeTrip: falha ao checar continuidade de hodômetro: ${e}`);
      }
    }

    const nowMs = nowFn();
    const startMs = core.toMs(d.startTime);
    const endMs = core.toMs(d.endTime);
    const tripStart = new Date(startMs ?? nowMs);
    const tripEnd = new Date(endMs ?? nowMs);
    const cross = core.crossCheckOdometer({
      gpsKm: distance, startText: d.recognizedOdometerStartText, endText: d.recognizedOdometerEndText,
    });
    const clock = core.clockSkewReason(endMs, nowMs);
    const flagReason = core.joinReasons([continuity, cross.reason, clock]);
    const flaggedForReview = !!flagReason;

    const route = core.downsampleRoute(d.routePoints).map(([lat, lng]) => ({lat, lng}));
    const startOk = core.validCoord(d.startLat, d.startLng);
    const endOk = core.validCoord(d.endLat, d.endLng);

    const tripId = d.clientTripId ?
      `${uid}_${String(d.clientTripId).replace(/[^A-Za-z0-9_-]/g, "").slice(0, 50)}` : null;
    const tripRef = tripId ? db.collection("trips").doc(tripId) : db.collection("trips").doc();
    const recipient = core.creditRecipient(vehicle, uid);
    // Motorista de empresa: a viagem fica aguardando o gestor conferir placa,
    // hodômetro e itinerário. Só depois entra nos indicadores e gera crédito.
    const needsApproval = core.requiresApproval(uid, ctx.companyId);
    const creditNow = !needsApproval && results.creditsEarned > 0;

    const out = await db.runTransaction(async (tx) => {
      const existing = await tx.get(tripRef);
      if (existing.exists) {
        const e = existing.data();
        return {
          tripId: tripRef.id, duplicate: true,
          co2EmittedKg: e.co2EmittedKg, co2SavedKg: e.co2SavedKg,
          creditsEarned: e.creditsEarned, isEmission: (e.co2EmittedKg || 0) > 0 || !(e.co2SavedKg > 0),
          flaggedForReview: e.flaggedForReview === true,
          approvalStatus: core.approvalOf(e),
        };
      }
      tx.set(tripRef, {
        userId: uid,
        vehicleId: vehicle.id,
        vehicleType,
        licensePlate: core.normPlate(vehicle.licensePlate),
        vehicleName: vehicleDisplayName(vehicle, model),
        driverName: ctx.name,
        driverType: ctx.driverType,
        thirdPartyCompany: ctx.thirdPartyCompany,
        distanceKm: distance,
        startTime: tripStart,
        endTime: tripEnd,
        durationMinutes: Math.max(0, Math.round((tripEnd - tripStart) / 60000)),
        origin: d.origin || "Origem desconhecida",
        destination: d.destination || "Destino desconhecido",
        startLat: startOk ? Number(d.startLat) : null,
        startLng: startOk ? Number(d.startLng) : null,
        endLat: endOk ? Number(d.endLat) : null,
        endLng: endOk ? Number(d.endLng) : null,
        routePoints: route,
        co2EmittedKg: results.co2EmittedKg,
        co2SavedKg: results.co2SavedKg,
        isEmission: results.isEmission === true,
        creditsEarned: results.creditsEarned,
        createdAt: FieldValue.serverTimestamp(),
        ...(ctx.companyId ? {companyId: ctx.companyId} : {}),
        calculationMethod: "gps_server_verified",
        plateImageURL: d.plateImageURL || null,
        odometerStartImageURL: d.odometerStartImageURL || null,
        odometerEndImageURL: d.odometerEndImageURL || null,
        recognizedPlate: d.recognizedPlateText || null,
        recognizedOdometerStart: d.recognizedOdometerStartText || null,
        recognizedOdometerEnd: d.recognizedOdometerEndText || null,
        odometerStartKm: cross.startKm,
        odometerEndKm: cross.endKm,
        odometerKm: cross.odometerKm,
        flaggedForReview,
        flagReason,
        approvalStatus: needsApproval ? "pending" : "approved",
        ...(needsApproval ? {} : {reviewedBy: "auto"}),
        creditRecipientId: recipient,
        creditsGranted: creditNow,
        ...(pilot ? {pilotMode: true} : {}),
      });
      tx.delete(db.collection("active_trips").doc(uid));

      if (creditNow) {
        tx.set(db.collection("wallets").doc(recipient), {
          balance: FieldValue.increment(results.creditsEarned),
          userId: recipient,
        }, {merge: true});
        tx.set(db.collection("users").doc(recipient).collection("transactions").doc(), {
          userId: recipient,
          amount: results.creditsEarned,
          type: "credit_earned",
          description: recipient === uid ? "Créditos por viagem sustentável" : "Créditos por viagem sustentável (veículo da empresa)",
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      return {
        tripId: tripRef.id, ...results, flaggedForReview, duplicate: false,
        approvalStatus: needsApproval ? "pending" : "approved",
      };
    });
    return out;
  }

  // ------------------------------------------------------- rota calculada

  // Calculadora de rota (sem GPS): registra a viagem para os relatórios, mas
  // NÃO gera B2Y Coins — sem GPS nem fotos não há como comprovar o percurso.
  // Motorista de empresa também passa pela aprovação do gestor.
  async function saveManualTrip(request) {
    const uid = requireAuth(request);
    const d = request.data || {};
    const distance = Number(d.distanceKm);
    if (!d.vehicleId) throw new HttpsError("invalid-argument", "Escolha um veículo.");
    if (!(distance > 0.01) || distance > 3000) {
      throw new HttpsError("invalid-argument", "Distância inválida. Use entre 0,1 e 3.000 km.");
    }
    const ctx = await getUserCtx(uid);
    const vehicle = await loadVehicle(d.vehicleId);
    await assertCanDrive(ctx, vehicle);
    const {type: vehicleType, model} = await resolveVehicleType(vehicle);
    if (!vehicleType) {
      throw new HttpsError("failed-precondition", "Não foi possível determinar o tipo do veículo para calcular a emissão.");
    }
    const results = calculateTripEmissions(vehicleType, distance);
    if (results.isEmission && !(results.co2EmittedKg > 0)) {
      throw new HttpsError("failed-precondition", `Tipo de veículo sem fator de emissão cadastrado (${vehicleType}).`);
    }
    const needsApproval = core.requiresApproval(uid, ctx.companyId);
    const now = new Date(nowFn());
    const ref = db.collection("trips").doc();
    await ref.set({
      userId: uid,
      vehicleId: vehicle.id,
      vehicleType,
      licensePlate: core.normPlate(vehicle.licensePlate),
      vehicleName: vehicleDisplayName(vehicle, model),
      driverName: ctx.name,
      driverType: ctx.driverType,
      thirdPartyCompany: ctx.thirdPartyCompany,
      distanceKm: Math.round(distance * 100) / 100,
      startTime: now,
      endTime: now,
      durationMinutes: 0,
      origin: String(d.origin || "Origem desconhecida").slice(0, 120),
      destination: String(d.destination || "Destino desconhecido").slice(0, 120),
      routePoints: [],
      co2EmittedKg: results.co2EmittedKg,
      co2SavedKg: results.co2SavedKg,
      isEmission: results.isEmission === true,
      creditsEarned: 0,
      createdAt: FieldValue.serverTimestamp(),
      ...(ctx.companyId ? {companyId: ctx.companyId} : {}),
      calculationMethod: "manual_route",
      flaggedForReview: false,
      flagReason: null,
      approvalStatus: needsApproval ? "pending" : "approved",
      ...(needsApproval ? {} : {reviewedBy: "auto"}),
      creditRecipientId: core.creditRecipient(vehicle, uid),
      creditsGranted: false,
    });
    return {
      ok: true, tripId: ref.id, co2EmittedKg: results.co2EmittedKg, co2SavedKg: results.co2SavedKg,
      isEmission: results.isEmission, creditsEarned: 0, approvalStatus: needsApproval ? "pending" : "approved",
    };
  }

  // ------------------------------------------------------------------ cockpit

  async function getFleetCockpit(request) {
    const company = await requireCompany(request);
    const range = RANGES.includes((request.data || {}).range) ? request.data.range : "month";
    const now = nowFn();
    // Histórico inteiro: os períodos filtram por data e o "a compensar" precisa
    // de tudo o que foi aprovado e ainda não foi compensado.
    const [ctx, trips, offsets, pendingTrips] = await Promise.all([
      loadFleetContext(company),
      queryTrips(company.uid, 0, 20000),
      queryOffsets(company.uid, 0),
      queryPendingTrips(company.uid),
    ]);
    addManagerAsDriver(company, ctx.drivers, trips, ctx.active);
    const cockpit = core.buildCockpit({
      trips, pendingTrips, active: ctx.active, vehicles: ctx.vehicles, drivers: ctx.drivers, offsets, now, range,
    });
    // Rastreabilidade para o relatório. Se a leitura dos créditos falhar, o cockpit continua.
    let certified = [];
    try {
      const snap = await db.collection("certified_offset_orders").where("companyId", "==", company.uid).limit(500).get();
      certified = snap.docs.map((x) => ({id: x.id, ...x.data()}));
    } catch (e) {
      log.warn(`fleet: créditos certificados indisponíveis para o relatório. ${e.message || e}`);
    }
    cockpit.traceability = core.buildTraceability({
      trips: [...trips, ...pendingTrips.filter((p) => !trips.some((t) => t.id === p.id))],
      offsets, certified, tables: emissionTables, now, issuedBy: company.data.fullName || company.data.tradeName || company.data.companyName || "",
    });
    return cockpit;
  }

  async function getFleetTrips(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    const now = nowFn();
    const bounds = core.periodBounds(now);
    const fromMs = core.toMs(d.fromMs) ?? (d.range === "all" ? 0 : bounds[RANGES.includes(d.range) ? d.range : "month"]);
    const toMsV = core.toMs(d.toMs) ?? now + core.DAY_MS;
    const limit = Math.min(Math.max(parseInt(d.limit, 10) || 100, 1), MAX_TRIPS_LIST);

    const status = ["pending", "approved", "rejected"].includes(d.status) ? d.status : "all";
    // "Aguardando aprovação" ignora o período: pendente antiga precisa aparecer.
    const [ctx, trips] = await Promise.all([
      loadFleetContext(company),
      status === "pending" ? queryPendingTrips(company.uid) : queryTrips(company.uid, fromMs),
    ]);
    addManagerAsDriver(company, ctx.drivers, trips, ctx.active);
    const drivers = new Map(ctx.drivers.map((x) => [x.id, x]));
    const vehicles = new Map(ctx.vehicles.map((x) => [x.id, x]));

    let rows = trips.map((t) => {
      const n = core.normalizeTrip(t);
      const drv = drivers.get(t.userId) || {};
      const veh = vehicles.get(t.vehicleId) || {};
      return {
        id: t.id,
        driverId: t.userId,
        driverName: t.driverName || drv.fullName || "Motorista",
        driverType: t.driverType || drv.driverType || "own",
        thirdPartyCompany: t.thirdPartyCompany || drv.thirdPartyCompany || null,
        vehicleId: t.vehicleId,
        plate: t.licensePlate || veh.licensePlate || t.recognizedPlate || "",
        vehicleName: t.vehicleName || veh.name || "",
        origin: t.origin || "",
        destination: t.destination || "",
        startMs: n.startMs,
        endMs: n.endMs,
        durationMinutes: t.durationMinutes ?? (n.startMs && n.endMs ? Math.round((n.endMs - n.startMs) / 60000) : null),
        distanceKm: Math.round(n.km * 100) / 100,
        odometerKm: t.odometerKm ?? null,
        odometerStart: t.recognizedOdometerStart || null,
        odometerEnd: t.recognizedOdometerEnd || null,
        co2Kg: Math.round(n.co2Kg * 100) / 100,
        co2SavedKg: Math.round(n.co2SavedKg * 100) / 100,
        flagged: n.flagged,
        flagReason: t.flagReason || null,
        plateImageURL: t.plateImageURL || null,
        odometerStartImageURL: t.odometerStartImageURL || null,
        odometerEndImageURL: t.odometerEndImageURL || null,
        hasRoute: Array.isArray(t.routePoints) && t.routePoints.length > 1,
        approvalStatus: n.approval,
        // Alerta/falta de foto só importa enquanto a viagem espera conferência.
        needsAttention: n.approval === "pending" && n.attention,
        pilotMode: t.pilotMode === true,
        creditsEarned: Number(t.creditsEarned) || 0,
        reviewedBy: t.reviewedBy || null,
        reviewedAtMs: core.toMs(t.reviewedAt),
        reviewNote: t.reviewNote || null,
        recognizedPlate: t.recognizedPlate || null,
      };
    }).filter((r) => r.endMs !== null && (status === "pending" || r.endMs >= fromMs) && r.endMs <= toMsV);

    if (status !== "all") rows = rows.filter((r) => r.approvalStatus === status);

    if (d.driverId) rows = rows.filter((r) => r.driverId === d.driverId);
    if (d.vehicleId) rows = rows.filter((r) => r.vehicleId === d.vehicleId);
    if (d.onlyFlagged === true) rows = rows.filter((r) => r.flagged);
    if (d.driverType && core.DRIVER_TYPES.includes(d.driverType)) rows = rows.filter((r) => r.driverType === d.driverType);

    rows.sort((a, b) => b.endMs - a.endMs);
    return {total: rows.length, truncated: rows.length > limit, trips: rows.slice(0, limit)};
  }

  // --------------------------------------------------------------- aprovação

  // Aprova ou recusa UMA viagem de motorista da empresa. Idempotente:
  // repetir a mesma decisão não muda nada nem credita duas vezes.
  async function applyReview(company, tripId, decision, note) {
    const ref = db.collection("trips").doc(String(tripId));
    const result = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Viagem não encontrada.");
      const t = snap.data();
      if (t.companyId !== company.uid) {
        throw new HttpsError("permission-denied", "Essa viagem não pertence à sua empresa.");
      }
      const current = core.approvalOf(t);
      const target = decision === "approve" ? "approved" : "rejected";
      if (current === target) return {changed: false, status: current, driverId: t.userId};
      if (current === "approved") {
        throw new HttpsError("failed-precondition",
            "Essa viagem já foi aprovada e entrou nos indicadores. Ela não pode mais ser recusada.");
      }
      const patch = {
        approvalStatus: target,
        reviewedBy: company.uid,
        reviewedAt: FieldValue.serverTimestamp(),
        reviewNote: note || null,
      };
      const credits = Number(t.creditsEarned) || 0;
      if (target === "approved" && credits > 0 && t.creditsGranted !== true) {
        const recipient = t.creditRecipientId || t.userId;
        patch.creditsGranted = true;
        tx.set(db.collection("wallets").doc(recipient), {
          balance: FieldValue.increment(credits),
          userId: recipient,
        }, {merge: true});
        tx.set(db.collection("users").doc(recipient).collection("transactions").doc(), {
          userId: recipient,
          amount: credits,
          type: "credit_earned",
          description: recipient === t.userId ?
            "Créditos por viagem sustentável (aprovada pela empresa)" :
            "Créditos por viagem sustentável (veículo da empresa)",
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      tx.update(ref, patch);
      return {changed: true, status: target, driverId: t.userId, plate: t.licensePlate || null};
    });
    if (result.changed) {
      await db.collection("fleet_audit").add({
        type: decision === "approve" ? "trip_approved" : "trip_rejected",
        by: company.uid, companyId: company.uid, tripId: String(tripId),
        driverId: result.driverId || null, licensePlate: result.plate || null,
        note: note || null, at: FieldValue.serverTimestamp(),
      });
    }
    return result;
  }

  async function reviewTrip(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    if (!d.tripId) throw new HttpsError("invalid-argument", "tripId ausente.");
    if (!["approve", "reject"].includes(d.decision)) {
      throw new HttpsError("invalid-argument", "Decisão inválida. Use aprovar ou recusar.");
    }
    const note = String(d.note || "").trim().slice(0, 300);
    if (d.decision === "reject" && note.length < 3) {
      throw new HttpsError("invalid-argument", "Informe o motivo da recusa para o motorista entender.");
    }
    const r = await applyReview(company, d.tripId, d.decision, note);
    return {ok: true, status: r.status, changed: r.changed};
  }

  // Aprova várias de uma vez. Viagem com alerta ou sem evidência completa
  // NÃO entra no lote: precisa ser aberta e conferida uma a uma.
  async function reviewTripsBulk(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    const ids = Array.isArray(d.tripIds) ? [...new Set(d.tripIds.map(String))] : [];
    if (ids.length === 0) throw new HttpsError("invalid-argument", "Nenhuma viagem selecionada.");
    if (ids.length > 100) throw new HttpsError("invalid-argument", "Selecione no máximo 100 viagens por vez.");
    const approved = [];
    const skipped = [];
    const failed = [];
    for (const id of ids) {
      try {
        const snap = await db.collection("trips").doc(id).get();
        if (!snap.exists || snap.data().companyId !== company.uid) {
          failed.push({id, reason: "not_found"});
          continue;
        }
        const t = snap.data();
        if (core.approvalOf(t) !== "pending") {
          skipped.push({id, reason: "not_pending"});
          continue;
        }
        if (core.tripNeedsAttention(t)) {
          skipped.push({id, reason: "needs_attention"});
          continue;
        }
        await applyReview(company, id, "approve", "");
        approved.push(id);
      } catch (e) {
        log.error(`reviewTripsBulk: falha na viagem ${id}: ${e}`);
        failed.push({id, reason: "error"});
      }
    }
    return {ok: true, approved: approved.length, approvedIds: approved, skipped, failed};
  }

  // ------------------------------------------------------------- motoristas

  async function updateDriver(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    if (!d.driverId) throw new HttpsError("invalid-argument", "driverId ausente.");
    const ref = db.collection("users").doc(String(d.driverId));
    const snap = await ref.get();
    if (!snap.exists || snap.data().companyId !== company.uid) {
      throw new HttpsError("permission-denied", "Esse motorista não pertence à sua empresa.");
    }
    const patch = {};
    if (typeof d.active === "boolean") patch.driverActive = d.active;
    if (d.driverType !== undefined) {
      if (!core.DRIVER_TYPES.includes(d.driverType)) throw new HttpsError("invalid-argument", "Tipo de motorista inválido.");
      patch.driverType = d.driverType;
    }
    if (d.thirdPartyCompany !== undefined) patch.thirdPartyCompany = String(d.thirdPartyCompany || "").slice(0, 80) || null;
    if (d.phone !== undefined) patch.phone = String(d.phone || "").slice(0, 25) || null;
    if (Object.keys(patch).length === 0) throw new HttpsError("invalid-argument", "Nada para atualizar.");
    await ref.update(patch);
    if (patch.driverActive === false) {
      await db.collection("active_trips").doc(String(d.driverId)).delete();
      const prev = snap.data().assignedVehicleId;
      if (prev) await releaseAssignment(String(d.driverId), prev);
    }
    return {ok: true};
  }

  // Remove a ligação motorista <-> veículo dos dois lados (se ainda for dele).
  async function releaseAssignment(driverId, vehicleId) {
    const vref = db.collection("vehicles").doc(String(vehicleId));
    const vsnap = await vref.get();
    if (vsnap.exists && vsnap.data().assignedDriverId === driverId) {
      await vref.update({assignedDriverId: FieldValue.delete(), assignedDriverName: FieldValue.delete()});
    }
    await db.collection("users").doc(driverId).update({assignedVehicleId: FieldValue.delete()});
  }

  // --------------------------------------------- atribuição de veículo (gestor)

  // Gestor reserva um veículo da frota para um motorista (ou libera, com vehicleId nulo).
  async function assignVehicle(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    if (!d.driverId) throw new HttpsError("invalid-argument", "driverId ausente.");
    const driverId = String(d.driverId);
    const vehicleId = d.vehicleId ? String(d.vehicleId) : null;

    const out = await db.runTransaction(async (tx) => {
      const driverRef = db.collection("users").doc(driverId);
      const driverSnap = await tx.get(driverRef);
      if (!driverSnap.exists || driverSnap.data().companyId !== company.uid) {
        throw new HttpsError("permission-denied", "Esse motorista não pertence à sua empresa.");
      }
      const driver = driverSnap.data();
      const prevVehicleId = driver.assignedVehicleId || null;

      let vehicleRef = null;
      let vehicle = null;
      let otherDriverRef = null;
      if (vehicleId) {
        vehicleRef = db.collection("vehicles").doc(vehicleId);
        const vsnap = await tx.get(vehicleRef);
        if (!vsnap.exists) throw new HttpsError("not-found", "Veículo não encontrado.");
        vehicle = vsnap.data();
        if (!core.isCompanyOwned(vehicle) || vehicle.companyId !== company.uid) {
          throw new HttpsError("permission-denied", "Só veículos da frota da sua empresa podem ser atribuídos.");
        }
        if (driver.driverActive === false) {
          throw new HttpsError("failed-precondition", "Reative o motorista antes de atribuir um veículo.");
        }
        if (vehicle.assignedDriverId && vehicle.assignedDriverId !== driverId) {
          otherDriverRef = db.collection("users").doc(String(vehicle.assignedDriverId));
        }
      }
      let prevRef = null;
      if (prevVehicleId && prevVehicleId !== vehicleId) prevRef = db.collection("vehicles").doc(prevVehicleId);
      const prevSnap = prevRef ? await tx.get(prevRef) : null;
      const otherSnap = otherDriverRef ? await tx.get(otherDriverRef) : null;

      // Escritas (todas as leituras já foram feitas).
      if (prevSnap && prevSnap.exists && prevSnap.data().assignedDriverId === driverId) {
        tx.update(prevRef, {assignedDriverId: FieldValue.delete(), assignedDriverName: FieldValue.delete()});
      }
      if (otherSnap && otherSnap.exists && otherSnap.data().assignedVehicleId === vehicleId) {
        tx.update(otherDriverRef, {assignedVehicleId: FieldValue.delete()});
      }
      if (vehicleRef) {
        tx.update(vehicleRef, {assignedDriverId: driverId, assignedDriverName: driver.fullName || "Motorista"});
        tx.update(driverRef, {assignedVehicleId: vehicleId});
      } else {
        tx.update(driverRef, {assignedVehicleId: FieldValue.delete()});
      }
      return {
        driverName: driver.fullName || "Motorista",
        plate: vehicle ? core.normPlate(vehicle.licensePlate) : null,
      };
    });

    await db.collection("fleet_audit").add({
      type: vehicleId ? "vehicle_assigned" : "vehicle_released",
      by: company.uid,
      companyId: company.uid,
      driverId,
      vehicleId,
      licensePlate: out.plate,
      at: FieldValue.serverTimestamp(),
    });
    return {ok: true, driverName: out.driverName, vehicleId};
  }

  // --------------------------------------- veículos para o motorista escolher

  // Frota da empresa do motorista com o status de cada veículo:
  //  mine_in_use | assigned_to_me | available | reserved | in_use
  async function getDriverVehicles(request) {
    const uid = requireAuth(request);
    const ctx = await getUserCtx(uid);
    if (!ctx.companyId) return {hasCompany: false, active: ctx.active, assignedVehicleId: null, vehicles: []};
    if (!ctx.active) return {hasCompany: true, active: false, assignedVehicleId: null, vehicles: []};

    const [vehSnap, actSnap] = await Promise.all([
      db.collection("vehicles").where("companyId", "==", ctx.companyId).limit(500).get(),
      db.collection("active_trips").where("companyId", "==", ctx.companyId).limit(500).get(),
    ]);
    const now = nowFn();
    const busy = new Map();
    for (const doc of actSnap.docs) {
      const a = doc.data();
      const last = core.toMs(a.lastPingAt) ?? core.toMs(a.startTime);
      if (a.vehicleId && last !== null && now - last < core.ABANDONED_MS) {
        busy.set(a.vehicleId, {driverId: doc.id, driverName: a.driverName || "outro motorista"});
      }
    }
    const raw = vehSnap.docs.map((x) => ({id: x.id, ...x.data()}))
        .filter((v) => core.isCompanyOwned(v) && v.companyId === ctx.companyId);
    const mapped = await mapVehicles(raw);
    const vehicles = mapped.map((v) => {
      const use = busy.get(v.id) || null;
      let status = "available";
      if (use) status = use.driverId === uid ? "mine_in_use" : "in_use";
      else if (v.assignedDriverId === uid) status = "assigned_to_me";
      else if (v.assignedDriverId) status = "reserved";
      return {
        id: v.id, name: v.name, licensePlate: v.licensePlate, type: v.type, category: v.category,
        status,
        busyWith: status === "in_use" ? use.driverName : null,
        reservedFor: status === "reserved" ? (v.assignedDriverName || "outro motorista") : null,
      };
    });
    const order = {mine_in_use: 0, assigned_to_me: 1, available: 2, reserved: 3, in_use: 4};
    vehicles.sort((a, b) => (order[a.status] - order[b.status]) || a.name.localeCompare(b.name));
    const mine = vehicles.find((v) => v.status === "assigned_to_me" || v.status === "mine_in_use");
    return {hasCompany: true, active: true, assignedVehicleId: (mine && mine.id) || null, vehicles};
  }

  // ------------------------------------------ criação de motorista (gestor)

  // Criar o login pelo servidor (Admin SDK) evita os 400 do cadastro feito no
  // celular (e-mail repetido, senha fraca, cadastro bloqueado) e devolve uma
  // mensagem que o gestor entende.
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
  const PW_CHARS = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";

  function getAuth() {
    const a = typeof deps.auth === "function" ? deps.auth() : deps.auth;
    if (!a) throw new HttpsError("failed-precondition", "Criação de acesso indisponível no servidor.");
    return a;
  }

  // Senha temporária legível (sem 0/O, 1/l/I), gerada com fonte segura.
  function generatePassword(len = 10) {
    let out = "";
    for (let i = 0; i < len; i++) out += PW_CHARS[crypto.randomInt(PW_CHARS.length)];
    return out;
  }

  async function createDriver(request) {
    const company = await requireCompany(request);
    const d = request.data || {};

    const name = String(d.name || "").trim().replace(/\s+/g, " ");
    if (name.length < 3 || name.length > 80) {
      throw new HttpsError("invalid-argument", "Informe o nome completo do motorista (3 a 80 letras).");
    }
    const email = String(d.email || "").trim().toLowerCase();
    if (!EMAIL_RE.test(email) || email.length > 120) {
      throw new HttpsError("invalid-argument", "E-mail inválido. Confira se tem @ e o final (ex.: joao@empresa.com.br).");
    }
    const driverType = d.driverType === undefined || d.driverType === null ? "own" : d.driverType;
    if (!core.DRIVER_TYPES.includes(driverType)) {
      throw new HttpsError("invalid-argument", "Tipo de motorista inválido.");
    }
    const thirdPartyCompany = String(d.thirdPartyCompany || "").trim().slice(0, 80);
    if (driverType === "third_party" && !thirdPartyCompany) {
      throw new HttpsError("invalid-argument", "Informe a empresa do motorista terceiro.");
    }
    const phone = String(d.phone || "").trim().slice(0, 25);

    let password = typeof d.password === "string" ? d.password : "";
    const passwordGenerated = password.length === 0;
    if (passwordGenerated) password = generatePassword();
    if (password.length < 6 || password.length > 64) {
      throw new HttpsError("invalid-argument", "A senha precisa ter de 6 a 64 caracteres.");
    }

    // Confere o veículo ANTES de criar o login, para não deixar motorista pela metade.
    const vehicleId = d.vehicleId ? String(d.vehicleId) : null;
    if (vehicleId) {
      const vehicle = await loadVehicle(vehicleId);
      if (!core.isCompanyOwned(vehicle) || vehicle.companyId !== company.uid) {
        throw new HttpsError("permission-denied", "Só veículos da frota da sua empresa podem ser atribuídos.");
      }
    }

    let record;
    try {
      record = await getAuth().createUser({email, password, displayName: name, emailVerified: false});
    } catch (e) {
      const c = (e && e.code) || "";
      if (c === "auth/email-already-exists") {
        throw new HttpsError("already-exists",
            "Esse e-mail já tem cadastro no B2Y Carbon. Use outro e-mail para este motorista (ou peça a ele para entrar com o e-mail que já tem).");
      }
      if (c === "auth/invalid-email") throw new HttpsError("invalid-argument", "E-mail inválido.");
      if (c === "auth/invalid-password") {
        throw new HttpsError("invalid-argument", "Senha inválida. Use de 6 a 64 caracteres.");
      }
      if (e instanceof HttpsError) throw e;
      log.error(`createDriver: falha ao criar login (${c}) ${e && e.message}`);
      throw new HttpsError("internal", "Não foi possível criar o login agora. Tente novamente em instantes.");
    }

    const uid = record.uid;
    try {
      const doc = {
        uid, email, fullName: name, accountType: "PF", companyId: company.uid,
        segments: ["vehicle"], segmentsSource: "company_driver",
        driverType, driverActive: true, createdAt: FieldValue.serverTimestamp(),
      };
      if (driverType === "third_party") doc.thirdPartyCompany = thirdPartyCompany;
      if (phone) doc.phone = phone;
      await db.collection("users").doc(uid).set(doc);
      await db.collection("wallets").doc(uid).set({
        balance: 0.0, locked_balance: 0.0, userId: uid, createdAt: FieldValue.serverTimestamp(),
      });
      await db.collection("fleet_audit").add({
        type: "driver_created", by: company.uid, companyId: company.uid,
        driverId: uid, driverType, at: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // Desfaz o login para o gestor poder tentar de novo com o mesmo e-mail.
      try {
        await getAuth().deleteUser(uid);
      } catch (e2) {
        log.error(`createDriver: login ${uid} ficou órfão: ${e2 && e2.message}`);
      }
      log.error(`createDriver: falha ao gravar o motorista: ${e && e.message}`);
      throw new HttpsError("internal", "Não foi possível salvar o motorista agora. Tente novamente.");
    }

    let vehicleAssigned = false;
    let vehicleError = null;
    if (vehicleId) {
      try {
        await assignVehicle({auth: {uid: company.uid}, data: {driverId: uid, vehicleId}});
        vehicleAssigned = true;
      } catch (e) {
        vehicleError = (e && e.message) || "Não foi possível atribuir o veículo.";
      }
    }
    return {ok: true, driverId: uid, email, password, passwordGenerated, vehicleAssigned, vehicleError};
  }

  // Gera uma nova senha temporária (motorista esqueceu ou o gestor perdeu a mensagem).
  async function resetDriverPassword(request) {
    const company = await requireCompany(request);
    const d = request.data || {};
    if (!d.driverId) throw new HttpsError("invalid-argument", "driverId ausente.");
    const driverId = String(d.driverId);
    const snap = await db.collection("users").doc(driverId).get();
    if (!snap.exists || snap.data().companyId !== company.uid || driverId === company.uid) {
      throw new HttpsError("permission-denied", "Esse motorista não pertence à sua empresa.");
    }
    let password = typeof d.password === "string" ? d.password : "";
    if (password.length === 0) password = generatePassword();
    if (password.length < 6 || password.length > 64) {
      throw new HttpsError("invalid-argument", "A senha precisa ter de 6 a 64 caracteres.");
    }
    try {
      await getAuth().updateUser(driverId, {password});
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      log.error(`resetDriverPassword: ${e && e.code} ${e && e.message}`);
      throw new HttpsError("internal", "Não foi possível gerar a nova senha agora. Tente novamente.");
    }
    await db.collection("fleet_audit").add({
      type: "driver_password_reset", by: company.uid, companyId: company.uid,
      driverId, at: FieldValue.serverTimestamp(),
    });
    const u = snap.data();
    return {ok: true, driverId, email: u.email || null, name: u.fullName || "Motorista", phone: u.phone || null, password};
  }

  return {startTrip, pingTrip, cancelTrip, finalizeTrip, getFleetCockpit, getFleetTrips, updateDriver,
    assignVehicle, getDriverVehicles, createDriver, resetDriverPassword, reviewTrip, reviewTripsBulk, saveManualTrip, _helpers: {
    getUserCtx, assertCanDrive, queryTrips, queryPendingTrips,
  }};
}

function createFleetFunctions(deps) {
  const h = createFleetHandlers(deps);
  const wrap = (fn) => onCall(OPTS, (req) => fn(req));
  return {
    startTrip: wrap(h.startTrip),
    pingTrip: onCall({...OPTS, memory: "256MiB"}, (req) => h.pingTrip(req)),
    cancelTrip: wrap(h.cancelTrip),
    finalizeTrip: wrap(h.finalizeTrip),
    getFleetCockpit: wrap(h.getFleetCockpit),
    getFleetTrips: wrap(h.getFleetTrips),
    updateDriver: wrap(h.updateDriver),
    assignVehicle: wrap(h.assignVehicle),
    getDriverVehicles: wrap(h.getDriverVehicles),
    createDriver: wrap(h.createDriver),
    resetDriverPassword: wrap(h.resetDriverPassword),
    reviewTrip: wrap(h.reviewTrip),
    reviewTripsBulk: wrap(h.reviewTripsBulk),
    saveManualTrip: wrap(h.saveManualTrip),
  };
}

module.exports = {createFleetHandlers, createFleetFunctions};
