#!/bin/bash
# Publica tudo da jornada Banco de uma vez:
#  1) servidor: testes, regras, API para bancos, segmentos e a demonstração pública;
#  2) app: confere o Flutter, publica o app web e GERA O APK (envia ao Storage e atualiza /baixar);
#  3) site e apresentação (appcarbon.com.br);
#  4) teste final da demonstração pública.
# Uso: bash scripts/publicar_tudo.sh
set -e
cd "$(dirname "$0")/.."

echo ">> 1/4 Servidor (API para bancos, segmentos, demonstração pública)."
bash scripts/publicar_banco.sh

echo ">> 2/4 App: análise do Flutter, app web e APK (publica o APK em appcarbon.com.br/baixar)."
(cd /Users/leonardoalves/Documents/carbon_site && ./publicar.sh app)

echo ">> 3/4 Site e apresentação (appcarbon.com.br)."
(cd /Users/leonardoalves/Documents/carbon_site && ./publicar.sh site)

echo ">> 4/4 Teste final da demonstração pública (esperado: HTTP 200 e totalKgCO2e 50)."
curl -s -X POST "https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/partnerApi/v1/demo/statements" -H "Content-Type: application/json" -d '{"transactions":[{"id":"t1","amountCents":10000,"channel":"card_debit","mcc":5541}]}' -w "\nHTTP %{http_code}\n" | tail -c 400
echo ">> Pronto. O APK novo está em https://appcarbon.com.br/baixar/"
