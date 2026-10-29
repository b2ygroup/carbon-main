#!/bin/bash
# Publica tudo o que está pendente no servidor, em lotes (a cota do Google limita funções novas por minuto):
#  - índices do Firestore (corrige "The query requires an index") e regras
#  - Trade P2P (cancelar oferta, desistir da compra, confirmar/rejeitar)
#  - aprovação de viagens da frota (reviewTrip, reviewTripsBulk e as que mudaram)
#  - criação de motorista, reenvio de senha, distância/cidade
# Uso: bash scripts/publicar_pendentes.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/6 Índices e regras do Firestore..."
firebase deploy --only firestore:rules,firestore:indexes --project "$PROJETO"

echo ">> 2/6 Trade P2P..."
firebase deploy --only functions:createSellOrder,functions:cancelSellOrder,functions:requestP2PPurchase,functions:cancelP2PPurchase,functions:adminConfirmP2PPurchase,functions:adminRejectP2PPurchase --project "$PROJETO"
echo ">> Aguardando 60s para a cota liberar..."; sleep 60

echo ">> 3/6 Frota: aprovação de viagens..."
firebase deploy --only functions:reviewTrip,functions:reviewTripsBulk,functions:saveManualTrip,functions:finalizeTrip,functions:getFleetCockpit,functions:getFleetTrips --project "$PROJETO"
echo ">> Aguardando 60s para a cota liberar..."; sleep 60

echo ">> 4/6 Impacto, ranking e incentivos (só contam viagem aprovada)..."
firebase deploy --only functions:compensateCo2WithCoins,functions:checkGreenSealEligibility,functions:getCompanyImpactRanking,functions:getIncentiveHub,functions:getIncentiveDossier,functions:getEngagementFeed,functions:publicEngagement --project "$PROJETO"
echo ">> Aguardando 60s para a cota liberar..."; sleep 60

echo ">> 5/6 Motoristas e mapas..."
firebase deploy --only functions:createDriver,functions:resetDriverPassword,functions:getRouteDistance,functions:reverseGeocodeCity,functions:startTrip --project "$PROJETO"

echo ">> 6/6 Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh

echo ">> Pronto. Os índices novos levam alguns minutos para ficar 'Ativos' (Console > Firestore > Índices)."
echo ">> Agora: ./publicar.sh app  e  ./publicar.sh ios"
