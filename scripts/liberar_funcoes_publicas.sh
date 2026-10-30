#!/bin/bash
# Libera a invocação pública (allUsers) das Cloud Functions "callable" no Cloud Run.
# Por que: funções que falharam na criação (cota) e depois foram só "atualizadas" ficam SEM essa permissão;
# o Cloud Run então devolve 401 e o app mostra "UNAUTHENTICATED". A segurança continua no código
# (cada função confere request.auth e o papel do usuário).
# Uso: bash scripts/liberar_funcoes_publicas.sh

PROJETO="b2y-carbon-app"

echo ">> Conta do gcloud em uso:"
gcloud auth list --filter=status:ACTIVE --format="value(account)"

FUNCOES=(
  "southamerica-east1:addForestAreaUpdatePhoto"
  "southamerica-east1:adminAdjustWalletBalance"
  "southamerica-east1:adminCancelSellOrder"
  "southamerica-east1:adminConfirmP2PPurchase"
  "southamerica-east1:adminListConstructionClaims"
  "southamerica-east1:adminManageCertifiedOffset"
  "southamerica-east1:adminRejectP2PPurchase"
  "southamerica-east1:adminReviewConstructionClaim"
  "southamerica-east1:assignVehicle"
  "southamerica-east1:attachForestAreaDocument"
  "southamerica-east1:cancelTrip"
  "southamerica-east1:checkForestAreaSatellite"
  "southamerica-east1:checkGreenSealEligibility"
  "southamerica-east1:compensateCo2WithCoins"
  "southamerica-east1:compensateFlight"
  "southamerica-east1:confirmBulkPurchase"
  "southamerica-east1:confirmPixPurchase"
  "southamerica-east1:createConstructionSite"
  "southamerica-east1:createForestArea"
  "southamerica-east1:createSellOrder"
  "southamerica-east1:createStripeCheckout"
  "southamerica-east1:deleteEmissionDeclaration"
  "southamerica-east1:ensureFipeVehicleModel"
  "southamerica-east1:finalizeIdleSession"
  "southamerica-east1:finalizeTrip"
  "southamerica-east1:getAuditTrail"
  "southamerica-east1:getCompanyImpactRanking"
  "southamerica-east1:lookupPlate"
  "southamerica-east1:getIncentiveHub"
  "southamerica-east1:saveIncentiveProfile"
  "southamerica-east1:getIncentiveDossier"
  "southamerica-east1:requestIncentiveSupport"
  "southamerica-east1:adminUpdateIncentiveRequest"
  "southamerica-east1:getProductHub"
  "southamerica-east1:saveProductFootprint"
  "southamerica-east1:importNfeXml"
  "southamerica-east1:voidInvoice"
  "southamerica-east1:createDeclaration"
  "southamerica-east1:revokeDeclaration"
  "southamerica-east1:saveMaterialFactor"
  "southamerica-east1:registerVerification"
  "southamerica-east1:revokeVerification"
  "southamerica-east1:exportPactFootprint"
  "southamerica-east1:createDriver"
  "southamerica-east1:resetDriverPassword"
  "southamerica-east1:getRouteDistance"
  "southamerica-east1:reverseGeocodeCity"
  "southamerica-east1:reviewTrip"
  "southamerica-east1:reviewTripsBulk"
  "southamerica-east1:saveManualTrip"
  "southamerica-east1:cancelSellOrder"
  "southamerica-east1:cancelP2PPurchase"
  "southamerica-east1:verifyDeclaration"
  "southamerica-east1:getConstructionOverview"
  "southamerica-east1:getConstructionSummary"
  "southamerica-east1:getCurrentCoinPrice"
  "southamerica-east1:getDriverVehicles"
  "southamerica-east1:getEngagementFeed"
  "southamerica-east1:getFinancialSummary"
  "southamerica-east1:getFleetCockpit"
  "southamerica-east1:getFleetTrips"
  "southamerica-east1:getForestAreaHistoricalAlerts"
  "southamerica-east1:getInventoryDossier"
  "southamerica-east1:getTradePricingConfig"
  "southamerica-east1:getUserSegments"
  "southamerica-east1:importConstructionInvoice"
  "southamerica-east1:initializeWallet"
  "southamerica-east1:listMyFlights"
  "southamerica-east1:pingTrip"
  "southamerica-east1:purchaseProduct"
  "southamerica-east1:recognizeText"
  "southamerica-east1:registerAuditDocument"
  "southamerica-east1:registerConstructionCompany"
  "southamerica-east1:registerVehicle"
  "southamerica-east1:removeAuditDocument"
  "southamerica-east1:requestBulkPurchase"
  "southamerica-east1:requestCertifiedOffset"
  "southamerica-east1:requestP2PPurchase"
  "southamerica-east1:reviewRecyclingRegistration"
  "southamerica-east1:runInventoryValidation"
  "southamerica-east1:saveEmissionDeclaration"
  "southamerica-east1:setConstructionItemWeight"
  "southamerica-east1:setUserSegments"
  "southamerica-east1:startTrip"
  "southamerica-east1:submitConstructionClaim"
  "southamerica-east1:submitFlight"
  "southamerica-east1:submitInventoryForVerification"
  "southamerica-east1:updateCarbonPricing"
  "southamerica-east1:updateDriver"
  "southamerica-east1:updateTradePricingConfig"
  "southamerica-east1:verifyPlateExternal"
  "us-central1:cleanupDuplicateVehicleModels"
  "us-central1:grantAdminRole"
  "southamerica-east1:importEmissionDeclarations"
  "southamerica-east1:getInventoryReferences"
  "southamerica-east1:createStripeProductCheckout"
  "southamerica-east1:adminExpireStaleP2PPurchases"
  "southamerica-east1:inviteCompanyMember"
  "southamerica-east1:acceptCompanyInvite"
  "southamerica-east1:listCompanyTeam"
  "southamerica-east1:updateCompanyMember"
  "southamerica-east1:removeCompanyMember"
  "southamerica-east1:revokeCompanyInvite"
  "southamerica-east1:getMyCompanyAccess"
  "southamerica-east1:createCompanyRole"
  "southamerica-east1:updateCompanyRole"
  "southamerica-east1:deleteCompanyRole"
  "southamerica-east1:verifyRetirementCertificate"
)

OK=0; JA=0; FALTA=()
for item in "${FUNCOES[@]}"; do
  regiao="${item%%:*}"
  nome="${item##*:}"
  servico=$(echo "$nome" | tr '[:upper:]' '[:lower:]')
  if ! gcloud run services describe "$servico" --region="$regiao" --project="$PROJETO" >/dev/null 2>&1; then
    echo "!! $nome ($regiao) NAO existe no Cloud Run - precisa de deploy"
    FALTA+=("$nome")
    continue
  fi
  if gcloud run services get-iam-policy "$servico" --region="$regiao" --project="$PROJETO" --format="value(bindings.members)" 2>/dev/null | grep -q "allUsers"; then
    JA=$((JA+1))
    continue
  fi
  if gcloud run services add-iam-policy-binding "$servico" --region="$regiao" --project="$PROJETO" \
      --member="allUsers" --role="roles/run.invoker" >/dev/null 2>&1; then
    echo "OK liberada: $nome"
    OK=$((OK+1))
  else
    echo "!! falhou ao liberar: $nome"
    FALTA+=("$nome")
  fi
done

echo ""
echo "Resumo: liberadas agora=$OK | ja estavam liberadas=$JA | com problema=${#FALTA[@]}"
if [ ${#FALTA[@]} -gt 0 ]; then echo "Com problema: ${FALTA[*]}"; exit 1; fi
echo "✔ Tudo liberado. Abra o app e toque em 'Tentar de novo'."
