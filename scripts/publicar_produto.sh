#!/bin/bash
# Publica o módulo "Pegada do Produto": 11 funções (10 callables + verifyDeclaration pública) + liberação.
# Uso: bash scripts/publicar_produto.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/3 Funções (em dois lotes para não estourar a cota)..."
firebase deploy --only functions:getProductHub,functions:saveProductFootprint,functions:importNfeXml,functions:voidInvoice --project "$PROJETO"
firebase deploy --only functions:createDeclaration,functions:revokeDeclaration,functions:saveMaterialFactor,functions:verifyDeclaration --project "$PROJETO"
firebase deploy --only functions:registerVerification,functions:revokeVerification,functions:exportPactFootprint --project "$PROJETO"
firebase deploy --only functions:createDriver,functions:resetDriverPassword,functions:getRouteDistance,functions:reverseGeocodeCity --project "$PROJETO"

echo ">> 2/3 Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh

echo ">> 3/3 Teste rápido da verificação pública (deve responder 404 'Código não encontrado')..."
curl -s "https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/verifyDeclaration?code=B2Y-AAAA-AAAA-AAAA" || true
echo
echo ">> Pronto. Agora: ./publicar.sh app  e  ./publicar.sh ios  (site: cd /Users/leonardoalves/Documents/carbon_site && ./publicar.sh site)"
