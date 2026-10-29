#!/usr/bin/env python3
"""Gera NF-e FICTÍCIAS (XML com protocolo) para demonstrar a Pegada do Produto.

Atenção: os arquivos são de demonstração. Não têm validade fiscal e não devem
ser usados como notas reais. O CNPJ do emitente (venda) ou do destinatário
(compra) precisa ser o CNPJ da empresa logada no app, senão a plataforma recusa.

Exemplos (troque pelo CNPJ cadastrado na conta de teste):

  # venda de 120 mil aerossóis para um comprador fictício
  python3 scripts/gerar_nfe_exemplo.py venda --cnpj 11222333000181 --codigo AER-300 --qtd 120000

  # compra de matérias-primas (6 t de bobina de alumínio + resina, papelão, verniz e um frete que é ignorado)
  python3 scripts/gerar_nfe_exemplo.py compra --cnpj 11222333000181 --kg 6000
"""

import argparse
import datetime
import os
import random
import sys


def cnpj_com_digitos(base12: str) -> str:
    nums = [int(c) for c in base12]

    def dig(arr):
        pos = len(arr) - 7
        total = 0
        for n in arr:
            total += n * pos
            pos -= 1
            if pos < 2:
                pos = 9
        r = total % 11
        return 0 if r < 2 else 11 - r

    d1 = dig(nums)
    d2 = dig(nums + [d1])
    return base12 + str(d1) + str(d2)


def cnpj_valido(c: str) -> bool:
    c = "".join(ch for ch in c if ch.isdigit())
    return len(c) == 14 and len(set(c)) > 1 and cnpj_com_digitos(c[:12]) == c


def chave_ficticia(numero: int) -> str:
    # 44 dígitos: UF(35) + AAMM + 14 de CNPJ + modelo/série/numero... valores de exemplo, sem validade
    hoje = datetime.date.today()
    base = "35" + hoje.strftime("%y%m") + "00000000000000" + "55" + "001" + str(numero).zfill(9) + "1" + str(random.randint(10000000, 99999999))
    return base[:44].ljust(44, "0")


def xml_nfe(chave, numero, emit, emit_nome, dest, dest_nome, itens, data):
    det = ""
    for i, it in enumerate(itens, 1):
        det += (
            f'<det nItem="{i}"><prod><cProd>{it["cod"]}</cProd><xProd>{it["desc"]}</xProd>'
            f'<NCM>{it["ncm"]}</NCM><uCom>{it["un"]}</uCom><qCom>{it["qtd"]}</qCom>'
            f'<vProd>{it["valor"]}</vProd></prod></det>'
        )
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<nfeProc versao="4.00"><NFe><infNFe Id="NFe' + chave + '" versao="4.00">'
        f'<ide><nNF>{numero}</nNF><dhEmi>{data}T10:00:00-03:00</dhEmi><finNFe>1</finNFe></ide>'
        f'<emit><CNPJ>{emit}</CNPJ><xNome>{emit_nome}</xNome></emit>'
        f'<dest><CNPJ>{dest}</CNPJ><xNome>{dest_nome}</xNome></dest>'
        f'{det}</infNFe></NFe>'
        f'<protNFe versao="4.00"><infProt><chNFe>{chave}</chNFe><cStat>100</cStat>'
        '<xMotivo>Autorizado o uso da NF-e (EXEMPLO FICTICIO)</xMotivo></infProt></protNFe></nfeProc>\n'
    )


def main():
    ap = argparse.ArgumentParser(description="Gera NF-e fictícias para demonstração")
    ap.add_argument("tipo", choices=["venda", "compra"])
    ap.add_argument("--cnpj", required=True, help="CNPJ da empresa cadastrada na conta (14 dígitos)")
    ap.add_argument("--codigo", default="AER-300", help="código do produto (venda)")
    ap.add_argument("--descricao", default="Aerossol de aluminio 300 ml (exemplo)")
    ap.add_argument("--qtd", type=int, default=120000, help="unidades (venda)")
    ap.add_argument("--unidade", default="UN")
    ap.add_argument("--kg", type=float, default=6000, help="kg de bobina de alumínio (compra)")
    ap.add_argument("--numero", type=int, default=random.randint(1000, 9999))
    ap.add_argument("--comprador", default="Marca Compradora Exemplo SA")
    ap.add_argument("--data", default=datetime.date.today().isoformat())
    ap.add_argument("--saida", default=None)
    a = ap.parse_args()

    cnpj = "".join(ch for ch in a.cnpj if ch.isdigit())
    if not cnpj_valido(cnpj):
        sys.exit("CNPJ inválido. Use o CNPJ cadastrado na conta de empresa do app (14 dígitos).")

    outro = cnpj_com_digitos("998877660001")
    chave = chave_ficticia(a.numero)
    if a.tipo == "venda":
        xml = xml_nfe(
            chave, a.numero, cnpj, "Fabricante (conta de teste)", outro, a.comprador,
            [{"cod": a.codigo, "desc": a.descricao, "ncm": "76129090", "un": a.unidade, "qtd": a.qtd, "valor": "0.00"}],
            a.data,
        )
    else:
        xml = xml_nfe(
            chave, a.numero, outro, "Fornecedor de Aluminio Exemplo SA", cnpj, "Fabricante (conta de teste)",
            [{"cod": "BOB-ALU", "desc": "Bobina de aluminio (exemplo)", "ncm": "76061200", "un": "KG", "qtd": f"{a.kg:.4f}", "valor": "0.00"},
             {"cod": "RESINA-PP", "desc": "Resina de polipropileno (exemplo)", "ncm": "39021000", "un": "KG", "qtd": "800", "valor": "0.00"},
             {"cod": "CAIXA-PAP", "desc": "Caixa de papelao ondulado (exemplo)", "ncm": "48191000", "un": "KG", "qtd": "300", "valor": "0.00"},
             {"cod": "VERNIZ", "desc": "Verniz (exemplo)", "ncm": "32089019", "un": "KG", "qtd": "120", "valor": "0.00"},
             {"cod": "FRETE", "desc": "Frete (servico, sera ignorado)", "ncm": "00000000", "un": "UN", "qtd": "1", "valor": "0.00"}],
            a.data,
        )
    saida = a.saida or f"nfe_exemplo_{a.tipo}_{a.numero}.xml"
    with open(saida, "w", encoding="utf-8") as f:
        f.write(xml)
    print(f"Gerado: {os.path.abspath(saida)}")
    print("Arquivo de DEMONSTRACAO (fictício). Envie pelo app: Pegada do produto > Importar notas (XML).")


if __name__ == "__main__":
    main()
