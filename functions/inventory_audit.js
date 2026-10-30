// functions/inventory_audit.js
//
// Inventário de emissões com trilha de auditoria.
//  - Toda gravação passa por aqui (o app não escreve direto no Firestore).
//  - Cada ação vira um evento numa cadeia com hash encadeado (audit_events),
//    que o cliente não consegue alterar.
//  - Documentos de evidência recebem SHA-256 calculado no servidor.
//  - A pré-validação é automática e determinística. A B2Y Carbon NÃO audita,
//    NÃO verifica e NÃO certifica: o dossiê é preparado para um verificador
//    independente.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const crypto = require("crypto");
const rules = require("./inventory_rules");
const chain = require("./inventory_chain");
const imp = require("./inventory_import");
const sectorGuides = require("./sector_guides");
const {createAuditLog} = require("./audit_log");
const {createAccess, createDirectory} = require("./company_access");
const brFactors = require("./factor_data/br_reference.json");


const OPTS = {region: "southamerica-east1", memory: "256MiB"};
const BUCKET = "b2y-carbon-app.firebasestorage.app";
const MAX_DOC_BYTES = 20 * 1024 * 1024;
const DISCLAIMER =
  "Dossiê preparado pela plataforma B2Y Carbon a partir de dados declarados pela empresa. " +
  "A B2Y Carbon não audita, não verifica e não certifica este inventário e não é organismo de verificação. " +
  "A pré-validação é automática. A verificação deve ser feita por um organismo independente.";

function createInventoryHandlers(deps) {
  const {db, FieldValue, Timestamp, FieldPath} = deps;
  const accessResolver = createAccess({db, now: deps.now});
  const directory = createDirectory({db});
  const auditLog = createAuditLog({db, FieldValue, Timestamp});
  const {chainStateOf} = auditLog;
  // need: read | write | submit. O dono usa o próprio login; a equipe informa data.companyId.
  const access = (request, need) => accessResolver.resolve(request, need);
  const bucketOf = deps.bucket || (() => require("firebase-admin").storage().bucket(BUCKET));

  function requireAuth(request) {
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "Faça login para continuar.");
    }
    return request.auth.uid;
  }

  function cleanText(v, max) {
    return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
  }

  function optNumber(v) {
    if (v === undefined || v === null || v === "") return null;
    const n = Number(v);
    if (!Number.isFinite(n) || n < 0) {
      throw new HttpsError("invalid-argument", "Número inválido nos dados de atividade.");
    }
    return n;
  }

  function checkYear(v) {
    const y = Number(v);
    const now = new Date().getFullYear();
    if (!Number.isInteger(y) || y < 2000 || y > now + 1) {
      throw new HttpsError("invalid-argument", "Ano inválido.");
    }
    return y;
  }

  function snapshotOf(d) {
    return {
      year: d.year,
      scope: d.scope,
      category: d.category,
      tco2e: d.tco2e,
      method: d.method,
      verification: d.verification,
      verifier: d.verifier || "",
      activityQty: d.activityQty === undefined ? null : d.activityQty,
      activityUnit: d.activityUnit || "",
      factor: d.factor === undefined ? null : d.factor,
      factorSource: d.factorSource || "",
      notes: d.notes || "",
      ...(d.facility ? {facility: d.facility} : {}),
    };
  }

  function sanitizeDeclaration(d) {
    const year = checkYear(d.year);
    const scope = Number(d.scope);
    const category = cleanText(d.category, 60);
    if (![1, 2, 3].includes(scope) || rules.CATEGORY_SCOPE[category] !== scope) {
      throw new HttpsError("invalid-argument", "Categoria incompatível com o escopo.");
    }
    const method = cleanText(d.method, 20);
    if (!rules.METHODS.includes(method)) {
      throw new HttpsError("invalid-argument", "Método inválido.");
    }
    const verification = cleanText(d.verification, 20);
    if (!rules.VERIFICATIONS.includes(verification)) {
      throw new HttpsError("invalid-argument", "Tipo de verificação inválido.");
    }
    const verifier = verification === "third_party" ? cleanText(d.verifier, 160) : "";
    if (verification === "third_party" && !verifier) {
      throw new HttpsError("invalid-argument", "Informe quem verificou este dado.");
    }
    const activityQty = optNumber(d.activityQty);
    const factor = optNumber(d.factor);
    let tons = optNumber(d.tco2e);
    if ((tons === null || tons <= 0) && activityQty && factor) {
      tons = (activityQty * factor) / 1000;
    }
    if (tons === null || !(tons > 0)) {
      throw new HttpsError("invalid-argument", "Informe as emissões em tCO2e (maior que zero).");
    }
    return {
      year,
      scope,
      category,
      tco2e: Math.round(tons * 1e6) / 1e6,
      method,
      verification,
      verifier,
      notes: cleanText(d.notes, 1500),
      activityQty,
      activityUnit: cleanText(d.activityUnit, 40),
      factor,
      factorSource: cleanText(d.factorSource, 200),
      facility: cleanText(d.facility, 80),
    };
  }

  function appendEvents(tx, companyId, actor, chainState, events) {
    return auditLog.appendEvents(tx, companyId, actor, chainState, events);
  }

  // Se o ano já tinha sido enviado a um verificador e algo mudou, volta a rascunho.
  function reopenIfSubmitted(tx, cycleRef, cycleSnap, year, events) {
    if (cycleSnap.exists && cycleSnap.data().status === "submitted_for_verification") {
      tx.set(cycleRef, {status: "draft", reopenedAt: FieldValue.serverTimestamp()}, {merge: true});
      events.push({
        type: "cycle_reopened",
        year,
        summary: `Inventário ${year} voltou a rascunho porque houve alteração depois do envio.`,
        data: {year, previousPackageHash: cycleSnap.data().packageHash || ""},
      });
    }
  }

  const label = (key) => rules.CATEGORY_LABELS[key] || key;

  // ---------------------------------------------------------------------------
  // Declarações
  // ---------------------------------------------------------------------------

  const saveEmissionDeclaration = async (request) => {
    const {companyId, actor} = await access(request, "write");
    const raw = request.data || {};
    const input = sanitizeDeclaration(raw);
    const isUpdate = typeof raw.id === "string" && raw.id.length > 0;
    const declRef = isUpdate ?
      db.collection("emission_declarations").doc(raw.id) :
      db.collection("emission_declarations").doc();
    const chainRef = db.collection("audit_chains").doc(companyId);

    const result = await db.runTransaction(async (tx) => {
      const declSnap = await tx.get(declRef);
      if (isUpdate) {
        if (!declSnap.exists || declSnap.data().companyId !== companyId) {
          throw new HttpsError("not-found", "Lançamento não encontrado.");
        }
      }
      const old = isUpdate ? declSnap.data() : null;
      const years = new Set([input.year]);
      if (old) years.add(old.year);
      const cycleRefs = [...years].map((y) => ({year: y, ref: db.collection("inventory_cycles").doc(`${companyId}_${y}`)}));
      const cycleSnaps = await Promise.all(cycleRefs.map((c) => tx.get(c.ref)));
      const chainSnap = await tx.get(chainRef);

      const events = [];
      cycleRefs.forEach((c, i) => reopenIfSubmitted(tx, c.ref, cycleSnaps[i], c.year, events));

      const record = {
        companyId: companyId,
        ...input,
        evidenceUrl: old ? old.evidenceUrl || "" : "",
        evidenceName: old ? old.evidenceName || "" : "",
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: actor.uid,
      };
      if (!isUpdate) {
        record.createdAt = FieldValue.serverTimestamp();
        record.createdBy = actor.uid;
      }
      tx.set(declRef, record, {merge: true});

      events.push({
        type: isUpdate ? "declaration_updated" : "declaration_created",
        year: input.year,
        refId: declRef.id,
        summary: `${label(input.category)}: ${input.tco2e} tCO2e (${input.year})`,
        data: {after: snapshotOf(input), before: old ? snapshotOf(old) : null},
      });
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), events);

      const rc = rules.recalculation({...input});
      return {
        id: declRef.id,
        recalculationWarning: rc && rc.rel > 0.01 && rc.diff > 0.01 ?
          `O valor informado difere do cálculo quantidade x fator (${rc.expected.toFixed(2)} t).` : "",
      };
    });
    return result;
  };

  const deleteEmissionDeclaration = async (request) => {
    const {companyId, actor} = await access(request, "write");
    const id = cleanText((request.data || {}).id, 80);
    if (!id) throw new HttpsError("invalid-argument", "Lançamento não informado.");
    const declRef = db.collection("emission_declarations").doc(id);
    const chainRef = db.collection("audit_chains").doc(companyId);

    await db.runTransaction(async (tx) => {
      const declSnap = await tx.get(declRef);
      if (!declSnap.exists || declSnap.data().companyId !== companyId) {
        throw new HttpsError("not-found", "Lançamento não encontrado.");
      }
      const old = declSnap.data();
      const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${old.year}`);
      const cycleSnap = await tx.get(cycleRef);
      const linked = await tx.get(db.collection("audit_documents")
          .where("companyId", "==", companyId).where("declarationId", "==", id));
      const chainSnap = await tx.get(chainRef);

      const events = [];
      reopenIfSubmitted(tx, cycleRef, cycleSnap, old.year, events);
      linked.docs.forEach((d) => tx.update(d.ref, {declarationId: ""}));
      tx.delete(declRef);
      events.push({
        type: "declaration_deleted",
        year: old.year,
        refId: id,
        summary: `Lançamento removido: ${label(old.category)} (${old.year})`,
        data: {before: snapshotOf(old), documentsUnlinked: linked.size},
      });
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), events);
    });
    return {ok: true};
  };


  // ---------------------------------------------------------------------------
  // Importação em lote (planilha CSV) e referências
  // ---------------------------------------------------------------------------

  // Tudo ou nada: se uma linha tem problema, nada é gravado. A mesma planilha
  // (mesmo conteúdo) não entra duas vezes, para não duplicar emissões.
  const importEmissionDeclarations = async (request) => {
    const {companyId, actor} = await access(request, "write");
    const raw = request.data || {};
    const year = checkYear(raw.year);
    const csvText = String(raw.csvText || "");
    const fileName = cleanText(raw.fileName, 160) || "planilha.csv";
    const dryRun = raw.dryRun !== false;

    const parsed = imp.parseInventoryCsv(csvText, rules.CATEGORY_LABELS);
    if (!parsed.rows.length) {
      throw new HttpsError("invalid-argument", parsed.problems[0] || "A planilha não tem linhas.");
    }
    const sha256 = chain.sha256(csvText);

    const items = [];
    const errors = [];
    const warnings = [];
    parsed.rows.forEach((r) => {
      if (r.error) {
        errors.push({line: r.line, message: r.error});
        return;
      }
      try {
        const hasCalc = r.raw.activityQty && r.raw.factor;
        const input = sanitizeDeclaration({
          ...r.raw,
          year,
          scope: rules.CATEGORY_SCOPE[r.raw.category],
          method: r.raw.method || (hasCalc ? "calculado" : "estimado"),
          verification: "declared",
        });
        const rc = rules.recalculation({...input});
        if (rc && rc.rel > 0.01 && rc.diff > 0.01) {
          warnings.push({line: r.line, message: `O valor informado difere de quantidade x fator (${rc.expected.toFixed(2)} t).`});
        }
        if (!input.facility) {
          warnings.push({line: r.line, message: "Sem unidade operacional."});
        }
        items.push({line: r.line, input});
      } catch (e) {
        errors.push({line: r.line, message: e.message || "Linha inválida."});
      }
    });

    const decls = items.map((i) => ({...i.input}));
    const totals = totalsOf(decls);
    const preview = {
      dryRun, fileName, sha256, year,
      rows: parsed.rows.length, valid: items.length,
      errors, warnings, problems: parsed.problems,
      totals, byFacility: totalsByFacility(decls),
    };
    if (dryRun) return preview;

    if (errors.length) {
      throw new HttpsError("failed-precondition",
          `Corrija ${errors.length} linha(s) da planilha antes de importar. Nada foi gravado.`);
    }

    const importRef = db.collection("inventory_imports").doc(`${companyId}_${sha256.slice(0, 32)}`);
    const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${year}`);
    const chainRef = db.collection("audit_chains").doc(companyId);
    await db.runTransaction(async (tx) => {
      const prior = await tx.get(importRef);
      if (prior.exists) {
        // Só bloqueia se os lançamentos dessa planilha ainda existem.
        const alive = await tx.get(db.collection("emission_declarations")
            .where("companyId", "==", companyId).where("importSha256", "==", sha256).limit(1));
        if (!alive.empty) {
          throw new HttpsError("already-exists", "Esta planilha já foi importada. Importar de novo duplicaria as emissões.");
        }
      }
      const cycleSnap = await tx.get(cycleRef);
      const chainSnap = await tx.get(chainRef);
      const events = [];
      reopenIfSubmitted(tx, cycleRef, cycleSnap, year, events);
      items.forEach((it) => {
        const ref = db.collection("emission_declarations").doc();
        tx.set(ref, {
          companyId: companyId, ...it.input, evidenceUrl: "", evidenceName: "",
          importSha256: sha256, importLine: it.line,
          createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
          createdBy: actor.uid, updatedBy: actor.uid,
        });
        events.push({
          type: "declaration_created",
          year,
          refId: ref.id,
          summary: `${label(it.input.category)}: ${it.input.tco2e} tCO2e (${year}) — importado, linha ${it.line}`,
          data: {after: snapshotOf(it.input), before: null, importSha256: sha256, line: it.line},
        });
      });
      tx.set(importRef, {
        companyId: companyId, year, fileName, sha256, count: items.length, total: totals.total,
        importedAt: FieldValue.serverTimestamp(),
      });
      events.push({
        type: "declarations_imported",
        year,
        summary: `Planilha importada: ${fileName} (${items.length} lançamentos, ${totals.total} tCO2e)`,
        data: {year, fileName, sha256, count: items.length, total: totals.total},
      });
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), events);
    });
    return {...preview, imported: items.length};
  };

  const getInventoryReferences = async (request) => {
    requireAuth(request);
    return {
      factorLibrary: {
        libraryId: brFactors.libraryId,
        status: brFactors.status,
        retrievedAt: brFactors.retrievedAt,
        note: brFactors.note,
        pending: brFactors.pendingFromSpecialist,
        factors: brFactors.entries.map((e) => ({
          id: e.id, label: e.label, categoryId: e.categoryId, activityUnit: e.activityUnit,
          factor: e.kgCO2ePerUnit, vintage: e.vintage, basis: e.basis,
          source: `${e.sourceName}${e.vintage ? ` (${e.vintage})` : ""}`, caveat: e.caveat,
        })),
      },
      importTemplate: imp.templateCsv(),
      importLimits: {maxRows: imp.MAX_ROWS},
      categories: Object.keys(rules.CATEGORY_SCOPE).map((key) => ({
        key, label: rules.CATEGORY_LABELS[key], scope: rules.CATEGORY_SCOPE[key],
      })),
      sectorGuides: sectorGuides.listSectorGuides(rules.CATEGORY_SCOPE),
    };
  };

  // ---------------------------------------------------------------------------
  // Documentos
  // ---------------------------------------------------------------------------

  function hashStream(file) {
    return new Promise((resolve, reject) => {
      const h = crypto.createHash("sha256");
      file.createReadStream()
          .on("error", reject)
          .on("data", (c) => h.update(c))
          .on("end", () => resolve(h.digest("hex")));
    });
  }

  const registerAuditDocument = async (request) => {
    const {companyId, actor} = await access(request, "documents");
    const d = request.data || {};
    const storagePath = cleanText(d.storagePath, 300);
    if (!storagePath.startsWith(`audit_docs/${companyId}/`) || storagePath.includes("..")) {
      throw new HttpsError("permission-denied", "Caminho de arquivo inválido.");
    }
    const year = checkYear(d.year);
    const docType = rules.DOC_TYPES.includes(d.docType) ? d.docType : "outros";
    const declarationId = cleanText(d.declarationId, 80);
    const description = cleanText(d.description, 300);

    const file = bucketOf().file(storagePath);
    const [exists] = await file.exists();
    if (!exists) throw new HttpsError("not-found", "Arquivo não encontrado no armazenamento.");
    const [meta] = await file.getMetadata();
    const size = Number(meta.size || 0);
    if (size <= 0 || size > MAX_DOC_BYTES) {
      await file.delete({ignoreNotFound: true}).catch(() => {});
      throw new HttpsError("invalid-argument", "Arquivo vazio ou maior que 20 MB.");
    }
    const sha256 = await hashStream(file);
    const fileName = cleanText(d.fileName, 160) || storagePath.split("/").pop();

    const existingByPath = await db.collection("audit_documents")
        .where("companyId", "==", companyId).where("storagePath", "==", storagePath).limit(1).get();
    if (!existingByPath.empty) {
      return {id: existingByPath.docs[0].id, sha256, duplicateOf: ""};
    }
    const sameHash = await db.collection("audit_documents")
        .where("companyId", "==", companyId).where("sha256", "==", sha256).limit(1).get();
    const duplicateOf = sameHash.empty ? "" : sameHash.docs[0].id;

    const docRef = db.collection("audit_documents").doc();
    const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${year}`);
    const chainRef = db.collection("audit_chains").doc(companyId);

    await db.runTransaction(async (tx) => {
      const cycleSnap = await tx.get(cycleRef);
      const chainSnap = await tx.get(chainRef);
      if (declarationId) {
        const decl = await tx.get(db.collection("emission_declarations").doc(declarationId));
        if (!decl.exists || decl.data().companyId !== companyId) {
          throw new HttpsError("not-found", "Lançamento do documento não encontrado.");
        }
      }
      const events = [];
      reopenIfSubmitted(tx, cycleRef, cycleSnap, year, events);
      tx.set(docRef, {
        companyId: companyId,
        year,
        docType,
        declarationId,
        description,
        fileName,
        storagePath,
        sha256,
        size,
        contentType: meta.contentType || "",
        uploadedAt: FieldValue.serverTimestamp(),
        uploadedBy: actor.uid,
      });
      events.push({
        type: "document_added",
        year,
        refId: docRef.id,
        summary: `Documento enviado: ${fileName}`,
        data: {documentId: docRef.id, fileName, docType, sha256, size, declarationId, duplicateOf},
      });
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), events);
    });
    return {id: docRef.id, sha256, duplicateOf};
  };

  const removeAuditDocument = async (request) => {
    const {companyId, actor} = await access(request, "documents");
    const id = cleanText((request.data || {}).documentId, 80);
    if (!id) throw new HttpsError("invalid-argument", "Documento não informado.");
    const docRef = db.collection("audit_documents").doc(id);
    const chainRef = db.collection("audit_chains").doc(companyId);
    let storagePath = "";

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(docRef);
      if (!snap.exists || snap.data().companyId !== companyId) {
        throw new HttpsError("not-found", "Documento não encontrado.");
      }
      const old = snap.data();
      storagePath = old.storagePath;
      const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${old.year}`);
      const cycleSnap = await tx.get(cycleRef);
      const chainSnap = await tx.get(chainRef);
      const events = [];
      reopenIfSubmitted(tx, cycleRef, cycleSnap, old.year, events);
      tx.delete(docRef);
      events.push({
        type: "document_removed",
        year: old.year,
        refId: id,
        summary: `Documento removido: ${old.fileName}`,
        data: {documentId: id, fileName: old.fileName, sha256: old.sha256, size: old.size},
      });
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), events);
    });
    if (storagePath) {
      await bucketOf().file(storagePath).delete({ignoreNotFound: true}).catch(() => {});
    }
    return {ok: true};
  };

  // ---------------------------------------------------------------------------
  // Validação, dossiê e envio
  // ---------------------------------------------------------------------------

  function iso(ts) {
    return ts && ts.toDate ? ts.toDate().toISOString() : "";
  }

  async function loadYear(companyId, year) {
    const [declSnap, docSnap, userSnap] = await Promise.all([
      db.collection("emission_declarations").where("companyId", "==", companyId).get(),
      db.collection("audit_documents").where("companyId", "==", companyId).get(),
      db.collection("users").doc(companyId).get(),
    ]);
    const norm = (doc) => {
      const x = doc.data();
      return {
        id: doc.id,
        year: x.year,
        scope: x.scope,
        category: x.category,
        tco2e: x.tco2e,
        method: x.method,
        verification: x.verification,
        verifier: x.verifier || "",
        notes: x.notes || "",
        activityQty: x.activityQty === undefined ? null : x.activityQty,
        activityUnit: x.activityUnit || "",
        factor: x.factor === undefined ? null : x.factor,
        factorSource: x.factorSource || "",
        evidenceName: x.evidenceName || "",
        // Só entra no dossiê quando existe: mantém o hash de inventários antigos.
        ...(x.facility ? {facility: x.facility} : {}),
      };
    };
    const all = declSnap.docs.map(norm);
    const declarations = all.filter((d) => d.year === year)
        .sort((a, b) => a.scope - b.scope || a.category.localeCompare(b.category) || a.id.localeCompare(b.id));
    const previous = all.filter((d) => d.year === year - 1);
    const documents = docSnap.docs.map((doc) => {
      const x = doc.data();
      return {
        id: doc.id,
        year: x.year,
        docType: x.docType,
        declarationId: x.declarationId || "",
        description: x.description || "",
        fileName: x.fileName,
        sha256: x.sha256,
        size: x.size,
        uploadedAtIso: iso(x.uploadedAt),
      };
    }).filter((x) => x.year === year)
        .sort((a, b) => a.uploadedAtIso.localeCompare(b.uploadedAtIso) || a.id.localeCompare(b.id));
    const u = userSnap.exists ? userSnap.data() : {};
    const company = {
      companyId,
      name: u.fullName || u.companyName || "",
      tradeName: u.tradeName || "",
      cnpj: u.cnpj || "",
      businessSector: u.businessSector || "",
    };
    return {declarations, previous, documents, company};
  }

  function totalsByFacility(declarations) {
    const map = new Map();
    declarations.forEach((d) => {
      if (!d.facility) return;
      const t = map.get(d.facility) || {facility: d.facility, scope1: 0, scope2: 0, scope3: 0, total: 0};
      t[`scope${d.scope}`] += d.tco2e;
      t.total += d.tco2e;
      map.set(d.facility, t);
    });
    return [...map.values()]
        .map((t) => ({
          facility: t.facility,
          scope1: Math.round(t.scope1 * 1e6) / 1e6,
          scope2: Math.round(t.scope2 * 1e6) / 1e6,
          scope3: Math.round(t.scope3 * 1e6) / 1e6,
          total: Math.round(t.total * 1e6) / 1e6,
        }))
        .sort((a, b) => a.facility.localeCompare(b.facility));
  }

  function totalsOf(declarations) {
    const t = {scope1: 0, scope2: 0, scope3: 0, total: 0};
    declarations.forEach((d) => {
      t[`scope${d.scope}`] += d.tco2e;
      t.total += d.tco2e;
    });
    Object.keys(t).forEach((k) => (t[k] = Math.round(t[k] * 1e6) / 1e6));
    return t;
  }

  async function buildPackage(companyId, year) {
    const data = await loadYear(companyId, year);
    const validation = rules.validateInventory({
      declarations: data.declarations, documents: data.documents, previous: data.previous,
    });
    const totals = totalsOf(data.declarations);
    const content = {
      schema: "b2y-inventory-dossier/1",
      company: data.company,
      year,
      totals,
      declarations: data.declarations,
      documents: data.documents,
    };
    const byFacility = totalsByFacility(data.declarations);
    if (byFacility.length) content.byFacility = byFacility;
    const packageHash = chain.sha256(chain.canonical(content));
    const chainSnap = await db.collection("audit_chains").doc(companyId).get();
    const head = chainStateOf(chainSnap);
    const manifest = {
      ...content,
      generatedAtIso: new Date().toISOString(),
      validation,
      chainHead: {seq: head.lastSeq, hash: head.lastHash},
      disclaimer: DISCLAIMER,
    };
    return {manifest, packageHash, validation, totals};
  }

  const runInventoryValidation = async (request) => {
    const {companyId, actor} = await access(request, "validate");
    const year = checkYear((request.data || {}).year);
    const data = await loadYear(companyId, year);
    const validation = rules.validateInventory({
      declarations: data.declarations, documents: data.documents, previous: data.previous,
    });
    const chainRef = db.collection("audit_chains").doc(companyId);
    const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${year}`);
    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(chainRef);
      tx.set(cycleRef, {
        companyId: companyId,
        year,
        lastValidation: {
          at: FieldValue.serverTimestamp(),
          errors: validation.errors,
          warnings: validation.warnings,
          infos: validation.infos,
        },
      }, {merge: true});
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), [{
        type: "validation_run",
        year,
        summary: `Pré-validação: ${validation.errors} erro(s), ${validation.warnings} aviso(s)`,
        data: {year, errors: validation.errors, warnings: validation.warnings, infos: validation.infos},
      }]);
    });
    return {...validation, year};
  };

  const getInventoryDossier = async (request) => {
    const {companyId, actor} = await access(request, "read");
    const year = checkYear((request.data || {}).year);
    const pkg = await buildPackage(companyId, year);
    const chainRef = db.collection("audit_chains").doc(companyId);
    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(chainRef);
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), [{
        type: "dossier_generated",
        year,
        summary: `Dossiê gerado para ${year}`,
        data: {year, packageHash: pkg.packageHash, total: pkg.totals.total},
      }]);
    });
    const events = await loadEvents(companyId, 400);
    return {
      manifest: pkg.manifest,
      packageHash: pkg.packageHash,
      events: await withActorNames(companyId, events.filter((e) => e.year === year || e.year === null).reverse().map(publicEvent)),
    };
  };

  const submitInventoryForVerification = async (request) => {
    const {companyId, actor} = await access(request, "submit");
    const raw = request.data || {};
    const year = checkYear(raw.year);
    const note = cleanText(raw.note, 600);
    const preferredVerifier = cleanText(raw.preferredVerifier, 160);

    const pkg = await buildPackage(companyId, year);
    if (pkg.validation.errors > 0) {
      throw new HttpsError("failed-precondition",
          `Corrija ${pkg.validation.errors} erro(s) da pré-validação antes de enviar.`);
    }
    const cycleRef = db.collection("inventory_cycles").doc(`${companyId}_${year}`);
    const chainRef = db.collection("audit_chains").doc(companyId);
    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(chainRef);
      tx.set(cycleRef, {
        companyId: companyId,
        year,
        status: "submitted_for_verification",
        submittedAt: FieldValue.serverTimestamp(),
        packageHash: pkg.packageHash,
        manifestJson: chain.canonical(pkg.manifest),
        note,
        preferredVerifier,
      }, {merge: true});
      appendEvents(tx, companyId, actor, chainStateOf(chainSnap), [{
        type: "submitted_for_verification",
        year,
        summary: `Inventário ${year} enviado para verificação independente`,
        data: {year, packageHash: pkg.packageHash, total: pkg.totals.total, preferredVerifier},
      }]);
    });
    return {packageHash: pkg.packageHash, totals: pkg.totals, status: "submitted_for_verification"};
  };

  // ---------------------------------------------------------------------------
  // Trilha
  // ---------------------------------------------------------------------------

  async function loadEvents(companyId, limit) {
    const snap = await db.collection("audit_events")
        .where(FieldPath.documentId(), ">=", `${companyId}_`)
        .where(FieldPath.documentId(), "<", `${companyId}_`)
        .orderBy(FieldPath.documentId(), "desc")
        .limit(limit)
        .get();
    return snap.docs.map((d) => d.data());
  }

  function publicEvent(e) {
    return {
      seq: e.seq,
      type: e.type,
      atIso: e.atIso,
      year: e.year === undefined ? null : e.year,
      summary: e.summary,
      hash: e.hash,
      prevHash: e.prevHash,
      actorUid: e.actorUid || "",
      actorRole: e.actorRole || "owner",
    };
  }

  // Nome de quem agiu, lido do cadastro atual (a trilha guarda só o uid).
  async function withActorNames(companyId, events) {
    const names = {};
    const uids = [...new Set(events.filter((e) => e.actorRole !== "b2y").map((e) => e.actorUid)
        .filter((u) => u && u !== companyId))].slice(0, 30);
    const [titles, roleNames] = await Promise.all([
      directory.titles(companyId, uids),
      directory.roleLabels(companyId, events.map((e) => e.actorRole || "owner")),
    ]);
    await Promise.all(uids.map(async (u) => {
      const snap = await db.collection("users").doc(u).get();
      names[u] = snap.exists ? cleanText(snap.data().fullName, 120) : "";
    }));
    return events.map((e) => {
      // Ações da equipe B2Y (ex.: aposentadoria de crédito) aparecem como a equipe, sem nome de pessoa.
      if (e.actorRole === "b2y") {
        return {...e, actorName: "Equipe B2Y Carbon", actorTitle: "", actorRoleLabel: "Equipe B2Y Carbon"};
      }
      const isCompany = e.actorUid === companyId || !e.actorUid;
      return {
        ...e,
        actorName: isCompany ? "Conta da empresa" : (names[e.actorUid] || "Pessoa removida"),
        actorTitle: isCompany ? "" : (titles[e.actorUid] || ""),
        actorRoleLabel: roleNames[e.actorRole || "owner"] || "",
      };
    });
  }

  const getAuditTrail = async (request) => {
    const {companyId} = await access(request, "read");
    const raw = request.data || {};
    const limit = Math.min(Math.max(Number(raw.limit) || 100, 1), 300);

    const latest = await loadEvents(companyId, limit);
    let integrity = null;
    if (raw.verify !== false) {
      const all = await db.collection("audit_events")
          .where(FieldPath.documentId(), ">=", `${companyId}_`)
          .where(FieldPath.documentId(), "<", `${companyId}_`)
          .orderBy(FieldPath.documentId(), "asc")
          .limit(5000)
          .get();
      const headSnap = await db.collection("audit_chains").doc(companyId).get();
      const head = headSnap.exists ? headSnap.data() : null;
      integrity = chain.verifyChain(all.docs.map((d) => d.data()), head);
    }
    return {events: await withActorNames(companyId, latest.map(publicEvent)), integrity};
  };

  return {
    saveEmissionDeclaration,
    deleteEmissionDeclaration,
    importEmissionDeclarations,
    getInventoryReferences,
    registerAuditDocument,
    removeAuditDocument,
    runInventoryValidation,
    getInventoryDossier,
    submitInventoryForVerification,
    getAuditTrail,
  };
}

function createInventoryFunctions(deps) {
  const h = createInventoryHandlers(deps);
  const slow = {...OPTS, timeoutSeconds: 120};
  return {
    saveEmissionDeclaration: onCall(OPTS, (req) => h.saveEmissionDeclaration(req)),
    deleteEmissionDeclaration: onCall(OPTS, (req) => h.deleteEmissionDeclaration(req)),
    importEmissionDeclarations: onCall(slow, (req) => h.importEmissionDeclarations(req)),
    getInventoryReferences: onCall(OPTS, (req) => h.getInventoryReferences(req)),
    registerAuditDocument: onCall(slow, (req) => h.registerAuditDocument(req)),
    removeAuditDocument: onCall(OPTS, (req) => h.removeAuditDocument(req)),
    runInventoryValidation: onCall(OPTS, (req) => h.runInventoryValidation(req)),
    getInventoryDossier: onCall(slow, (req) => h.getInventoryDossier(req)),
    submitInventoryForVerification: onCall(slow, (req) => h.submitInventoryForVerification(req)),
    getAuditTrail: onCall(slow, (req) => h.getAuditTrail(req)),
  };
}

module.exports = {createInventoryHandlers, createInventoryFunctions, DISCLAIMER};
