#!/bin/bash
# Publica a exclusão de conta (função deleteMyAccount). O app (botão em Conta) vai no ./publicar.sh app
# e a página pública /excluir-conta/ vai no ./publicar.sh site.
# Uso: bash scripts/publicar_exclusao.sh
set -e
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"

echo ">> 1/2 Testes..."
(cd functions && npx jest --runInBand test/account_deletion.test.js)

firebase login:use lionsolutioncorp@gmail.com || true

echo ">> 2/2 Função..."
firebase deploy --only functions:deleteMyAccount --project "$PROJETO"

echo ">> Pronto. Agora: ./publicar.sh app  (botão Excluir minha conta) e ./publicar.sh site (página /excluir-conta/)."
