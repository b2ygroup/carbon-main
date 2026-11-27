#!/bin/bash
# Gera o pacote .aab da VERSÃO DA LOJA (--dart-define=STORE_BUILD=true: sem carteira, Loja B2Y, PRO, PIX e Banco)
# para a Google Play e confere o que a Console costuma recusar:
#  - chave de assinatura presente
#  - nível de API (targetSdk) do app
#  - alinhamento de 16 KB das bibliotecas nativas (exigido para apps novos)
# Uso: bash scripts/build_aab.sh
# Lembrete: cada novo envio à Play precisa de versionCode maior (número depois do "+" em version: no pubspec.yaml).
set -e
cd "$(dirname "$0")/.."

[ -f android/key.properties ] || { echo "!! Falta android/key.properties"; exit 1; }
SF=$(grep '^storeFile=' android/key.properties | cut -d= -f2-)
[ -f "$SF" ] || { echo "!! Chave de assinatura não encontrada em: $SF"; exit 1; }
echo ">> Chave de assinatura: $SF (ok)"

echo ">> Flutter:"; flutter --version | head -1
VERSAO=$(grep '^version:' pubspec.yaml | awk '{print $2}')
echo ">> Versão do app: $VERSAO"

echo ">> 1/4 Dependências e análise..."
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings

echo ">> 2/4 Gerando o pacote (.aab)..."
flutter build appbundle --release --dart-define=STORE_BUILD=true
AAB="build/app/outputs/bundle/release/app-release.aab"
[ -f "$AAB" ] || { echo "!! O .aab não foi gerado"; exit 1; }

echo ">> 3/4 Gerando o APK de conferência..."
flutter build apk --release --dart-define=STORE_BUILD=true
APK="build/app/outputs/flutter-apk/app-release.apk"

echo ">> 4/4 Conferências..."
SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
AAPT2=$(ls "$SDK_DIR"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1 || true)
ZIPALIGN=$(ls "$SDK_DIR"/build-tools/*/zipalign 2>/dev/null | sort -V | tail -1 || true)
APKANALYZER="$SDK_DIR/cmdline-tools/latest/bin/apkanalyzer"

if [ -x "$APKANALYZER" ]; then
  echo "   targetSdk do app: $("$APKANALYZER" manifest target-sdk "$APK" 2>/dev/null || echo '?')  (a Play Console diz o mínimo exigido no envio)"
elif [ -n "$AAPT2" ]; then
  echo "   $("$AAPT2" dump badging "$APK" 2>/dev/null | grep -E "^sdkVersion|^targetSdkVersion" | tr '\n' ' ')"
else
  echo "   (sem apkanalyzer/aapt2: a Play Console mostrará o nível de API no envio)"
fi

if [ -n "$ZIPALIGN" ]; then
  if "$ZIPALIGN" -c -P 16 -v 4 "$APK" >/tmp/zipalign16.txt 2>&1; then
    echo "   16 KB: OK (bibliotecas nativas alinhadas)"
  else
    echo "   !! 16 KB: há biblioteca nativa sem alinhamento de 16 KB. A Play recusa apps novos assim."
    grep -i "lib/.*\.so" /tmp/zipalign16.txt | grep -i "fail\|not" | head -8 || true
    echo "   Mande esta saída para o Claude ajustar as versões das bibliotecas."
  fi
else
  echo "   (zipalign não encontrado: instale Android SDK Build-Tools 35 ou mais novo para conferir os 16 KB)"
fi

DEST="$HOME/Desktop/b2y-carbon-playstore-${VERSAO//+/-}.aab"
cp "$AAB" "$DEST"
echo ">> Pronto: $DEST ($(du -h "$DEST" | awk '{print $1}'))"
echo ">> Envie este arquivo na Play Console (Teste interno primeiro)."
