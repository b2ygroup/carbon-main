#!/bin/bash
# Publica o jogo "Guardiões das Cidades": regras do Firestore + funções + site.
# Uso: bash scripts/publicar_jogo.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 0/4 Testes do backend do jogo..."
(cd functions && npx jest --runInBand test/jogo_cidades.test.js)

echo ">> 1/4 Regras do Firestore (coleções jogo_*)..."
firebase deploy --only firestore:rules --project "$PROJETO"

echo ">> 2/4 Funções do jogo (lotes pequenos para não estourar a cota)..."
firebase deploy --only functions:jogoIniciar,functions:jogoPontuar,functions:jogoRanking --project "$PROJETO"
firebase deploy --only functions:jogoPedirCidade,functions:jogoLimpar,functions:jogoApagarJogador --project "$PROJETO"

echo ">> 3/4 Conferindo o ranking público..."
curl -s "https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/jogoRanking?cidade=cotia" | head -c 400; echo

echo ">> 4/4 Agora publique o site:"
echo "   cd /Users/leonardoalves/Documents/carbon_site && ./publicar.sh site"
