#!/bin/bash
# Publica o módulo "Carbono e incentivos": regras do Firestore + 5 funções + liberação pública.
# Uso: bash scripts/publicar_incentivos.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/3 Regras do Firestore (incentive_requests)..."
firebase deploy --only firestore:rules --project "$PROJETO"

echo ">> 2/3 Funções (em dois lotes para não estourar a cota)..."
firebase deploy --only functions:getIncentiveHub,functions:saveIncentiveProfile,functions:getIncentiveDossier --project "$PROJETO"
firebase deploy --only functions:requestIncentiveSupport,functions:adminUpdateIncentiveRequest --project "$PROJETO"

echo ">> 3/3 Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
echo ">> Pronto. Agora: ./publicar.sh app  e  ./publicar.sh ios"
