// functions/factor_library.js
//
// Biblioteca de fatores de emissão com fonte e LICENÇA registradas.
//
// Regras:
//  - Todo número vem de arquivo oficial importado por script (scripts/importar_fatores_desnz.py),
//    com hash do arquivo, aba e linha. Nada é digitado de memória.
//  - Cada fonte guarda licença, URL da licença e o texto de atribuição exigido.
//  - Fatores da biblioteca são REFERÊNCIAS internacionais (aqui, Reino Unido): não são
//    dado brasileiro nem do fornecedor. Servem para estimar quando a empresa ainda não tem o
//    fator do seu fornecedor, e o rótulo da qualidade do dado continua "estimado".

"use strict";

const desnz = require("./factor_data/desnz_2026.json");

const LIBRARIES = [desnz];

const ENTRIES = new Map();
for (const lib of LIBRARIES) {
  for (const e of lib.entries) {
    ENTRIES.set(e.id, {...e, libraryId: lib.libraryId, source: lib.source});
  }
}

function entry(id) {
  return ENTRIES.get(id) || null;
}

function forCategory(categoryId) {
  return [...ENTRIES.values()].filter((e) => e.categoryId === categoryId);
}

function defaultFor(categoryId) {
  return forCategory(categoryId).find((e) => e.isCategoryDefault) || null;
}

function sourceText(e) {
  return `${e.source.name} — ${e.desnzLabel} (linha ${e.row}); licença ${e.source.license}`;
}

function publicEntry(e) {
  return {
    id: e.id, label: e.label, kgPerKg: e.primaryKgPerKg, closedLoopKgPerKg: e.closedLoopKgPerKg, isDefault: !!e.isCategoryDefault,
    note: e.note || "", libraryId: e.libraryId,
  };
}

function libraryMeta() {
  return LIBRARIES.map((l) => ({
    libraryId: l.libraryId, name: l.source.name, publisher: l.source.publisher, year: l.source.year, version: l.source.version,
    url: l.source.url, license: l.source.license, licenseUrl: l.source.licenseUrl, attribution: l.source.attribution,
    gwp: l.source.gwp, boundary: l.source.boundary, geography: l.source.geography, fileSha256: l.file.sha256, entries: l.entries.length,
  }));
}

module.exports = {entry, forCategory, defaultFor, sourceText, publicEntry, libraryMeta, LIBRARIES};
