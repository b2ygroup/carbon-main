#!/bin/bash
# Publica só as funções do painel da empresa (saldo "a compensar" e lista de viagens)
# e libera a invocação pública. Uso: bash scripts/publicar_painel.sh
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"
for f in getFleetCockpit getFleetTrips; do
  ok=0
  for tentativa in 1 2 3; do
    echo ">> Publicando $f (tentativa $tentativa/3)..."
    if firebase deploy --only "functions:$f" --project "$PROJETO"; then ok=1; break; fi
    echo ">> Falhou (cota de CPU?). Aguardando 120s..."
    sleep 120
  done
  [ $ok -eq 0 ] && { echo "!! $f não publicou. Rode de novo em 10 minutos."; exit 1; }
  sleep 20
done
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh
echo "✔ Painel publicado. Agora: flutter analyze --no-fatal-infos && ./publicar.sh app && ./publicar.sh ios"
