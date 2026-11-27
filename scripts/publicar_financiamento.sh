#!/bin/bash
# Publica a jornada Financiamento sustentável: libera o segmento "finance" no servidor
# (getUserSegments e setUserSegments). O app (tela nova) vai no ./publicar.sh app.
# Uso: bash scripts/publicar_financiamento.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/2 Testes dos segmentos..."
(cd functions && npx jest --runInBand test/segments.test.js)

firebase login:use lionsolutioncorp@gmail.com || true
echo ">> 2/2 Funções de segmentos..."
firebase deploy --only functions:getUserSegments,functions:setUserSegments --project "$PROJETO"

echo ">> Pronto. Agora publique o app: ./publicar.sh app"
