#!/bin/bash
# Publica as Cloud Functions em lotes pequenos para não estourar as cotas do Google
# (mutações por minuto e CPU do Cloud Run na região southamerica-east1).
# Uso:  bash scripts/deploy_functions_lotes.sh
# Se algum lote falhar, o script tenta de novo no final apenas o que falhou.

PROJETO="b2y-carbon-app"
TAM_LOTE=5
PAUSA=90

FUNCOES=(
  startTrip cancelTrip getFleetCockpit getFleetTrips updateDriver finalizeTrip
  saveEmissionDeclaration deleteEmissionDeclaration registerAuditDocument removeAuditDocument
  runInventoryValidation getInventoryDossier submitInventoryForVerification getAuditTrail
  requestCertifiedOffset adminManageCertifiedOffset verifyRetirementCertificate getEngagementFeed publicEngagement
  purchaseProduct finalizeIdleSession getTradePricingConfig updateTradePricingConfig
  requestBulkPurchase confirmBulkPurchase confirmPixPurchase getFinancialSummary
  adminAdjustWalletBalance verifyPlateExternal recognizeText getCompanyImpactRanking
  registerConstructionCompany getConstructionOverview setConstructionItemWeight
  getConstructionSummary submitConstructionClaim adminReviewConstructionClaim
  getUserSegments setUserSegments submitFlight listMyFlights compensateFlight
)

FALHARAM=()

publicar_lote() {
  local lista=""
  for f in "$@"; do lista="${lista:+$lista,}functions:$f"; done
  echo ""
  echo ">>> Publicando: $*"
  if firebase deploy --only "$lista" --project "$PROJETO"; then
    return 0
  else
    return 1
  fi
}

i=0
total=${#FUNCOES[@]}
while [ $i -lt $total ]; do
  lote=("${FUNCOES[@]:$i:$TAM_LOTE}")
  if ! publicar_lote "${lote[@]}"; then
    FALHARAM+=("${lote[@]}")
  fi
  i=$((i + TAM_LOTE))
  if [ $i -lt $total ]; then
    echo ">>> Aguardando ${PAUSA}s para a cota liberar..."
    sleep $PAUSA
  fi
done

if [ ${#FALHARAM[@]} -gt 0 ]; then
  echo ""
  echo ">>> Repetindo as que falharam (${#FALHARAM[@]}): ${FALHARAM[*]}"
  sleep 120
  AINDA=()
  j=0
  n=${#FALHARAM[@]}
  while [ $j -lt $n ]; do
    lote=("${FALHARAM[@]:$j:3}")
    if ! publicar_lote "${lote[@]}"; then AINDA+=("${lote[@]}"); fi
    j=$((j + 3))
    sleep $PAUSA
  done
  if [ ${#AINDA[@]} -gt 0 ]; then
    echo ""
    echo "!!! Ainda com erro: ${AINDA[*]}"
    exit 1
  fi
fi

echo ""
echo "✔ Todas as functions publicadas."
