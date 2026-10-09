// functions/construction.js
//
// Módulo Construção Civil — B2Y Carbon.
// Regras: todo número é calculado AQUI (servidor). O app só envia dados brutos.
// Nenhuma função deste arquivo credita coin: reduções declaradas ficam em fila de revisão.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");
const crypto = require("crypto");
const {XMLParser} = require("fast-xml-parser");

if (!admin.apps.length) admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;
const OPTS = {region: "southamerica-east1"};

const COMPANY_TYPES = ["construtora", "incorporadora", "empreiteira", "concreteira", "outra"];
const SITE_TYPES = ["residencial_vertical", "residencial_horizontal", "comercial", "industrial", "infraestrutura", "reforma"];
const SYSTEMS = ["alvenaria_convencional", "parede_concreto", "estrutura_metalica", "madeira", "outro"];
const CLAIM_TYPES = [
  "material_menor_emissao", "aco_reciclado", "concreto_menor_clinquer",
  "area_verde_preservada", "equipamento_eletrico", "residuos_reciclados", "outro",
];

// Unidades da NF-e que convertemos sozinhos para kg. Qualquer outra (saco, barra, m³...)
// exige que o usuário informe o peso de 1 unidade.
const UNIT_TO_KG = {KG: 1, T: 1000, TN: 1000, TON: 1000, TONELADA: 1000};

// Fatores iniciais (kg CO2e por kg de material), por posição NCM de 4 dígitos.
// ATENÇÃO: valores de referência acadêmica, status "seed_to_validate".
// Um responsável técnico precisa validar e trocar o status para "validated" no Firestore
// (coleção construction_emission_factors) antes de qualquer uso em relatório externo.
const SEED_FACTORS = {
  "2523": {
    label: "Cimento",
    kgCO2ePerKg: 0.371,
    scope: "Produção, sem transporte",
    source: "Inventário Brasileiro de Emissões (produção de cimento), citado em artigo SciELO/Ambiente Construído",
    status: "seed_to_validate",
  },
  "7214": {
    label: "Aço (barras e vergalhões)",
    kgCO2ePerKg: 1.8298,
    scope: "Energia (1,7226) + carbonatos (0,1072) tCO2/t aço, sem transporte",
    source: "Quantificação das Emissões de CO2 na Produção de Materiais de Construção Civil no Brasil (ResearchGate)",
    status: "seed_to_validate",
  },
};

const BENCHMARK = {
  tCO2ePerM2: 0.23,
  label: "Média das obras na CECarbon (SindusCon-SP), dados de 2026",
  note: "Cobre o canteiro inteiro. Nossa medição de hoje cobre só materiais com fator cadastrado: não compare diretamente.",
};

// ---------- utilidades ----------

const onlyDigits = (v) => String(v == null ? "" : v).replace(/\D/g, "");
const cleanStr = (v, max) => String(v == null ? "" : v).trim().slice(0, max);
const toNum = (v) => {
  const n = Number(String(v == null ? "" : v).replace(",", "."));
  return Number.isFinite(n) ? n : NaN;
};
const round3 = (n) => Math.round(n * 1000) / 1000;
const iso = (t) => (t && typeof t.toDate === "function" ? t.toDate().toISOString() : null);

function requireUid(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Faça login para continuar.");
  return request.auth.uid;
}

// Assume users/{uid}.isAdmin === true (padrão da conta admin do projeto).
// Se o seu projeto checa admin de outro jeito, ajuste só esta função.
async function requireAdmin(uid) {
  const snap = await db.collection("users").doc(uid).get();
  if (!snap.exists || snap.data().isAdmin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores.");
  }
}

function validSiteId(v) {
  if (typeof v !== "string" || !/^[A-Za-z0-9]{10,40}$/.test(v)) {
    throw new HttpsError("invalid-argument", "Obra inválida.");
  }
  return v;
}

async function getOwnedSite(uid, siteId) {
  const ref = db.collection("construction_sites").doc(siteId);
  const snap = await ref.get();
  if (!snap.exists || snap.data().uid !== uid) {
    throw new HttpsError("not-found", "Obra não encontrada.");
  }
  return {ref, data: snap.data()};
}

function isValidCnpj(raw) {
  const c = onlyDigits(raw);
  if (c.length !== 14 || /^(\d)\1+$/.test(c)) return false;
  const calc = (base) => {
    let sum = 0;
    let pos = base.length - 7;
    for (let i = base.length; i >= 1; i--) {
      sum += parseInt(base.charAt(base.length - i), 10) * pos--;
      if (pos < 2) pos = 9;
    }
    const r = sum % 11;
    return r < 2 ? 0 : 11 - r;
  };
  if (calc(c.substring(0, 12)) !== parseInt(c.charAt(12), 10)) return false;
  return calc(c.substring(0, 13)) === parseInt(c.charAt(13), 10);
}

// ---------- fatores e cálculo ----------

async function loadFactors() {
  const col = db.collection("construction_emission_factors");
  let snap = await col.get();
  if (snap.empty) {
    const batch = db.batch();
    for (const [heading, f] of Object.entries(SEED_FACTORS)) {
      batch.set(col.doc(heading), {...f, createdAt: FieldValue.serverTimestamp()});
    }
    await batch.commit();
    snap = await col.get();
  }
  const map = {};
  snap.forEach((doc) => {
 map[doc.id] = doc.data();
});
  return map;
}

function computeItem(base, factors) {
  const heading = String(base.ncm || "").substring(0, 4);
  const factor = factors[heading] || null;
  const out = {
    nItem: base.nItem,
    codigo: base.codigo,
    descricao: base.descricao,
    ncm: base.ncm,
    qtd: base.qtd,
    unidade: base.unidade,
    valorTotal: base.valorTotal,
    material: factor ? factor.label : null,
    factorStatus: factor ? factor.status : null,
    factorKgCO2ePerKg: factor ? factor.kgCO2ePerKg : null,
    kgPorUnidade: null,
    pesoDeclarado: false,
    kgMaterial: null,
    emissionKgCO2e: 0,
    status: "calculado",
  };
  if (!(base.qtd > 0)) {
 out.status = "invalido"; return out;
}
  if (!factor) {
 out.status = "sem_fator"; return out;
}
  let perUnit = Object.prototype.hasOwnProperty.call(UNIT_TO_KG, base.unidade) ? UNIT_TO_KG[base.unidade] : null;
  if (perUnit === null && Number.isFinite(base.kgPorUnidade) && base.kgPorUnidade > 0) {
    perUnit = base.kgPorUnidade;
    out.pesoDeclarado = true;
  }
  if (perUnit === null) {
 out.status = "precisa_peso"; return out;
}
  out.kgPorUnidade = perUnit;
  out.kgMaterial = round3(base.qtd * perUnit);
  out.emissionKgCO2e = round3(base.qtd * perUnit * factor.kgCO2ePerKg);
  return out;
}

const sumEmission = (items) =>
  round3(items.reduce((s, it) => s + (it.status === "calculado" ? it.emissionKgCO2e : 0), 0));

// ---------- leitura da NF-e ----------

const xmlParser = new XMLParser({
  ignoreAttributes: false,
  attributeNamePrefix: "@_",
  parseTagValue: false,
});

function parseNfe(xml) {
  let obj;
  try {
    obj = xmlParser.parse(xml);
  } catch (e) {
    throw new HttpsError("invalid-argument", "Não consegui ler este XML.");
  }
  const root = obj && obj.nfeProc ? obj.nfeProc : obj;
  const nfe = root && root.NFe ? root.NFe : null;
  if (!nfe || !nfe.infNFe) {
    throw new HttpsError("invalid-argument", "Este XML não parece ser uma NF-e.");
  }
  const inf = nfe.infNFe;
  let chave = String(inf["@_Id"] || "").replace(/^NFe/, "");
  if (!/^\d{44}$/.test(chave)) {
    const alt = root.protNFe && root.protNFe.infProt ? root.protNFe.infProt.chNFe : "";
    chave = String(alt || "");
  }
  if (!/^\d{44}$/.test(chave)) {
    throw new HttpsError("invalid-argument", "Não encontrei a chave de acesso (44 dígitos) na nota.");
  }
  const dets = Array.isArray(inf.det) ? inf.det : inf.det ? [inf.det] : [];
  if (dets.length === 0 || dets.length > 500) {
    throw new HttpsError("invalid-argument", "Nota sem itens ou com itens demais.");
  }
  const items = dets.map((d, i) => {
    const p = d.prod || {};
    return {
      nItem: Number(d["@_nItem"] || i + 1),
      codigo: cleanStr(p.cProd, 60),
      descricao: cleanStr(p.xProd, 200),
      ncm: onlyDigits(p.NCM),
      qtd: toNum(p.qCom),
      unidade: cleanStr(p.uCom, 10).toUpperCase(),
      valorTotal: Number.isFinite(toNum(p.vProd)) ? toNum(p.vProd) : 0,
    };
  });
  const ide = inf.ide || {};
  const emit = inf.emit || {};
  const dest = inf.dest || {};
  return {
    chave,
    numero: cleanStr(ide.nNF, 12),
    dataEmissao: cleanStr(ide.dhEmi || ide.dEmi, 40),
    emitDoc: onlyDigits(emit.CNPJ || emit.CPF),
    destDoc: onlyDigits(dest.CNPJ || dest.CPF),
    items,
  };
}

// ---------- empresa e obras ----------

exports.registerConstructionCompany = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const d = request.data || {};
  const razaoSocial = cleanStr(d.razaoSocial, 120);
  const cnpj = onlyDigits(d.cnpj);
  const tipo = cleanStr(d.tipo, 30);
  const responsavel = cleanStr(d.responsavel, 100);
  const registroProfissional = cleanStr(d.registroProfissional, 40);

  if (razaoSocial.length < 3) throw new HttpsError("invalid-argument", "Informe a razão social.");
  if (!isValidCnpj(cnpj)) throw new HttpsError("invalid-argument", "CNPJ inválido.");
  if (!COMPANY_TYPES.includes(tipo)) throw new HttpsError("invalid-argument", "Tipo de empresa inválido.");
  if (responsavel.length < 3) throw new HttpsError("invalid-argument", "Informe o responsável.");

  const ref = db.collection("construction_companies").doc(uid);
  if ((await ref.get()).exists) throw new HttpsError("already-exists", "Você já tem uma empresa cadastrada.");
  const dup = await db.collection("construction_companies").where("cnpj", "==", cnpj).limit(1).get();
  if (!dup.empty) throw new HttpsError("already-exists", "Este CNPJ já está cadastrado em outra conta.");

  await ref.set({
    uid, razaoSocial, cnpj, tipo, responsavel, registroProfissional,
    status: "pending_review", // só validamos os dígitos do CNPJ; consulta na Receita é etapa futura
    createdAt: FieldValue.serverTimestamp(),
  });
  return {ok: true};
});

exports.createConstructionSite = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const d = request.data || {};
  const company = await db.collection("construction_companies").doc(uid).get();
  if (!company.exists) throw new HttpsError("failed-precondition", "Cadastre a construtora primeiro.");

  const nome = cleanStr(d.nome, 100);
  const cidade = cleanStr(d.cidade, 80);
  const uf = cleanStr(d.uf, 2).toUpperCase();
  const tipoObra = cleanStr(d.tipoObra, 30);
  const sistema = cleanStr(d.sistemaConstrutivo, 30);
  const area = toNum(d.areaConstruidaM2);
  const terreno = d.areaTerrenoM2 === "" || d.areaTerrenoM2 == null ? 0 : toNum(d.areaTerrenoM2);
  const verde = d.areaVerdePreservadaM2 === "" || d.areaVerdePreservadaM2 == null ? 0 : toNum(d.areaVerdePreservadaM2);

  if (nome.length < 3) throw new HttpsError("invalid-argument", "Informe o nome da obra.");
  if (cidade.length < 2 || !/^[A-Z]{2}$/.test(uf)) throw new HttpsError("invalid-argument", "Informe cidade e UF.");
  if (!SITE_TYPES.includes(tipoObra)) throw new HttpsError("invalid-argument", "Tipo de obra inválido.");
  if (!SYSTEMS.includes(sistema)) throw new HttpsError("invalid-argument", "Sistema construtivo inválido.");
  if (!(area > 0 && area <= 10000000)) throw new HttpsError("invalid-argument", "Área construída inválida.");
  if (!(terreno >= 0 && verde >= 0)) throw new HttpsError("invalid-argument", "Áreas não podem ser negativas.");
  if (terreno > 0 && verde > terreno) throw new HttpsError("invalid-argument", "A área verde não pode passar da área do terreno.");

  const existing = await db.collection("construction_sites").where("uid", "==", uid).get();
  if (existing.size >= 50) throw new HttpsError("resource-exhausted", "Limite de obras atingido.");

  const inicio = d.dataInicio ? new Date(d.dataInicio) : null;
  const ref = await db.collection("construction_sites").add({
    uid,
    nome, cidade, uf, tipoObra,
    sistemaConstrutivo: sistema,
    areaConstruidaM2: area,
    areaTerrenoM2: terreno,
    areaVerdePreservadaM2: verde,
    cnpjObra: onlyDigits(d.cnpjObra),
    responsavelTecnico: cleanStr(d.responsavelTecnico, 100),
    registroProfissional: cleanStr(d.registroProfissional, 40),
    dataInicio: inicio && !isNaN(inicio.getTime()) ? admin.firestore.Timestamp.fromDate(inicio) : null,
    createdAt: FieldValue.serverTimestamp(),
  });
  return {siteId: ref.id};
});

exports.getConstructionOverview = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const companySnap = await db.collection("construction_companies").doc(uid).get();
  if (!companySnap.exists) return {company: null, sites: []};
  const c = companySnap.data();
  const sitesSnap = await db.collection("construction_sites").where("uid", "==", uid).get();
  const sites = sitesSnap.docs
    .map((doc) => {
      const s = doc.data();
      return {
        id: doc.id, nome: s.nome, cidade: s.cidade, uf: s.uf,
        tipoObra: s.tipoObra, areaConstruidaM2: s.areaConstruidaM2,
        createdAt: iso(s.createdAt),
      };
    })
    .sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  return {
    company: {razaoSocial: c.razaoSocial, cnpj: c.cnpj, tipo: c.tipo, status: c.status},
    sites,
  };
});

// ---------- notas fiscais ----------

exports.importConstructionInvoice = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const siteId = validSiteId(request.data && request.data.siteId);
  const xml = request.data && request.data.xml;
  if (typeof xml !== "string" || xml.length < 200 || xml.length > 2000000) {
    throw new HttpsError("invalid-argument", "Arquivo XML inválido ou grande demais.");
  }
  const {data: site} = await getOwnedSite(uid, siteId);
  const companySnap = await db.collection("construction_companies").doc(uid).get();
  if (!companySnap.exists) throw new HttpsError("failed-precondition", "Cadastre a construtora primeiro.");
  const company = companySnap.data();

  const nfe = parseNfe(xml);
  const factors = await loadFactors();
  const items = nfe.items.map((it) => computeItem(it, factors));
  const accepted = [company.cnpj, onlyDigits(site.cnpjObra)].filter(Boolean);
  const recipientMatches = accepted.includes(nfe.destDoc);

  const itemsCalculados = items.filter((i) => i.status === "calculado").length;
  const itemsPendentes = items.filter((i) => i.status === "precisa_peso").length;
  const itemsSemFator = items.filter((i) => i.status === "sem_fator").length;
  const totalEmissionKgCO2e = sumEmission(items);

  // A chave de acesso é o ID do documento: a mesma nota nunca conta duas vezes na plataforma.
  const invRef = db.collection("construction_invoices").doc(nfe.chave);
  await db.runTransaction(async (tx) => {
    const cur = await tx.get(invRef);
    if (cur.exists) throw new HttpsError("already-exists", "Esta nota fiscal já foi importada.");
    tx.set(invRef, {
      uid, siteId,
      chave: nfe.chave,
      numero: nfe.numero,
      dataEmissao: nfe.dataEmissao,
      emitDoc: nfe.emitDoc,
      destDoc: nfe.destDoc,
      recipientMatches,
      xmlSha256: crypto.createHash("sha256").update(xml).digest("hex"),
      items,
      totalEmissionKgCO2e,
      createdAt: FieldValue.serverTimestamp(),
    });
  });

  return {
    chave: nfe.chave, numero: nfe.numero, itemsTotal: items.length,
    itemsCalculados, itemsPendentes, itemsSemFator,
    totalEmissionKgCO2e, recipientMatches,
  };
});

exports.setConstructionItemWeight = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const d = request.data || {};
  const chave = String(d.chave || "");
  const nItem = Number(d.nItem);
  const kg = toNum(d.kgPorUnidade);
  if (!/^\d{44}$/.test(chave) || !Number.isInteger(nItem)) throw new HttpsError("invalid-argument", "Item inválido.");
  if (!(kg > 0 && kg <= 100000)) throw new HttpsError("invalid-argument", "Peso inválido.");

  const factors = await loadFactors();
  const ref = db.collection("construction_invoices").doc(chave);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().uid !== uid) throw new HttpsError("not-found", "Nota não encontrada.");
    const inv = snap.data();
    let touched = false;
    const items = (inv.items || []).map((it) => {
      if (it.nItem === nItem && it.status === "precisa_peso") {
        touched = true;
        return computeItem({...it, kgPorUnidade: kg}, factors);
      }
      return it;
    });
    if (!touched) throw new HttpsError("failed-precondition", "Este item não está aguardando peso.");
    tx.update(ref, {items, totalEmissionKgCO2e: sumEmission(items)});
  });
  return {ok: true};
});

exports.getConstructionSummary = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const siteId = validSiteId(request.data && request.data.siteId);
  const {data: site} = await getOwnedSite(uid, siteId);

  const [invSnap, claimSnap] = await Promise.all([
    db.collection("construction_invoices").where("uid", "==", uid).where("siteId", "==", siteId).get(),
    db.collection("construction_claims").where("uid", "==", uid).where("siteId", "==", siteId).get(),
  ]);

  const byMaterial = {};
  const pendingItems = [];
  let total = 0;
  let itemsTotal = 0;
  let calculados = 0;
  let pendentes = 0;
  let semFator = 0;
  let mismatch = 0;
  let allValidated = true;

  invSnap.forEach((doc) => {
    const inv = doc.data();
    if (!inv.recipientMatches) mismatch++;
    for (const it of inv.items || []) {
      itemsTotal++;
      if (it.status === "calculado") {
        calculados++;
        total += it.emissionKgCO2e;
        if (it.factorStatus !== "validated") allValidated = false;
        const key = it.material || "Outros";
        if (!byMaterial[key]) byMaterial[key] = {material: key, kgMaterial: 0, emissionKgCO2e: 0};
        byMaterial[key].kgMaterial += it.kgMaterial || 0;
        byMaterial[key].emissionKgCO2e += it.emissionKgCO2e;
      } else if (it.status === "precisa_peso") {
        pendentes++;
        pendingItems.push({chave: inv.chave, nItem: it.nItem, descricao: it.descricao, unidade: it.unidade, qtd: it.qtd});
      } else if (it.status === "sem_fator") {
        semFator++;
      }
    }
  });

  const claims = {pending: 0, approved: 0, rejected: 0};
  claimSnap.forEach((doc) => {
    const s = doc.data().status;
    if (s === "pending_review") claims.pending++;
    else if (s === "approved") claims.approved++;
    else if (s === "rejected") claims.rejected++;
  });

  const area = site.areaConstruidaM2 || 0;
  return {
    site: {
      nome: site.nome, cidade: site.cidade, uf: site.uf,
      areaConstruidaM2: area, areaVerdePreservadaM2: site.areaVerdePreservadaM2 || 0,
      sistemaConstrutivo: site.sistemaConstrutivo,
    },
    invoices: invSnap.size,
    items: {total: itemsTotal, calculados, pendentesPeso: pendentes, semFator},
    totalEmissionKgCO2e: round3(total),
    kgCO2ePerM2: area > 0 ? round3(total / area) : null,
    byMaterial: Object.values(byMaterial)
      .map((m) => ({...m, kgMaterial: round3(m.kgMaterial), emissionKgCO2e: round3(m.emissionKgCO2e)}))
      .sort((a, b) => b.emissionKgCO2e - a.emissionKgCO2e),
    pendingItems: pendingItems.slice(0, 50),
    factorsAllValidated: allValidated,
    recipientMismatchCount: mismatch,
    benchmark: BENCHMARK,
    claims,
  };
});

// ---------- reduções declaradas (fila de revisão; não creditam coin) ----------

exports.submitConstructionClaim = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  const d = request.data || {};
  const siteId = validSiteId(d.siteId);
  await getOwnedSite(uid, siteId);

  const claimType = cleanStr(d.claimType, 40);
  const titulo = cleanStr(d.titulo, 100);
  const baseline = cleanStr(d.baselineDescription, 600);
  const alternativa = cleanStr(d.alternativeDescription, 600);
  const evidencias = cleanStr(d.evidenceNote, 600);
  const declared = toNum(d.declaredKgCO2e);

  if (!CLAIM_TYPES.includes(claimType)) throw new HttpsError("invalid-argument", "Tipo de redução inválido.");
  if (titulo.length < 3) throw new HttpsError("invalid-argument", "Dê um título à redução.");
  if (baseline.length < 10 || alternativa.length < 10) {
    throw new HttpsError("invalid-argument", "Descreva a linha de base e a alternativa adotada.");
  }
  if (!(declared > 0 && declared <= 1e9)) throw new HttpsError("invalid-argument", "Estimativa inválida.");

  const open = await db.collection("construction_claims")
    .where("uid", "==", uid).where("status", "==", "pending_review").get();
  if (open.size >= 100) throw new HttpsError("resource-exhausted", "Muitas reduções aguardando revisão.");

  const ref = await db.collection("construction_claims").add({
    uid, siteId, claimType, titulo,
    baselineDescription: baseline,
    alternativeDescription: alternativa,
    evidenceNote: evidencias,
    declaredKgCO2e: declared, // número do usuário, NÃO é verificado
    status: "pending_review",
    createdAt: FieldValue.serverTimestamp(),
  });
  return {claimId: ref.id};
});

exports.adminListConstructionClaims = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  await requireAdmin(uid);
  const snap = await db.collection("construction_claims").where("status", "==", "pending_review").limit(100).get();
  return {
    claims: snap.docs.map((doc) => {
      const c = doc.data();
      return {
        id: doc.id, uid: c.uid, siteId: c.siteId, claimType: c.claimType, titulo: c.titulo,
        baselineDescription: c.baselineDescription, alternativeDescription: c.alternativeDescription,
        evidenceNote: c.evidenceNote, declaredKgCO2e: c.declaredKgCO2e, createdAt: iso(c.createdAt),
      };
    }),
  };
});

exports.adminReviewConstructionClaim = onCall(OPTS, async (request) => {
  const uid = requireUid(request);
  await requireAdmin(uid);
  const d = request.data || {};
  const claimId = cleanStr(d.claimId, 40);
  const decision = cleanStr(d.decision, 10);
  const notes = cleanStr(d.notes, 600);
  if (!claimId || !["approved", "rejected"].includes(decision)) {
    throw new HttpsError("invalid-argument", "Dados inválidos.");
  }
  let approvedKg = null;
  if (decision === "approved") {
    approvedKg = toNum(d.approvedKgCO2e);
    if (!(approvedKg > 0)) throw new HttpsError("invalid-argument", "Informe o valor aprovado em kg CO2e.");
  }
  const ref = db.collection("construction_claims").doc(claimId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().status !== "pending_review") {
      throw new HttpsError("failed-precondition", "Esta redução não está pendente.");
    }
    tx.update(ref, {
      status: decision,
      approvedKgCO2e: approvedKg,
      reviewNotes: notes,
      reviewedBy: uid,
      reviewedAt: FieldValue.serverTimestamp(),
      // Crédito de coin NÃO está ligado. Ligar só depois de revisar o esquema da carteira.
      coinCredit: {status: decision === "approved" ? "pending_wiring" : "not_applicable"},
    });
  });
  return {ok: true};
});
