#!/bin/bash
# Publica as entregas para empresas e indústrias, em ordem, parando no primeiro erro:
#  1) testes do servidor
#  2) regras do Firestore e do Storage (equipe lê e anexa documentos)
#  3) funções em lotes de 2 (a cota de CPU do Cloud Run na região não aguenta mais que isso): inventário, importação, fatores, Stripe, P2P
#  4) análise do app
#  5) app (Android/web), site e iPhone
# Uso: bash scripts/publicar_empresas.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/5 Testes do servidor"
(cd functions && npx jest)

echo ">> 2/5 Regras do Firestore e do Storage"
firebase login:use lionsolutioncorp@gmail.com || true
firebase deploy --only firestore:rules,storage --project "$PROJETO"

echo ">> 3/5 Funções do servidor (em lotes)"
firebase deploy --only functions:saveEmissionDeclaration,functions:deleteEmissionDeclaration,functions:registerAuditDocument,functions:removeAuditDocument,functions:runInventoryValidation --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:getInventoryDossier,functions:submitInventoryForVerification,functions:getAuditTrail,functions:importEmissionDeclarations,functions:getInventoryReferences --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:createStripeProductCheckout,functions:stripeWebhook,functions:adminExpireStaleP2PPurchases,functions:expireStaleP2PPurchases --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:inviteCompanyMember,functions:acceptCompanyInvite --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:listCompanyTeam,functions:updateCompanyMember --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:removeCompanyMember,functions:revokeCompanyInvite --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:getMyCompanyAccess,functions:createCompanyRole --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:updateCompanyRole,functions:deleteCompanyRole --project "$PROJETO"
echo ">> Aguardando 90s para a cota liberar..."
sleep 90
firebase deploy --only functions:adminManageCertifiedOffset,functions:verifyRetirementCertificate --project "$PROJETO"
echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh

echo ">> 4/5 Análise do app"
flutter analyze --no-fatal-infos

echo ">> 5/5 App (Android/web), site e iPhone"
./publicar.sh app
./publicar.sh site
./publicar.sh ios
echo ">> Tudo publicado."
echo ">> Falta no Stripe (painel): no webhook, incluir o evento checkout.session.async_payment_succeeded."
echo ">> Para destravar o pedido P2P parado hoje: node scripts/destravar_p2p.js --horas=0 --aplicar"
