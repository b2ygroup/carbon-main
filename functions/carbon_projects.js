// functions/carbon_projects.js
//
// Jornada "Projetos de carbono": estruturar, pedir documentos, controlar e entregar o projeto.
//  - Toda gravação passa por aqui (o app só lê). Dono do projeto = quem criou.
//  - Cada projeto nasce com o checklist do seu tipo (carbon_projects_core.js) e um teste grátis de 30 dias.
//    Depois do teste, a assinatura por projeto mantém a edição. Leitura continua sempre liberada.
//  - Etapas só avançam quando os itens críticos da etapa estão prontos (portões de qualidade).
//  - Documentos recebem SHA-256 calculado no servidor. Cada ação entra numa trilha com hash encadeado.
//  - A B2Y Carbon organiza e confere se a pasta está completa. NÃO valida, NÃO registra e NÃO emite crédito.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const crypto = require("crypto");
const core = require("./carbon_projects_core");

const OPTS = {region: "southamerica-east1", memory: "256MiB"};
const BUCKET = "b2y-carbon-app.firebasestorage.app";
const MAX_DOC_BYTES = 25 * 1024 * 1024;
const MAX_PROJECTS = 30;
const MAX_DOCS_PER_PROJECT = 500;
const STATUSES = ["pending", "requested", "received", "validated", "rejected", "na"];
const DISCLAIMER =
  "Pasta organizada pela plataforma B2Y Carbon a partir de documentos e dados informados pelo titular do projeto. " +
  "A B2Y Carbon não valida, não verifica, não registra e não emite créditos de carbono. " +
  "Quem valida e verifica é um organismo acreditado pelo padrão escolhido, e quem registra e emite é o próprio padrão.";

function createProjectHandlers(deps) {
  const {db, FieldValue} = deps;
  const nowMs = deps.now || (() => Date.now());
  const bucketOf = deps.bucket || (() => require("firebase-admin").storage().bucket(BUCKET));

  function requireAuth(request) {
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "Faça login para continuar.");
    }
    return request.auth.uid;
  }

  const isAdmin = (request) => !!(request.auth && request.auth.token && request.auth.token.admin === true);

  function cleanText(v, max) {
    return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
  }

  function optNumber(v, label) {
    if (v === undefined || v === null || v === "") return null;
    const n = Number(v);
    if (!Number.isFinite(n) || n < 0) {
      throw new HttpsError("invalid-argument", `Número inválido: ${label}.`);
    }
    return n;
  }

  function msOrZero(v) {
    if (v === undefined || v === null || v === "" || Number(v) === 0) return 0;
    const n = Number(v);
    if (!Number.isFinite(n) || n < 0 || n > 4102444800000) {
      throw new HttpsError("invalid-argument", "Data inválida.");
    }
    return Math.round(n);
  }

  // ---------------------------------------------------------------- trilha com hash encadeado
  // JSON com chaves em ordem fixa: o Firestore devolve os campos em ordem alfabética,
  // então a conferência da cadeia não pode depender da ordem em que foram gravados.
  function canon(v) {
    if (Array.isArray(v)) return "[" + v.map(canon).join(",") + "]";
    if (v && typeof v === "object") {
      return "{" + Object.keys(v).sort().map((k) => JSON.stringify(k) + ":" + canon(v[k])).join(",") + "}";
    }
    return JSON.stringify(v === undefined ? null : v);
  }

  function chainHash(prev, ev) {
    return crypto.createHash("sha256").update(prev + "|" + canon(ev)).digest("hex");
  }

  // Devolve {head, seq} novos e grava os eventos em carbon_projects/{id}/activity.
  function appendEvents(tx, ref, project, actorUid, events) {
    let head = project.chainHead || "";
    let seq = Number(project.chainSeq || 0);
    events.forEach((e) => {
      seq += 1;
      const base = {
        seq,
        type: e.type,
        itemId: e.itemId || "",
        summary: cleanText(e.summary, 300),
        data: e.data || {},
        actorUid,
        atMs: nowMs(),
      };
      const hash = chainHash(head, base);
      tx.set(ref.collection("activity").doc(String(seq).padStart(6, "0")), {
        ...base, prev: head, hash, at: FieldValue.serverTimestamp(),
      });
      head = hash;
    });
    return {head, seq};
  }

  function statsOf(items, stages, stageId) {
    const all = Object.values(items);
    const done = all.filter(core.isDone).length;
    const crit = all.filter((i) => i.critical);
    return {
      itemCount: all.length,
      doneCount: done,
      progress: all.length ? Math.round((done / all.length) * 100) : 0,
      criticalOpen: crit.filter((i) => !core.isDone(i)).length,
      stageProgress: Math.round(core.readiness(items, stageId) * 100),
      stageCount: stages.length,
    };
  }

  // Abre o projeto numa transação, confere dono e plano, deixa a função alterar e grava tudo junto.
  async function withProject(request, projectId, opts, fn) {
    const uid = requireAuth(request);
    const id = cleanText(projectId, 80);
    if (!id) throw new HttpsError("invalid-argument", "Projeto não informado.");
    const ref = db.collection("carbon_projects").doc(id);
    return db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Projeto não encontrado.");
      const project = snap.data();
      if (project.ownerId !== uid && !isAdmin(request)) {
        throw new HttpsError("permission-denied", "Este projeto pertence a outra conta.");
      }
      if (opts.write !== false) {
        if (project.status === "archived" && !opts.allowArchived) {
          throw new HttpsError("failed-precondition", "Projeto arquivado. Reative para editar.");
        }
        const ps = core.planState(project.plan, nowMs());
        if (!ps.writable && !isAdmin(request)) {
          throw new HttpsError("failed-precondition",
              "plan_expired: o teste grátis deste projeto terminou. Ative a assinatura do projeto para continuar editando.");
        }
      }
      const out = await fn(tx, ref, project, uid);
      const patch = out.patch || {};
      const items = patch.items || project.items;
      const stages = project.stages || core.stagesFor(project.kind);
      const stageId = patch.stage || project.stage;
      const st = statsOf(items, stages, stageId);
      const ev = appendEvents(tx, ref, project, uid, out.events || []);
      tx.set(ref, {
        ...patch,
        ...st,
        chainHead: ev.head,
        chainSeq: ev.seq,
        updatedMs: nowMs(),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return out.result || {ok: true};
    });
  }

  // ---------------------------------------------------------------- criar e editar
  function sanitizeInfo(d, partial) {
    const out = {};
    const put = (k, v) => { if (!partial || d[k] !== undefined) out[k] = v; };
    if (!partial || d.name !== undefined) {
      const name = cleanText(d.name, 120);
      if (name.length < 3) throw new HttpsError("invalid-argument", "Dê um nome ao projeto (mínimo 3 letras).");
      out.name = name;
    }
    put("standard", cleanText(d.standard, 60));
    put("location", cleanText(d.location, 120));
    put("holderName", cleanText(d.holderName, 120));
    put("counterpart", cleanText(d.counterpart, 120));
    put("notes", cleanText(d.notes, 1000));
    put("vintage", cleanText(d.vintage, 20));
    if (!partial || d.areaHa !== undefined) out.areaHa = optNumber(d.areaHa, "área");
    if (!partial || d.estimatedTco2e !== undefined) out.estimatedTco2e = optNumber(d.estimatedTco2e, "estimativa de créditos");
    if (!partial || d.pricePerTUsd !== undefined) out.pricePerTUsd = optNumber(d.pricePerTUsd, "preço por tonelada");
    if (!partial || d.volumeT !== undefined) out.volumeT = optNumber(d.volumeT, "volume");
    return out;
  }

  const createCarbonProject = async (request) => {
    const uid = requireAuth(request);
    const d = request.data || {};
    let role = cleanText(d.role, 20);
    let kind = cleanText(d.kind, 20);
    if (!core.ROLES.includes(role)) throw new HttpsError("invalid-argument", "Escolha o seu papel no projeto.");
    if (!core.KINDS.includes(kind)) throw new HttpsError("invalid-argument", "Escolha o tipo de projeto.");
    if (role === "buyer") kind = "buy";
    if (kind === "buy") role = "buyer";
    const info = sanitizeInfo(d, false);

    const mine = await db.collection("carbon_projects").where("ownerId", "==", uid).limit(MAX_PROJECTS + 1).get();
    if (mine.size >= MAX_PROJECTS) {
      throw new HttpsError("resource-exhausted", `Limite de ${MAX_PROJECTS} projetos por conta.`);
    }

    const items = core.buildItems(role, kind);
    const stages = core.stagesFor(kind);
    const ref = db.collection("carbon_projects").doc();
    const t = nowMs();
    const project = {
      ownerId: uid, role, kind, ...info,
      stages, stage: stages[0].id, stageIndex: 0, status: "active",
      plan: core.newPlan(t),
      items,
      stageHistory: [{stage: stages[0].id, atMs: t, by: uid, type: "start"}],
      docTotal: 0,
      chainHead: "", chainSeq: 0,
      createdMs: t, createdAt: FieldValue.serverTimestamp(),
    };
    await db.runTransaction(async (tx) => {
      const st = statsOf(items, stages, stages[0].id);
      const ev = appendEvents(tx, ref, project, uid, [{
        type: "project_created",
        summary: `Projeto criado: ${info.name}`,
        data: {role, kind, items: st.itemCount},
      }]);
      tx.set(ref, {...project, ...st, chainHead: ev.head, chainSeq: ev.seq, updatedMs: t, updatedAt: FieldValue.serverTimestamp()});
    });
    return {id: ref.id, itemCount: Object.keys(items).length, plan: project.plan};
  };

  const updateProjectInfo = async (request) => {
    const d = request.data || {};
    const info = sanitizeInfo(d, true);
    if (Object.keys(info).length === 0) throw new HttpsError("invalid-argument", "Nada para atualizar.");
    return withProject(request, d.projectId, {}, async () => ({
      patch: info,
      events: [{type: "info_updated", summary: "Dados do projeto atualizados.", data: {fields: Object.keys(info)}}],
    }));
  };

  const setProjectStatus = async (request) => {
    const d = request.data || {};
    const status = cleanText(d.status, 20);
    if (!["active", "archived"].includes(status)) throw new HttpsError("invalid-argument", "Situação inválida.");
    return withProject(request, d.projectId, {allowArchived: true}, async (tx, ref, p) => ({
      patch: {status: status === "active" && p.status === "completed" ? "completed" : status},
      events: [{type: status === "archived" ? "project_archived" : "project_reactivated",
        summary: status === "archived" ? "Projeto arquivado." : "Projeto reativado."}],
    }));
  };

  // ---------------------------------------------------------------- itens
  const updateProjectItem = async (request) => {
    const d = request.data || {};
    const itemId = cleanText(d.itemId, 40);
    return withProject(request, d.projectId, {}, async (tx, ref, p) => {
      const cur = (p.items || {})[itemId];
      if (!cur) throw new HttpsError("not-found", "Item não encontrado.");
      const next = {...cur};
      const events = [];

      if (d.note !== undefined) next.note = cleanText(d.note, 500);
      if (d.assignee !== undefined) next.assignee = cleanText(d.assignee, 80);
      if (d.dueMs !== undefined) next.dueMs = msOrZero(d.dueMs);
      if (d.validUntilMs !== undefined) next.validUntilMs = msOrZero(d.validUntilMs);
      if (d.valueText !== undefined) {
        if (!cur.value) throw new HttpsError("invalid-argument", "Este item não recebe texto.");
        next.valueText = cleanText(d.valueText, 200);
      }

      if (d.status !== undefined) {
        const status = cleanText(d.status, 20);
        if (!STATUSES.includes(status)) throw new HttpsError("invalid-argument", "Situação inválida.");
        if (status !== cur.status) {
          if (status === "rejected" && !cleanText(d.note !== undefined ? d.note : cur.note, 500)) {
            throw new HttpsError("invalid-argument", "Escreva o motivo para devolver o documento.");
          }
          if (status === "na" && !cleanText(d.note !== undefined ? d.note : cur.note, 500)) {
            throw new HttpsError("invalid-argument", "Explique em uma frase por que este item não se aplica.");
          }
          if (status === "received" || status === "validated") {
            const hasEvidence = Number(cur.docCount || 0) > 0 ||
              (cur.value && cleanText(next.valueText, 200)) ||
              (cur.detect && d.evidence === "app");
            if (!hasEvidence) {
              throw new HttpsError("failed-precondition",
                  cur.value ?
                    "Preencha a informação ou anexe um arquivo antes de marcar como recebido." :
                    "Anexe ao menos um arquivo antes de marcar como recebido. Se não existir, use \"não se aplica\".");
            }
          }
          next.status = status;
          events.push({
            type: "item_status", itemId,
            summary: `${cur.title}: ${statusLabel(cur.status)} → ${statusLabel(status)}`,
            data: {from: cur.status, to: status, evidence: d.evidence === "app" ? "app" : ""},
          });
        }
      }
      next.updatedMs = nowMs();
      if (events.length === 0) {
        events.push({type: "item_edited", itemId, summary: `${cur.title}: dados atualizados.`, data: {}});
      }
      return {patch: {items: {...p.items, [itemId]: next}}, events};
    });
  };

  function statusLabel(s) {
    return {
      pending: "pendente", requested: "solicitado", received: "recebido",
      validated: "conferido", rejected: "devolvido", na: "não se aplica",
    }[s] || s;
  }

  const requestProjectDocuments = async (request) => {
    const d = request.data || {};
    const ids = Array.isArray(d.itemIds) ? d.itemIds.map((x) => cleanText(x, 40)).filter(Boolean) : [];
    if (ids.length === 0 || ids.length > core.MAX_ITEMS) {
      throw new HttpsError("invalid-argument", "Escolha os itens que serão pedidos.");
    }
    const to = cleanText(d.to, 120);
    if (!to) throw new HttpsError("invalid-argument", "Informe a quem o pedido será enviado.");
    const channel = ["whatsapp", "email", "other"].includes(d.channel) ? d.channel : "other";
    return withProject(request, d.projectId, {}, async (tx, ref, p) => {
      const items = {...p.items};
      let count = 0;
      const t = nowMs();
      ids.forEach((id) => {
        const cur = items[id];
        if (!cur || core.isDone(cur)) return;
        items[id] = {
          ...cur,
          status: cur.status === "pending" || cur.status === "rejected" ? "requested" : cur.status,
          requestedMs: t, requestedTo: to, updatedMs: t,
        };
        count += 1;
      });
      if (count === 0) throw new HttpsError("failed-precondition", "Nenhum dos itens escolhidos está pendente.");
      return {
        patch: {items},
        events: [{type: "docs_requested", summary: `Pedido de ${count} documento(s) para ${to}.`,
          data: {to, channel, count, itemIds: ids}}],
        result: {ok: true, count},
      };
    });
  };

  // ---------------------------------------------------------------- documentos
  function hashStream(file) {
    return new Promise((resolve, reject) => {
      const h = crypto.createHash("sha256");
      file.createReadStream()
          .on("error", reject)
          .on("data", (c) => h.update(c))
          .on("end", () => resolve(h.digest("hex")));
    });
  }

  const registerProjectDocument = async (request) => {
    const uid = requireAuth(request);
    const d = request.data || {};
    const projectId = cleanText(d.projectId, 80);
    const itemId = cleanText(d.itemId, 40);
    const storagePath = cleanText(d.storagePath, 300);
    if (!projectId || !itemId) throw new HttpsError("invalid-argument", "Projeto ou item não informado.");
    if (!storagePath.startsWith(`carbon_project_docs/${uid}/${projectId}_`) || storagePath.includes("..")) {
      throw new HttpsError("permission-denied", "Caminho de arquivo inválido.");
    }
    // Confere antes de mexer no arquivo: dono, plano e item.
    const pre = await db.collection("carbon_projects").doc(projectId).get();
    if (!pre.exists) throw new HttpsError("not-found", "Projeto não encontrado.");
    if (pre.data().ownerId !== uid) throw new HttpsError("permission-denied", "Este projeto pertence a outra conta.");
    if (!core.planState(pre.data().plan, nowMs()).writable) {
      throw new HttpsError("failed-precondition", "plan_expired: o teste grátis deste projeto terminou.");
    }
    if (!(pre.data().items || {})[itemId]) throw new HttpsError("not-found", "Item não encontrado.");
    if (Number(pre.data().docTotal || 0) >= MAX_DOCS_PER_PROJECT) {
      throw new HttpsError("resource-exhausted", "Limite de arquivos deste projeto atingido.");
    }

    const file = bucketOf().file(storagePath);
    const [exists] = await file.exists();
    if (!exists) throw new HttpsError("not-found", "Arquivo não encontrado no armazenamento.");
    const [meta] = await file.getMetadata();
    const size = Number(meta.size || 0);
    if (size <= 0 || size > MAX_DOC_BYTES) {
      await file.delete({ignoreNotFound: true}).catch(() => {});
      throw new HttpsError("invalid-argument", "Arquivo vazio ou maior que 25 MB.");
    }
    const sha256 = await hashStream(file);
    const fileName = cleanText(d.fileName, 160) || storagePath.split("/").pop();
    const description = cleanText(d.description, 300);

    const docsCol = db.collection("carbon_projects").doc(projectId).collection("documents");
    const samePath = await docsCol.where("storagePath", "==", storagePath).limit(1).get();
    if (!samePath.empty) return {id: samePath.docs[0].id, sha256, duplicateOf: ""};
    const sameHash = await docsCol.where("sha256", "==", sha256).limit(1).get();
    const duplicateOf = sameHash.empty ? "" : sameHash.docs[0].id;

    const docRef = docsCol.doc();
    await withProject(request, projectId, {}, async (tx, ref, p) => {
      const cur = p.items[itemId];
      if (!cur) throw new HttpsError("not-found", "Item não encontrado.");
      const version = Number(cur.docCount || 0) + 1;
      tx.set(docRef, {
        itemId, itemTitle: cur.title, fileName, storagePath, sha256, size,
        contentType: meta.contentType || "", description, version,
        uploadedBy: uid, uploadedMs: nowMs(), uploadedAt: FieldValue.serverTimestamp(),
      });
      const next = {
        ...cur,
        docCount: version, docId: docRef.id, docName: fileName, sha256,
        status: ["pending", "requested", "rejected"].includes(cur.status) ? "received" : cur.status,
        updatedMs: nowMs(),
      };
      return {
        patch: {items: {...p.items, [itemId]: next}, docTotal: Number(p.docTotal || 0) + 1},
        events: [{type: "document_added", itemId, summary: `Documento enviado: ${fileName}`,
          data: {documentId: docRef.id, fileName, sha256, size, version, duplicateOf}}],
      };
    });
    return {id: docRef.id, sha256, duplicateOf};
  };

  const removeProjectDocument = async (request) => {
    const d = request.data || {};
    const docId = cleanText(d.docId, 80);
    const projectId = cleanText(d.projectId, 80);
    if (!docId) throw new HttpsError("invalid-argument", "Documento não informado.");
    const docRef = db.collection("carbon_projects").doc(projectId || "_").collection("documents").doc(docId);
    const pre = await docRef.get();
    if (!pre.exists) throw new HttpsError("not-found", "Documento não encontrado.");
    const gone = pre.data();
    // Maior versão restante, para o item apontar para o arquivo mais novo.
    const rest = await db.collection("carbon_projects").doc(projectId).collection("documents")
        .where("itemId", "==", gone.itemId).get();
    const remaining = rest.docs.filter((x) => x.id !== docId).map((x) => ({id: x.id, ...x.data()}))
        .sort((a, b) => Number(b.uploadedMs || 0) - Number(a.uploadedMs || 0));

    await withProject(request, projectId, {}, async (tx, ref, p) => {
      const cur = p.items[gone.itemId];
      if (!cur) throw new HttpsError("not-found", "Item não encontrado.");
      tx.delete(docRef);
      const latest = remaining[0];
      const next = {
        ...cur,
        docCount: remaining.length,
        docId: latest ? latest.id : "",
        docName: latest ? latest.fileName : "",
        sha256: latest ? latest.sha256 : "",
        updatedMs: nowMs(),
      };
      const lostEvidence = remaining.length === 0 && !(cur.value && cur.valueText);
      if (lostEvidence && (cur.status === "received" || cur.status === "validated")) next.status = "pending";
      return {
        patch: {items: {...p.items, [gone.itemId]: next}, docTotal: Math.max(0, Number(p.docTotal || 0) - 1)},
        events: [{type: "document_removed", itemId: gone.itemId, summary: `Documento removido: ${gone.fileName}`,
          data: {documentId: docId, fileName: gone.fileName, sha256: gone.sha256}}],
      };
    });
    await bucketOf().file(gone.storagePath).delete({ignoreNotFound: true}).catch(() => {});
    return {ok: true};
  };

  // ---------------------------------------------------------------- etapas
  const advanceProjectStage = async (request) => {
    const d = request.data || {};
    const to = cleanText(d.toStage, 30);
    const reason = cleanText(d.reason, 300);
    return withProject(request, d.projectId, {}, async (tx, ref, p) => {
      const stages = p.stages || core.stagesFor(p.kind);
      const cur = core.stageIndex(stages, p.stage);
      const t = nowMs();
      const history = Array.isArray(p.stageHistory) ? p.stageHistory.slice(-60) : [];

      if (to === "done") {
        if (cur !== stages.length - 1) throw new HttpsError("failed-precondition", "Conclua as etapas anteriores primeiro.");
        const miss = core.missingCritical(p.items, p.stage);
        if (miss.length) throw blocked(miss);
        history.push({stage: "done", atMs: t, by: request.auth.uid, type: "complete"});
        return {
          patch: {status: "completed", completedMs: t, stageHistory: history},
          events: [{type: "project_completed", summary: "Projeto concluído.", data: {}}],
        };
      }

      const target = core.stageIndex(stages, to);
      if (target < 0) throw new HttpsError("invalid-argument", "Etapa inválida.");
      if (target === cur) throw new HttpsError("failed-precondition", "O projeto já está nesta etapa.");
      if (target > cur) {
        if (target !== cur + 1) throw new HttpsError("failed-precondition", "Avance uma etapa de cada vez.");
        const miss = core.missingCritical(p.items, p.stage);
        if (miss.length) throw blocked(miss);
      } else if (!reason) {
        throw new HttpsError("invalid-argument", "Explique por que a etapa será reaberta.");
      }
      history.push({stage: to, atMs: t, by: request.auth.uid, type: target > cur ? "advance" : "reopen", reason});
      return {
        patch: {stage: to, stageIndex: target, status: p.status === "completed" ? "active" : p.status, stageHistory: history},
        events: [{
          type: target > cur ? "stage_advanced" : "stage_reopened",
          summary: `${target > cur ? "Etapa concluída" : "Etapa reaberta"}: ${stages[target > cur ? cur : target].label}`,
          data: {from: p.stage, to, reason},
        }],
      };
    });
  };

  function blocked(missing) {
    const names = missing.slice(0, 6).map((m) => m.title).join("; ");
    const more = missing.length > 6 ? ` e mais ${missing.length - 6}` : "";
    return new HttpsError("failed-precondition",
        `Faltam ${missing.length} item(ns) críticos desta etapa: ${names}${more}.`,
        {missing});
  }

  // ---------------------------------------------------------------- plano por projeto
  const requestProjectPlan = async (request) => {
    const d = request.data || {};
    const contact = cleanText(d.contact, 120);
    return withProject(request, d.projectId, {allowArchived: true, write: false}, async (tx, ref, p) => {
      const plan = {...(p.plan || {})};
      if (plan.status === "active" && core.planState(plan, nowMs()).state === "active") {
        throw new HttpsError("failed-precondition", "A assinatura deste projeto já está ativa.");
      }
      plan.status = "requested";
      plan.requestedMs = nowMs();
      plan.contact = contact;
      return {
        patch: {plan},
        events: [{type: "plan_requested", summary: "Assinatura do projeto solicitada.", data: {contact}}],
      };
    });
  };

  // Só administrador B2Y: ativa a assinatura depois da confirmação do pagamento.
  const activateProjectPlan = async (request) => {
    requireAuth(request);
    if (!isAdmin(request)) throw new HttpsError("permission-denied", "Somente a equipe B2Y pode ativar assinaturas.");
    const d = request.data || {};
    const months = Math.round(Number(d.months));
    if (!Number.isFinite(months) || months < 1 || months > 36) {
      throw new HttpsError("invalid-argument", "Informe de 1 a 36 meses.");
    }
    return withProject(request, d.projectId, {allowArchived: true, write: false}, async (tx, ref, p) => {
      const base = Math.max(nowMs(), core.planState(p.plan, nowMs()).state === "active" ? Number(p.plan.activeUntilMs || 0) : 0);
      const until = base + months * 30 * core.DAY_MS;
      const plan = {...(p.plan || {}), status: "active", activeUntilMs: until, activatedMs: nowMs()};
      return {
        patch: {plan},
        events: [{type: "plan_activated", summary: `Assinatura ativada por ${months} mês(es).`, data: {months, until}}],
        result: {ok: true, activeUntilMs: until},
      };
    });
  };

  // Resumo para a pasta de entrega: o app monta o PDF com isso.
  const getProjectPackage = async (request) => {
    const uid = requireAuth(request);
    const projectId = cleanText((request.data || {}).projectId, 80);
    const ref = db.collection("carbon_projects").doc(projectId || "_");
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Projeto não encontrado.");
    const p = snap.data();
    if (p.ownerId !== uid && !isAdmin(request)) throw new HttpsError("permission-denied", "Este projeto pertence a outra conta.");
    const docs = await ref.collection("documents").get();
    const act = await ref.collection("activity").get();
    const documents = docs.docs.map((x) => {
      const v = x.data();
      return {id: x.id, itemId: v.itemId, fileName: v.fileName, sha256: v.sha256, size: v.size, version: v.version, uploadedMs: v.uploadedMs};
    }).sort((a, b) => Number(a.uploadedMs || 0) - Number(b.uploadedMs || 0));
    const events = act.docs.map((x) => x.data()).sort((a, b) => a.seq - b.seq);
    // Reconfere a cadeia: se algo foi alterado fora do servidor, o pacote avisa.
    let head = "";
    let chainOk = true;
    events.forEach((e) => {
      const {prev, hash, at, ...base} = e; // eslint-disable-line no-unused-vars
      if (prev !== head || chainHash(head, base) !== hash) chainOk = false;
      head = hash;
    });
    return {
      disclaimer: DISCLAIMER,
      generatedMs: nowMs(),
      project: {
        id: snap.id, name: p.name, role: p.role, kind: p.kind, standard: p.standard || "", location: p.location || "",
        holderName: p.holderName || "", counterpart: p.counterpart || "", areaHa: p.areaHa === undefined ? null : p.areaHa,
        estimatedTco2e: p.estimatedTco2e === undefined ? null : p.estimatedTco2e,
        stage: p.stage, status: p.status, stages: p.stages, progress: p.progress, createdMs: p.createdMs,
      },
      items: Object.values(p.items || {}).sort((a, b) => a.order - b.order),
      documents,
      trail: {events: events.length, head: p.chainHead || "", chainOk},
      events: events.slice(-200).map((e) => ({seq: e.seq, atMs: e.atMs, type: e.type, summary: e.summary, hash: e.hash})),
    };
  };

  return {
    createCarbonProject, updateProjectInfo, setProjectStatus, updateProjectItem, requestProjectDocuments,
    registerProjectDocument, removeProjectDocument, advanceProjectStage,
    requestProjectPlan, activateProjectPlan, getProjectPackage,
  };
}

function createProjectFunctions(deps) {
  const h = createProjectHandlers(deps);
  const slow = {...OPTS, timeoutSeconds: 120};
  return {
    createCarbonProject: onCall(OPTS, (req) => h.createCarbonProject(req)),
    updateProjectInfo: onCall(OPTS, (req) => h.updateProjectInfo(req)),
    setProjectStatus: onCall(OPTS, (req) => h.setProjectStatus(req)),
    updateProjectItem: onCall(OPTS, (req) => h.updateProjectItem(req)),
    requestProjectDocuments: onCall(OPTS, (req) => h.requestProjectDocuments(req)),
    registerProjectDocument: onCall(slow, (req) => h.registerProjectDocument(req)),
    removeProjectDocument: onCall(OPTS, (req) => h.removeProjectDocument(req)),
    advanceProjectStage: onCall(OPTS, (req) => h.advanceProjectStage(req)),
    requestProjectPlan: onCall(OPTS, (req) => h.requestProjectPlan(req)),
    activateProjectPlan: onCall(OPTS, (req) => h.activateProjectPlan(req)),
    getProjectPackage: onCall(slow, (req) => h.getProjectPackage(req)),
  };
}

module.exports = {createProjectHandlers, createProjectFunctions, DISCLAIMER};
