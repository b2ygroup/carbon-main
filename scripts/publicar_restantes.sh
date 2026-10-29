#!/bin/bash
# Publica, UMA por vez e com novas tentativas, as funções que falharam por cota de CPU do Cloud Run
# ("Quota exceeded for total allowable CPU per project per region"), e depois libera a invocação pública.
# Uso: bash scripts/publicar_restantes.sh
cd "$(dirname "$0")/.."
PROJETO="b2y-carbon-app"
FUNCOES=(createDriver reverseGeocodeCity startTrip)
FALHARAM=()

for f in "${FUNCOES[@]}"; do
  ok=0
  for tentativa in 1 2 3; do
    echo ">> Publicando $f (tentativa $tentativa/3)..."
    if firebase deploy --only "functions:$f" --project "$PROJETO"; then ok=1; break; fi
    echo ">> Cota cheia. Aguardando 120s para as revisões antigas liberarem CPU..."
    sleep 120
  done
  if [ $ok -eq 0 ]; then FALHARAM+=("$f"); fi
  sleep 30
done

echo ">> Liberando a invocação pública..."
gcloud config set account lionsolutioncorp@gmail.com
bash scripts/liberar_funcoes_publicas.sh

if [ ${#FALHARAM[@]} -gt 0 ]; then
  echo "!! Ainda falharam: ${FALHARAM[*]} — rode este script de novo em 10 minutos."
  exit 1
fi
echo "✔ Tudo publicado. Agora: flutter analyze --no-fatal-infos && ./publicar.sh app && ./publicar.sh ios"
