#!/usr/bin/env python3
"""Importa a tabela de fatores por GASTO (kg CO2e por real) para a biblioteca da B2Y Carbon.

Uso (na pasta carbon-main):
  python3 scripts/importar_fatores_gasto.py data_fontes/fatores_gasto.csv

O CSV vem de uma fonte pública OFICIAL, com licença que permita o uso, e traz as colunas:
  categoria;kg_por_real;fonte;versao;licenca;url_fonte;aba_ou_tabela;linha

  - categoria: uma destas (as mesmas do motor de cálculo):
      combustivel, transporte_aereo, transporte_terrestre, alimentacao, restaurantes,
      hospedagem, energia_servicos, varejo, servicos, outros
  - kg_por_real: número com ponto ou vírgula decimal (já convertido para BRL pela equipe;
    registre na coluna "fonte" como a conversão de moeda/ano-base foi feita).

Regras:
  - Nada é digitado de memória: só entra o que está no CSV, com fonte, versão, licença e linha.
  - O script PARA sem gravar se faltar categoria, se houver número inválido, negativo ou zero,
    se a mesma categoria aparecer duas vezes ou se faltar qualquer campo de fonte.
  - Grava o hash do CSV em functions/factor_data/spend_reference.json.
  - O status gravado é "em_validacao". Quem muda para "validada" é a pessoa responsável,
    à mão, depois da validação por especialista ou terceiro independente.
"""

import csv
import datetime
import hashlib
import json
import os
import sys

CATEGORIAS = [
    "combustivel", "transporte_aereo", "transporte_terrestre", "alimentacao", "restaurantes",
    "hospedagem", "energia_servicos", "varejo", "servicos", "outros",
]
COLUNAS = ["categoria", "kg_por_real", "fonte", "versao", "licenca", "url_fonte", "aba_ou_tabela", "linha"]


def parar(msg):
    print("ERRO:", msg)
    sys.exit(1)


def main():
    if len(sys.argv) != 2:
        parar("Uso: python3 scripts/importar_fatores_gasto.py caminho/do/arquivo.csv")
    caminho = sys.argv[1]
    if not os.path.exists(caminho):
        parar(f"Arquivo não encontrado: {caminho}")
    bruto = open(caminho, "rb").read()
    sha = hashlib.sha256(bruto).hexdigest()
    linhas = list(csv.DictReader(bruto.decode("utf-8-sig").splitlines(), delimiter=";"))
    if not linhas:
        parar("CSV vazio.")
    faltando = [c for c in COLUNAS if c not in linhas[0]]
    if faltando:
        parar(f"Colunas ausentes: {', '.join(faltando)}")

    entries = []
    vistas = set()
    for i, l in enumerate(linhas, start=2):
        cat = l["categoria"].strip()
        if cat not in CATEGORIAS:
            parar(f"Linha {i}: categoria desconhecida '{cat}'.")
        if cat in vistas:
            parar(f"Linha {i}: categoria '{cat}' repetida.")
        vistas.add(cat)
        for campo in ("fonte", "versao", "licenca", "url_fonte", "aba_ou_tabela", "linha"):
            if not l[campo].strip():
                parar(f"Linha {i}: campo '{campo}' vazio. Toda linha precisa de fonte, versão, licença e posição.")
        try:
            v = float(l["kg_por_real"].replace(",", "."))
        except ValueError:
            parar(f"Linha {i}: kg_por_real inválido.")
        if not (v > 0):
            parar(f"Linha {i}: kg_por_real deve ser maior que zero.")
        entries.append({
            "id": f"gasto_{cat}",
            "categoryId": cat,
            "label": cat,
            "kgPerBRL": v,
            "source": {k: l[k].strip() for k in ("fonte", "versao", "licenca", "url_fonte", "aba_ou_tabela", "linha")},
        })
    ausentes = [c for c in CATEGORIAS if c not in vistas]
    if ausentes:
        parar(f"Faltam categorias: {', '.join(ausentes)}")

    saida = {
        "libraryId": "gasto-referencia-br",
        "status": "em_validacao",
        "version": datetime.date.today().isoformat(),
        "importedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "file": {"name": os.path.basename(caminho), "sha256": sha},
        "note": "Importado de fonte oficial. Falta a validação por especialista. Troque o status para 'validada' "
                "somente depois dela. Enquanto não for 'validada', a produção da API de bancos recusa calcular.",
        "entries": entries,
    }
    destino = os.path.join(os.path.dirname(__file__), "..", "functions", "factor_data", "spend_reference.json")
    with open(destino, "w", encoding="utf-8") as f:
        json.dump(saida, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"OK: {len(entries)} categorias gravadas em {os.path.normpath(destino)}")
    print("Status: em_validacao. Próximo passo: validação por especialista, depois mudar para 'validada'.")


if __name__ == "__main__":
    main()
