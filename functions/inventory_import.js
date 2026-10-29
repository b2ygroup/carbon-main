// functions/inventory_import.js
//
// Leitura de planilha CSV para o inventário em lote. Parte pura (sem Firestore):
// reconhece separador (; , ou tab), aspas, BOM, números no formato brasileiro e
// cabeçalhos em português, com ou sem acento.

"use strict";

const MAX_ROWS = 150;
const MAX_CHARS = 250000;

const TEMPLATE_HEADER = [
  "categoria", "unidade_operacional", "quantidade", "unidade_medida", "fator", "fonte_fator", "tco2e", "metodo", "observacoes",
];

const ALIASES = {
  categoria: "category", category: "category",
  unidade_operacional: "facility", unidade: "facility", fabrica: "facility", filial: "facility", planta: "facility", facility: "facility",
  quantidade: "activityQty", qtd: "activityQty", atividade: "activityQty", activityqty: "activityQty",
  unidade_medida: "activityUnit", un_medida: "activityUnit", medida: "activityUnit", activityunit: "activityUnit",
  fator: "factor", fator_emissao: "factor", factor: "factor",
  fonte_fator: "factorSource", fonte: "factorSource", factorsource: "factorSource",
  tco2e: "tco2e", emissoes: "tco2e", emissoes_tco2e: "tco2e",
  metodo: "method", method: "method",
  observacoes: "notes", observacao: "notes", obs: "notes", notes: "notes",
};

function strip(s) {
  return String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().trim();
}

function headerKey(h) {
  return strip(h).replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
}

function detectDelimiter(firstLine) {
  const counts = {";": 0, ",": 0, "\t": 0};
  let inQuotes = false;
  for (const ch of firstLine) {
    if (ch === "\"") inQuotes = !inQuotes;
    else if (!inQuotes && ch in counts) counts[ch] += 1;
  }
  return Object.keys(counts).sort((a, b) => counts[b] - counts[a])[0];
}

function parseRows(text, delimiter) {
  const rows = [];
  let row = [];
  let cur = "";
  let inQuotes = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === "\"" && text[i + 1] === "\"") {
        cur += "\"";
        i++;
      } else if (ch === "\"") {
        inQuotes = false;
      } else {
        cur += ch;
      }
    } else if (ch === "\"") {
      inQuotes = true;
    } else if (ch === delimiter) {
      row.push(cur);
      cur = "";
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && text[i + 1] === "\n") i++;
      row.push(cur);
      cur = "";
      rows.push(row);
      row = [];
    } else {
      cur += ch;
    }
  }
  row.push(cur);
  rows.push(row);
  return rows.filter((r) => r.some((c) => String(c).trim() !== ""));
}

// "1.250,5" -> 1250.5 | "1250.5" -> 1250.5 | "1.250" -> 1250 | "0,0385" -> 0.0385
function parseNumberBR(raw) {
  let s = String(raw === undefined || raw === null ? "" : raw).trim().replace(/\s+/g, "");
  if (s === "") return {empty: true};
  if (!/^-?[0-9.,]+$/.test(s)) return {invalid: true};
  if (s.includes(",")) {
    s = s.replace(/\./g, "").replace(",", ".");
  } else if ((s.match(/\./g) || []).length > 1) {
    s = s.replace(/\./g, "");
  } else if (/^[0-9]{1,3}\.[0-9]{3}$/.test(s)) {
    s = s.replace(".", "");
  }
  const n = Number(s);
  return Number.isFinite(n) ? {value: n} : {invalid: true};
}

function categoryMap(categoryLabels) {
  const map = {};
  Object.keys(categoryLabels).forEach((key) => {
    map[strip(key)] = key;
    map[strip(categoryLabels[key])] = key;
  });
  return map;
}

const METHOD_ALIASES = {
  medido: "medido", medicao: "medido", calculado: "calculado", calculo: "calculado", estimado: "estimado", estimativa: "estimado",
};

// Retorna {rows:[{line, raw, error?}], problems:[...], delimiter}
function parseInventoryCsv(text, categoryLabels) {
  const problems = [];
  const t0 = String(text || "");
  const t = t0.charCodeAt(0) === 0xFEFF ? t0.slice(1) : t0;
  if (!t.trim()) return {rows: [], problems: ["O arquivo está vazio."], delimiter: ";"};
  if (t.length > MAX_CHARS) return {rows: [], problems: ["Arquivo grande demais. Divida em partes de até 150 linhas."], delimiter: ";"};

  const firstLine = t.split(/\r?\n/).find((l) => l.trim() !== "") || "";
  const delimiter = detectDelimiter(firstLine);
  const table = parseRows(t, delimiter);
  const header = table[0].map(headerKey);
  const fields = header.map((h) => ALIASES[h] || null);
  if (!fields.includes("category")) {
    return {rows: [], problems: ["Não encontrei a coluna \"categoria\" no cabeçalho."], delimiter};
  }
  const unknown = table[0].filter((_, i) => !fields[i]).map((h) => String(h).trim()).filter(Boolean);
  if (unknown.length) problems.push(`Colunas ignoradas: ${unknown.join(", ")}.`);

  const cats = categoryMap(categoryLabels);
  const body = table.slice(1);
  if (body.length > MAX_ROWS) {
    return {rows: [], problems: [`O arquivo tem ${body.length} linhas. O máximo por importação é ${MAX_ROWS}.`], delimiter};
  }
  if (!body.length) return {rows: [], problems: ["O arquivo tem só o cabeçalho, sem linhas de dados."], delimiter};

  const rows = body.map((cells, idx) => {
    const line = idx + 2;
    const raw = {};
    const errors = [];
    fields.forEach((f, i) => {
      if (!f) return;
      const cell = cells[i] === undefined ? "" : String(cells[i]).trim();
      if (f === "activityQty" || f === "factor" || f === "tco2e") {
        const n = parseNumberBR(cell);
        if (n.invalid) errors.push(`valor numérico inválido em "${header[i]}" (${cell})`);
        else if (!n.empty) raw[f] = n.value;
      } else if (f === "category") {
        const key = cats[strip(cell)] || cats[strip(cell).replace(/\s+/g, "_")];
        if (!key) errors.push(`categoria desconhecida (${cell || "vazia"})`);
        else raw.category = key;
      } else if (f === "method") {
        if (cell) {
          const m = METHOD_ALIASES[strip(cell)];
          if (!m) errors.push(`método inválido (${cell}); use medido, calculado ou estimado`);
          else raw.method = m;
        }
      } else if (cell) {
        raw[f] = cell;
      }
    });
    return {line, raw, error: errors.join("; ")};
  });
  return {rows, problems, delimiter};
}

function templateCsv(sample) {
  const lines = [TEMPLATE_HEADER.join(";")];
  (sample || []).forEach((r) => lines.push(r.join(";")));
  return lines.join("\n") + "\n";
}

module.exports = {parseInventoryCsv, parseNumberBR, templateCsv, TEMPLATE_HEADER, MAX_ROWS, MAX_CHARS};
