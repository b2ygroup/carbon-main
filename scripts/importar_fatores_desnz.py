#!/usr/bin/env python3
"""Importa os fatores de "Material use" do arquivo oficial do governo do Reino Unido
(UK Government GHG Conversion Factors for Company Reporting, DESNZ/Defra) para a
biblioteca de fatores da B2Y Carbon.

Uso (na pasta carbon-main):
  python3 scripts/importar_fatores_desnz.py data_fontes/desnz_2026_full_set.xlsx

Saída: functions/factor_data/desnz_2026.json

Regras:
  - Só lê números que estão no arquivo oficial. Nada vem de memória.
  - Se qualquer material esperado não for encontrado, ou a unidade não for "tonnes",
    o script PARA sem gravar nada.
  - Converte kg CO2e por tonelada em kg CO2e por kg (divide por 1000).
  - Guarda o hash do arquivo, a aba e a linha de cada valor, para conferência.

Licença dos dados: Open Government Licence v3.0 (Crown copyright). A atribuição
exigida fica gravada no JSON e é mostrada no app e nas declarações.
"""

import datetime
import hashlib
import json
import os
import sys

import openpyxl

SHEET = "Material use"

# (id, rótulo exato na coluna "Material" do arquivo, categoria da B2Y, rótulo em português,
#  é o fator padrão da categoria?, observação)
MAPA = [
    ("desnz26_plasticos_media", "Plastics: average plastics", "plasticos_borracha", "Plásticos: média", True,
     "Média de plásticos. Não cobre borracha (NCM 40): para borracha escolha outra referência ou informe o fator do fornecedor."),
    ("desnz26_plasticos_rigido", "Plastics: average plastic rigid", "plasticos_borracha", "Plásticos: rígido (média)", False, ""),
    ("desnz26_plasticos_filme", "Plastics: average plastic film", "plasticos_borracha", "Plásticos: filme (média)", False, ""),
    ("desnz26_pp", "Plastics: PP (incl. forming)", "plasticos_borracha", "Polipropileno (PP), com conformação", False, ""),
    ("desnz26_hdpe", "Plastics: HDPE (incl. forming)", "plasticos_borracha", "Polietileno de alta densidade (PEAD), com conformação", False, ""),
    ("desnz26_ldpe", "Plastics: LDPE and LLDPE (incl. forming)", "plasticos_borracha", "Polietileno de baixa densidade (PEBD/PEBDL), com conformação", False, ""),
    ("desnz26_pet", "Plastics: PET (incl. forming)", "plasticos_borracha", "PET, com conformação", False, ""),
    ("desnz26_ps", "Plastics: PS (incl. forming)", "plasticos_borracha", "Poliestireno (PS), com conformação", False, ""),
    ("desnz26_pvc", "Plastics: PVC (incl. forming)", "plasticos_borracha", "PVC, com conformação", False, ""),
    ("desnz26_pneus", "Tyres", "plasticos_borracha", "Pneus (borracha)", False, "Referência para borracha de pneus; não representa toda a borracha."),
    ("desnz26_papel_misto", "Paper and board: mixed", "papel_papelao", "Papel e papelão: misto", True,
     "O carbono biogênico segue tratamento próprio e não é remoção."),
    ("desnz26_papel", "Paper and board: paper", "papel_papelao", "Papel", False, ""),
    ("desnz26_papelao", "Paper and board: board", "papel_papelao", "Cartão/papelão", False, ""),
    ("desnz26_madeira", "Wood", "madeira_cortica", "Madeira", True, "O carbono biogênico segue tratamento próprio e não é remoção."),
    ("desnz26_vidro", "Glass", "vidro", "Vidro", True, ""),
    ("desnz26_aco_latas", "Metal: steel cans", "aco_ferro", "Aço (latas de aço)", False,
     "Aproximação: o arquivo traz aço apenas como latas. Produtos das NCM 72 e 73 podem ter fator bem diferente."),
    ("desnz26_aluminio_latas", "Metal: aluminium cans and foil (excl. forming)", "aluminio", "Alumínio: latas e folhas (sem conformação)", False,
     "Referência alternativa (mistura do Reino Unido). O padrão da B2Y para alumínio primário continua sendo a média global do IAI."),
    ("desnz26_metais_construcao", "Metals", "outros_metais", "Metais (média usada em construção)", False,
     "Média de metais de construção; pode não representar cobre, zinco ou níquel."),
    ("desnz26_agregados", "Aggregates", "minerais_construcao", "Agregados", False, ""),
    ("desnz26_concreto", "Concrete", "minerais_construcao", "Concreto", False, ""),
    ("desnz26_tijolos", "Bricks", "minerais_construcao", "Tijolos", False, ""),
    ("desnz26_gesso_acartonado", "Plasterboard", "minerais_construcao", "Placa de gesso acartonado", False, ""),
    ("desnz26_vestuario", "Clothing", "texteis", "Vestuário (média)", False, "Referência de roupas; tecidos e fios podem diferir."),
    ("desnz26_alimentos", "Food and drink", "agro_alimentos", "Alimentos e bebidas (média)", False, "Média muito ampla; prefira o fator do seu fornecedor."),
]


def die(msg):
    sys.exit("ERRO: " + msg + "\nNada foi gravado.")


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def num(v):
    if v is None or str(v).strip() == "":
        return None
    try:
        return float(v)
    except ValueError:
        return None


def main():
    if len(sys.argv) != 2:
        die("informe o caminho do arquivo .xlsx oficial.")
    path = sys.argv[1]
    if not os.path.exists(path):
        die("arquivo não encontrado: " + path)

    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    if SHEET not in wb.sheetnames:
        die("aba '%s' não encontrada." % SHEET)
    ws = wb[SHEET]

    intro_year, intro_version = None, None
    if "Introduction" in wb.sheetnames:
        for row in wb["Introduction"].iter_rows(min_row=1, max_row=12, values_only=True):
            cells = [c for c in row]
            for i, c in enumerate(cells):
                if c == "Year:" and i + 1 < len(cells):
                    intro_year = cells[i + 1]
                if c == "Version:" and i + 1 < len(cells):
                    intro_version = cells[i + 1]

    found = {}
    cols = None
    for rnum, row in enumerate(ws.iter_rows(values_only=True), start=1):
        row = list(row)
        heads = {}
        for j, v in enumerate(row):
            if isinstance(v, str):
                t = v.strip()
                if t in ("Primary material production", "Re-used", "Open-loop source", "Closed-loop source"):
                    heads[t] = j
        if "Primary material production" in heads:
            cols = heads
            continue
        if cols is None or len(row) < 3:
            continue
        label = row[1]
        if not isinstance(label, str):
            continue
        label = label.strip()
        unit = (row[2] or "")
        if label in found:
            continue
        found[label] = {
            "row": rnum, "unit": str(unit).strip(),
            "primary": num(row[cols["Primary material production"]]) if "Primary material production" in cols and len(row) > cols["Primary material production"] else None,
            "closed": num(row[cols["Closed-loop source"]]) if "Closed-loop source" in cols and len(row) > cols["Closed-loop source"] else None,
        }

    entries = []
    for (eid, desnz, cat, label_pt, is_default, note) in MAPA:
        f = found.get(desnz)
        if not f:
            die("material não encontrado no arquivo: '%s'." % desnz)
        if f["unit"].lower() != "tonnes":
            die("unidade inesperada para '%s': %r (esperado 'tonnes')." % (desnz, f["unit"]))
        if f["primary"] is None or f["primary"] < 0:
            die("valor de produção primária ausente ou inválido para '%s'." % desnz)
        entries.append({
            "id": eid, "categoryId": cat, "label": label_pt, "desnzLabel": desnz,
            "primaryKgPerKg": round(f["primary"] / 1000.0, 8),
            "closedLoopKgPerKg": None if f["closed"] is None else round(f["closed"] / 1000.0, 8),
            "isCategoryDefault": is_default, "note": note, "sheet": SHEET, "row": f["row"],
        })

    # Uma só referência padrão por categoria.
    seen = {}
    for e in entries:
        if e["isCategoryDefault"]:
            if e["categoryId"] in seen:
                die("mais de um padrão para a categoria " + e["categoryId"])
            seen[e["categoryId"]] = e["id"]

    out = {
        "libraryId": "desnz_2026",
        "source": {
            "name": "UK Government GHG Conversion Factors for Company Reporting 2026 (DESNZ/Defra), aba Material use",
            "publisher": "Department for Energy Security and Net Zero (Reino Unido)",
            "year": intro_year, "version": intro_version, "publishedOn": "2026-06-11",
            "url": "https://www.gov.uk/government/publications/greenhouse-gas-reporting-conversion-factors-2026",
            "license": "Open Government Licence v3.0",
            "licenseUrl": "https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/",
            "attribution": "Contém informação do setor público licenciada sob a Open Government Licence v3.0 (Crown copyright, governo do Reino Unido).",
            "gwp": "AR5 (100 anos)",
            "boundary": "Berço ao portão: extração, processamento primário e fabricação. Não considera créditos de emissão evitada.",
            "geography": "Reino Unido (referência internacional, não é dado brasileiro)",
            "unitConversion": "kg CO2e por tonelada do arquivo dividido por 1000",
        },
        "file": {"name": os.path.basename(path), "sha256": sha256_file(path), "importedAtIso": datetime.datetime.now(datetime.timezone.utc).isoformat()},
        "entries": entries,
    }
    dest = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "functions", "factor_data", "desnz_2026.json")
    dest = os.path.abspath(dest)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with open(dest, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print("OK: %d fatores gravados em %s" % (len(entries), dest))
    for e in entries:
        d = " (padrão)" if e["isCategoryDefault"] else ""
        print("  %-26s %-22s %9.5f kg/kg  linha %d%s" % (e["id"], e["categoryId"], e["primaryKgPerKg"], e["row"], d))


if __name__ == "__main__":
    main()
