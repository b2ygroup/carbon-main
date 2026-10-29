// scripts/catalog/build_catalog.js
//
// Lê vehicle_catalog_data.txt e monta os documentos de `vehicle_models`.
// Puro (sem Firebase): usado pelo seed e pelos testes.
"use strict";

const fs = require("fs");
const path = require("path");
const vc = require("../../functions/vehicle_catalog");

const CATEGORY_BY_BLOCK = {
  Carro: "Carro", Moto: "Moto", Caminhao: "Caminhao", Onibus: "Onibus", Barco: "Barco", Aviao: "Aviao",
};
const FLEX_START_YEAR = 2003;
const CATALOG_VERSION = 1;

function slug(s) {
  return String(s).normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
      .replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
}

function parse(text) {
  const rows = [];
  let category = null;
  let make = null;
  const errors = [];
  text.split(/\r?\n/).forEach((raw, i) => {
    const line = raw.trim();
    if (!line || (line.startsWith("#") && !line.startsWith("##"))) return;
    if (line.startsWith("@")) {
      category = CATEGORY_BY_BLOCK[line.slice(1).trim()];
      if (!category) errors.push(`linha ${i + 1}: categoria desconhecida`);
      return;
    }
    if (line.startsWith("##")) {
      make = line.slice(2).trim();
      return;
    }
    const parts = line.split("|").map((p) => p.trim());
    if (parts.length !== 4) {
      errors.push(`linha ${i + 1}: esperado 4 colunas`);
      return;
    }
    let [name, seg, years, code] = parts;
    let rowMake = make;
    if (name.includes(" :: ")) {
      const [m, ...rest] = name.split(" :: ");
      rowMake = m.trim();
      name = rest.join(" :: ").trim();
    }
    const ym = years.match(/^(\d{4})-(\d{4})$/);
    if (!category || !rowMake || !name || !ym || !code) {
      errors.push(`linha ${i + 1}: dados incompletos`);
      return;
    }
    rows.push({category, make: rowMake, model: name, segment: seg === "-" ? "" : seg, from: Number(ym[1]), to: Number(ym[2]), code, line: i + 1});
  });
  return {rows, errors};
}

// Combustível primário e lista de combustíveis aceitos para um modelo/ano.
function fuelsFor(row, year) {
  const {category, code} = row;
  const gnv = code.endsWith("g");
  const base = code.replace("g", "");
  let primary;
  let fuels;
  if (category === "Carro") {
    if (base === "F") {
      if (year < FLEX_START_YEAR) {
        primary = "gasoline";
        fuels = ["gasoline", "alcohol"];
      } else {
        primary = "flex";
        fuels = ["flex", "gasoline", "alcohol"];
      }
    } else if (base === "G") {
      primary = "gasoline"; fuels = ["gasoline"];
    } else if (base === "D") {
      primary = "diesel"; fuels = ["diesel"];
    } else if (base === "E") {
      primary = "electric"; fuels = ["electric"];
    } else if (base === "H") {
      primary = "hybrid"; fuels = ["hybrid", "gasoline"];
    } else {
      return null;
    }
    if (gnv) fuels = [...fuels, "gnv"];
  } else if (category === "Moto") {
    if (base === "F") {
      primary = year < 2009 ? "gasoline" : "flex";
      fuels = primary === "flex" ? ["flex", "gasoline", "alcohol"] : ["gasoline"];
    } else if (base === "G") {
      primary = "gasoline"; fuels = ["gasoline"];
    } else if (base === "E") {
      primary = "electric"; fuels = ["electric"];
    } else {
      return null;
    }
  } else if (category === "Caminhao" || category === "Onibus") {
    if (base === "D") {
      primary = "diesel"; fuels = ["diesel"];
    } else if (base === "E") {
      primary = "electric"; fuels = ["electric"];
    } else {
      return null;
    }
  } else if (category === "Barco") {
    if (base === "G") {
      primary = "gasoline"; fuels = ["gasoline"];
    } else if (base === "D") {
      primary = "diesel"; fuels = ["diesel"];
    } else {
      return null;
    }
  } else if (category === "Aviao") {
    if (base === "A") {
      primary = "gasoline"; fuels = ["gasoline"];
    } else if (base === "K") {
      primary = "kerosene"; fuels = ["kerosene"];
    } else {
      return null;
    }
  } else {
    return null;
  }
  return {primary, fuels};
}

function buildDocs(text) {
  const {rows, errors} = parse(text || fs.readFileSync(path.join(__dirname, "vehicle_catalog_data.txt"), "utf8"));
  const docs = [];
  const seen = new Set();
  for (const row of rows) {
    if (row.from > row.to) errors.push(`linha ${row.line}: intervalo de anos invertido`);
    for (let year = row.from; year <= row.to; year++) {
      const f = fuelsFor(row, year);
      if (!f) {
        errors.push(`linha ${row.line}: código "${row.code}" inválido para ${row.category}`);
        break;
      }
      const type = vc.resolveVehicleType({category: row.category, fuel: f.primary, segment: row.segment, model: row.model});
      if (!type) {
        errors.push(`linha ${row.line}: sem tipo de emissão para ${row.category}/${f.primary}`);
        break;
      }
      const id = `b2y_${slug(row.category)}_${slug(row.make)}_${slug(row.model)}_${year}`;
      if (seen.has(id)) {
        errors.push(`linha ${row.line}: id duplicado ${id}`);
        continue;
      }
      seen.add(id);
      docs.push({
        id,
        data: {
          make: row.make, model: row.model, version: "", year, category: row.category,
          fuel: f.primary, fuels: f.fuels, type, segment: row.segment,
          source: "b2y_catalog", catalogVersion: CATALOG_VERSION,
        },
      });
    }
  }
  return {docs, errors};
}

module.exports = {parse, fuelsFor, buildDocs, slug, CATALOG_VERSION};
