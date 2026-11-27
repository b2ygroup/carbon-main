#!/bin/bash
# Publica a consulta de placa digitada (lookupPlate) + registerVehicle e libera a invocação pública.
# Uso: bash scripts/publicar_placa.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

firebase deploy --only functions:lookupPlate,functions:registerVehicle --project "$PROJETO"
echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
