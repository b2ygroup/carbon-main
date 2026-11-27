#!/bin/bash
# Publica compensação / Selo Verde / ranking (regra única de impacto) e libera a invocação pública.
# Uso: bash scripts/publicar_impacto.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

firebase deploy --only functions:compensateCo2WithCoins,functions:checkGreenSealEligibility,functions:getCompanyImpactRanking --project "$PROJETO"
echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
