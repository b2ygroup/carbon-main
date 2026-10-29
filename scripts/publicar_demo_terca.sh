#!/bin/bash
# Publica TODAS as correções da demonstração de terça, em ordem, parando no primeiro erro:
#  1) testes do servidor (362+ testes)
#  2) funções: placa EVC0B27, fuso das viagens, benefícios/árvores, ranking
#  3) análise do app (flutter analyze)
#  4) app Android/web e site, e iPhone
# Uso: bash scripts/publicar_demo_terca.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/4 Testes do servidor"
(cd functions && npx jest)

echo ">> 2/4 Funções do servidor"
firebase login:use lionsolutioncorp@gmail.com || true
firebase deploy --only functions:startTrip,functions:finalizeTrip,functions:getFleetCockpit --project "$PROJETO"
echo ">> Aguardando 70s para a cota liberar..."
sleep 70
firebase deploy --only functions:saveManualTrip,functions:getCompanyImpactRanking,functions:getFleetTrips --project "$PROJETO"
echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh

echo ">> 3/4 Análise do app"
flutter analyze --no-fatal-infos

echo ">> 4/4 App (Android/web), site e iPhone"
./publicar.sh app
./publicar.sh site
./publicar.sh ios
echo ">> Tudo publicado."
