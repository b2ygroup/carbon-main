#!/bin/bash
# Publica a atribuição de veículo (regras + 4 functions da frota) e libera a invocação pública.
# Uso: bash scripts/publicar_frota.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

firebase deploy --only firestore:rules --project "$PROJETO"
firebase deploy --only functions:assignVehicle,functions:getDriverVehicles,functions:startTrip --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:updateDriver,functions:getFleetCockpit --project "$PROJETO"
echo ">> Liberando a invocação pública das funções novas..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
