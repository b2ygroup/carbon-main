// functions/inventory_rules.js
//
// Regras de pré-validação do inventário de emissões declarado pela empresa.
// São verificações determinísticas (completude, coerência, reprodutibilidade
// do cálculo e plausibilidade). Não são auditoria nem verificação: servem
// para a empresa corrigir o dossiê antes de enviá-lo a um verificador
// independente.

const CATEGORY_SCOPE = {
  s1_estacionaria: 1,
  s1_movel: 1,
  s1_fugitivas: 1,
  s1_processos: 1,
  s2_localizacao: 2,
  s2_escolha: 2,
  s2_vapor: 2,
  s3_bens_servicos: 3,
  s3_transporte_entrada: 3,
  s3_residuos: 3,
  s3_viagens: 3,
  s3_deslocamento: 3,
  s3_transporte_saida: 3,
  s3_uso_produtos: 3,
  s3_fim_vida: 3,
  s3_outros: 3,
};

const CATEGORY_LABELS = {
  s1_estacionaria: "Combustão estacionária",
  s1_movel: "Combustão móvel (frota própria)",
  s1_fugitivas: "Emissões fugitivas",
  s1_processos: "Processos industriais",
  s2_localizacao: "Energia elétrica (localização)",
  s2_escolha: "Energia elétrica (escolha de compra)",
  s2_vapor: "Vapor, calor ou refrigeração comprados",
  s3_bens_servicos: "Bens e serviços comprados",
  s3_transporte_entrada: "Transporte a montante",
  s3_residuos: "Resíduos gerados nas operações",
  s3_viagens: "Viagens a negócios",
  s3_deslocamento: "Deslocamento de funcionários",
  s3_transporte_saida: "Transporte a jusante",
  s3_uso_produtos: "Uso dos produtos vendidos",
  s3_fim_vida: "Fim de vida dos produtos",
  s3_outros: "Outras emissões de escopo 3",
};

const METHODS = ["medido", "calculado", "estimado"];
const VERIFICATIONS = ["declared", "third_party"];
const DOC_TYPES = [
  "nota_fiscal",
  "fatura_energia",
  "abastecimento",
  "mtr",
  "laudo",
  "relatorio",
  "planilha",
  "contrato",
  "outros",
];

const YOY_LIMIT = 0.3;
const RECALC_TOLERANCE = 0.01;

function num(v) {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isFinite(n) ? n : null;
}

// Retorna a diferença relativa entre o declarado e qtd x fator / 1000.
function recalculation(d) {
  const qty = num(d.activityQty);
  const factor = num(d.factor);
  const tons = num(d.tco2e);
  if (qty === null || factor === null || tons === null || qty <= 0 || factor <= 0) {
    return null;
  }
  const expected = (qty * factor) / 1000;
  const diff = Math.abs(tons - expected);
  return {expected, diff, rel: expected > 0 ? diff / expected : 0};
}

function validateInventory({declarations, documents, previous}) {
  const findings = [];
  const add = (severity, code, message, refId) =>
    findings.push({severity, code, message, refId: refId || ""});

  if (!declarations.length) {
    add("error", "E001", "Nenhuma fonte de emissão declarada neste ano.");
    return summarize(findings);
  }

  const docsByDecl = {};
  const declsByHash = {};
  documents.forEach((doc) => {
    if (doc.declarationId) {
      docsByDecl[doc.declarationId] = (docsByDecl[doc.declarationId] || 0) + 1;
      (declsByHash[doc.sha256] = declsByHash[doc.sha256] || new Set()).add(doc.declarationId);
    }
  });
  const generalDocs = documents.filter((doc) => !doc.declarationId).length;

  const byCategory = {};
  declarations.forEach((d) => {
    const catKey = `${d.category}|${String(d.facility || "").trim()}`;
    byCategory[catKey] = (byCategory[catKey] || 0) + 1;
    const label = CATEGORY_LABELS[d.category] || d.category;

    if (!(d.category in CATEGORY_SCOPE) || CATEGORY_SCOPE[d.category] !== d.scope) {
      add("error", "E002", `${label}: categoria incompatível com o escopo ${d.scope}.`, d.id);
    }
    const tons = num(d.tco2e);
    if (tons === null || tons <= 0) {
      add("error", "E002", `${label}: valor em tCO2e inválido.`, d.id);
    }
    if (d.verification === "third_party" && !String(d.verifier || "").trim()) {
      add("error", "E004", `${label}: verificação por terceiro sem o nome de quem verificou.`, d.id);
    }

    const rc = recalculation(d);
    if (rc && rc.rel > RECALC_TOLERANCE && rc.diff > 0.01) {
      add("error", "E003",
          `${label}: o valor declarado (${fmt(d.tco2e)} t) diverge do cálculo quantidade x fator ` +
          `(${fmt(rc.expected)} t). Corrija o valor ou os dados de atividade.`, d.id);
    }
    if (d.method === "calculado" && !rc) {
      add("warning", "W003",
          `${label}: método "cálculo" sem quantidade e fator informados. O verificador não conseguirá reproduzir o número.`, d.id);
    }
    if (rc && !String(d.factorSource || "").trim()) {
      add("warning", "W004", `${label}: informe a fonte do fator de emissão.`, d.id);
    }

    const hasDoc = (docsByDecl[d.id] || 0) > 0 || !!d.evidenceName;
    if (!hasDoc) {
      add(d.method === "estimado" ? "warning" : "error", "E005",
          `${label}: sem documento de evidência anexado.`, d.id);
    }
  });

  Object.keys(byCategory).forEach((key) => {
    if (byCategory[key] > 1) {
      const [cat, facility] = key.split("|");
      const where = facility ? ` na unidade "${facility}"` : "";
      add("warning", "W001",
          `Há ${byCategory[key]} lançamentos na categoria "${CATEGORY_LABELS[cat] || cat}"${where}. Confirme que não há dupla contagem.`);
    }
  });

  // Várias unidades (fábricas/filiais): todo lançamento precisa dizer de qual unidade é.
  const facilities = new Set(declarations.map((d) => String(d.facility || "").trim()).filter(Boolean));
  const withoutFacility = declarations.filter((d) => !String(d.facility || "").trim());
  if (facilities.size > 0 && withoutFacility.length > 0) {
    add("warning", "W007",
        `${withoutFacility.length} lançamento(s) sem unidade operacional, enquanto outros indicam a unidade. ` +
        "Informe a unidade para que o verificador consiga delimitar o inventário.");
  }
  if (facilities.size > 1) {
    add("info", "I004",
        `Inventário com ${facilities.size} unidades operacionais. Registre nas observações o critério de consolidação ` +
        "(controle operacional, controle financeiro ou participação societária).");
  }

  Object.keys(declsByHash).forEach((hash) => {
    if (declsByHash[hash].size > 1) {
      add("warning", "W006",
          "O mesmo arquivo foi usado como evidência em lançamentos diferentes. Confirme que ele cobre todos.");
    }
  });

  const scopes = new Set(declarations.map((d) => d.scope));
  if (!scopes.has(1)) {
    add("warning", "W002", "Escopo 1 sem lançamentos. Confirme que a empresa não tem combustão, frota própria ou gases fugitivos.");
  }
  if (!scopes.has(2)) {
    add("warning", "W002", "Escopo 2 sem lançamentos. Empresas com energia elétrica comprada normalmente precisam declará-lo.");
  }
  if (!scopes.has(3)) {
    add("info", "I001", "Escopo 3 não apurado. Registre nas observações quais categorias foram excluídas e por quê.");
  }
  if (!documents.length && !declarations.some((d) => d.evidenceName)) {
    add("info", "I002", "Nenhum documento foi enviado ainda. Suba notas, faturas e laudos para formar o dossiê.");
  } else if (generalDocs > 0) {
    add("info", "I003", `${generalDocs} documento(s) sem lançamento associado. Eles seguem no dossiê como material de apoio.`);
  }

  // Plausibilidade: variação anual por categoria.
  const prev = {};
  (previous || []).forEach((d) => {
    prev[d.category] = (prev[d.category] || 0) + (num(d.tco2e) || 0);
  });
  const cur = {};
  declarations.forEach((d) => {
    cur[d.category] = (cur[d.category] || 0) + (num(d.tco2e) || 0);
  });
  Object.keys(cur).forEach((cat) => {
    if (prev[cat] > 0) {
      const change = (cur[cat] - prev[cat]) / prev[cat];
      if (Math.abs(change) > YOY_LIMIT) {
        const sign = change > 0 ? "+" : "";
        add("warning", "W005",
            `Categoria "${CATEGORY_LABELS[cat] || cat}": variação de ${sign}${Math.round(change * 100)}% frente ao ano anterior. ` +
            "Registre a explicação nas observações.");
      }
    }
  });

  return summarize(findings);
}

function fmt(n) {
  return Number(n).toLocaleString("pt-BR", {maximumFractionDigits: 2});
}

function summarize(findings) {
  const order = {error: 0, warning: 1, info: 2};
  findings.sort((a, b) => order[a.severity] - order[b.severity]);
  return {
    findings,
    errors: findings.filter((f) => f.severity === "error").length,
    warnings: findings.filter((f) => f.severity === "warning").length,
    infos: findings.filter((f) => f.severity === "info").length,
  };
}

module.exports = {
  CATEGORY_SCOPE,
  CATEGORY_LABELS,
  METHODS,
  VERIFICATIONS,
  DOC_TYPES,
  validateInventory,
  recalculation,
};
