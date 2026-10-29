// functions/material_catalog.js
//
// Catálogo de materiais por capítulo da NCM (2 primeiros dígitos). Serve para
// classificar as notas de COMPRA (entrada de matéria-prima) de qualquer setor.
//
// Honestidade sobre os fatores: só entra fator com fonte pública verificada.
// Alumínio primário: IAI (média global 2023). Demais materiais: biblioteca com
// licença (factor_library.js), importada de arquivo oficial. Onde não há
// referência adequada o fator é null: a empresa informa o do seu fornecedor,
// SEMPRE com a fonte. A B2Y não inventa número.

"use strict";

const lib = require("./factor_library");

const CATEGORIES = [
  {
    id: "aluminio", label: "Alumínio", ncm: ["76"], biogenic: false,
    factor: {
      kgPerKg: 14.8,
      source: "International Aluminium Institute — média global do alumínio primário, 2023, berço ao portão",
      url: "https://international-aluminium.org/landing/aluminium-carbon-footprint-faqs/",
    },
  },
  {id: "aco_ferro", label: "Aço e ferro", ncm: ["72", "73"], biogenic: false, factor: null},
  {id: "outros_metais", label: "Outros metais (cobre, zinco, níquel...)", ncm: ["74", "75", "78", "79", "80", "81"], biogenic: false, factor: null},
  {id: "plasticos_borracha", label: "Plásticos e borracha", ncm: ["39", "40"], biogenic: false, factor: null},
  {id: "papel_papelao", label: "Papel e papelão", ncm: ["47", "48"], biogenic: true, factor: null},
  {id: "madeira_cortica", label: "Madeira e cortiça", ncm: ["44", "45"], biogenic: true, factor: null},
  {id: "vidro", label: "Vidro", ncm: ["70"], biogenic: false, factor: null},
  {id: "quimicos_tintas", label: "Químicos, tintas e vernizes", ncm: ["28", "29", "30", "31", "32", "33", "34", "35", "38"], biogenic: false, factor: null},
  {id: "minerais_construcao", label: "Minerais e materiais de construção", ncm: ["25", "68", "69"], biogenic: false, factor: null},
  {id: "texteis", label: "Têxteis", ncm: ["50", "51", "52", "53", "54", "55", "56", "57", "58", "59", "60", "61", "62", "63"], biogenic: false, factor: null},
  {id: "agro_alimentos", label: "Agropecuária e alimentos", ncm: ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24"], biogenic: false, factor: null},
  {id: "combustiveis", label: "Combustíveis (vão para o inventário, Escopo 1)", ncm: ["27"], biogenic: false, factor: null, fuel: true},
  {id: "outros", label: "Outros materiais", ncm: [], biogenic: false, factor: null},
];

const BY_ID = new Map(CATEGORIES.map((c) => [c.id, c]));
const BY_CHAPTER = new Map();
for (const c of CATEGORIES) for (const ch of c.ncm) BY_CHAPTER.set(ch, c.id);

// NCM vazio ou zerado = serviço/sem classificação fiscal de mercadoria.
function classifyNcm(ncm) {
  const d = String(ncm || "").replace(/\D/g, "");
  if (d.length < 2 || /^0+$/.test(d)) return null;
  return BY_CHAPTER.get(d.slice(0, 2)) || "outros";
}

function categoryOf(id) {
  return BY_ID.get(id) || BY_ID.get("outros");
}

// Fator efetivo, por prioridade:
//  1) o da empresa (com fonte; pode ter sido escolhido da biblioteca);
//  2) o padrão público da categoria (hoje, só alumínio: IAI);
//  3) a referência padrão da biblioteca com licença (ex.: Reino Unido/DESNZ);
//  4) nenhum (a categoria fica "falta fator").
function effectiveFactor(categoryId, companyFactors) {
  const own = companyFactors && companyFactors[categoryId];
  if (own && Number.isFinite(own.kgPerKg) && own.kgPerKg >= 0) {
    const e = own.libraryId ? lib.entry(own.libraryId) : null;
    if (e) {
      return {kgPerKg: own.kgPerKg, source: own.source, origin: "biblioteca", chosen: true, libraryId: e.libraryId, entryId: e.id, license: e.source.license};
    }
    return {kgPerKg: own.kgPerKg, source: own.source, origin: "empresa"};
  }
  const def = categoryOf(categoryId).factor;
  if (def) return {kgPerKg: def.kgPerKg, source: def.source, origin: "padrao"};
  const l = lib.defaultFor(categoryId);
  if (l) {
    return {kgPerKg: l.primaryKgPerKg, source: lib.sourceText(l), origin: "biblioteca", chosen: false, libraryId: l.libraryId, entryId: l.id, license: l.source.license};
  }
  return null;
}

function publicCatalog() {
  return CATEGORIES.map((c) => ({
    id: c.id, label: c.label, biogenic: c.biogenic, fuel: !!c.fuel,
    defaultFactor: c.factor ? {kgPerKg: c.factor.kgPerKg, source: c.factor.source, url: c.factor.url} : null,
    library: lib.forCategory(c.id).map(lib.publicEntry),
  }));
}

module.exports = {CATEGORIES, classifyNcm, categoryOf, effectiveFactor, publicCatalog, libraryMeta: lib.libraryMeta};
