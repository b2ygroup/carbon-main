#!/bin/bash
# Publica a API para bancos (Extrato de Carbono): partnerApi + 3 callables de administração + os segmentos do app (jornada Banco).
# Uso: bash scripts/publicar_banco.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/4 Testes..."
(cd functions && npx jest --runInBand test/spend_footprint.test.js test/partner_api.test.js test/open_finance.test.js test/segments.test.js)

firebase login:use lionsolutioncorp@gmail.com || true
echo ">> 2/4 Regras do Firestore (coleções partner_* só do servidor)..."
firebase deploy --only firestore:rules --project "$PROJETO"

echo ">> 3/4 Funções..."
firebase deploy --only functions:partnerApi,functions:adminCreatePartnerKey,functions:adminRevokePartnerKey,functions:adminFulfillPartnerOffset,functions:getUserSegments,functions:setUserSegments --project "$PROJETO"

echo ">> 4/4 Liberando a invocação pública da API (a segurança é a chave de API no código)..."
gcloud config set account lionsolutioncorp@gmail.com
gcloud run services add-iam-policy-binding partnerapi --region=southamerica-east1 --member=allUsers --role=roles/run.invoker --project "$PROJETO"

echo ">> Teste: deve responder 401 (sem chave)"
curl -s -o /dev/null -w "%{http_code}\n" "https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/partnerApi/v1/methodology"

echo ">> Teste da demonstração pública (sem chave): deve responder 200 e total 50"
curl -s -X POST "https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/partnerApi/v1/demo/statements" -H "Content-Type: application/json" -d '{"transactions":[{"id":"t1","amountCents":10000,"channel":"card_debit","mcc":5541}]}' -w "\nHTTP %{http_code}\n" | tail -c 300
