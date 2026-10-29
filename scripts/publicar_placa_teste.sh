#!/bin/bash
# Publica as correções do elétrico/demonstração no servidor:
#  - placa de teste EVC0B27 (startTrip, finalizeTrip)
#  - benefícios, árvores e B2Y Coins no cockpit (getFleetCockpit)
#  - viagem gravada com isEmission (saveManualTrip) e ranking com árvores (getCompanyImpactRanking)
# Uso: bash scripts/publicar_placa_teste.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

firebase deploy --only functions:startTrip,functions:finalizeTrip,functions:getFleetCockpit --project "$PROJETO"
echo ">> Aguardando 70s para a cota liberar..."
sleep 70
firebase deploy --only functions:saveManualTrip,functions:getCompanyImpactRanking --project "$PROJETO"
echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
