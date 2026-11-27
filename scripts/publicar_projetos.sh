#!/bin/bash
# Publica a jornada Projetos de carbono:
#  - funções do servidor (criar projeto, itens, pedidos, documentos, etapas, plano, pasta de entrega)
#  - segmento "project" em getUserSegments/setUserSegments
#  - regras do Firestore e do Storage (pasta carbon_project_docs)
# O app (telas novas) vai no ./publicar.sh app.
# Uso: bash scripts/publicar_projetos.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/3 Testes (projetos e segmentos)..."
(cd functions && npx jest --runInBand test/carbon_projects.test.js test/segments.test.js)

firebase login:use lionsolutioncorp@gmail.com || true

FN="functions:createCarbonProject,functions:updateProjectInfo,functions:setProjectStatus,functions:updateProjectItem,functions:requestProjectDocuments,functions:registerProjectDocument,functions:removeProjectDocument,functions:advanceProjectStage,functions:requestProjectPlan,functions:activateProjectPlan,functions:getProjectPackage,functions:getUserSegments,functions:setUserSegments"

echo ">> 2/3 Funções..."
firebase deploy --only "$FN" --project "$PROJETO"

echo ">> 3/3 Regras do Firestore e do Storage..."
firebase deploy --only firestore:rules,storage --project "$PROJETO"

echo ">> Pronto. Agora publique o app: ./publicar.sh app"
echo ">> Para ativar a assinatura de um projeto depois do pagamento: função activateProjectPlan (somente admin)."
