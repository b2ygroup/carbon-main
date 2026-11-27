#!/bin/bash
# Gera o app iOS (.ipa) da VERSÃO DA LOJA (--dart-define=STORE_BUILD=true: sem carteira, Loja B2Y, PRO, PIX e Banco)
# para a App Store Connect.
# Uso: bash scripts/build_ipa.sh
# Antes do primeiro uso: Xcode > Settings > Accounts com a conta de desenvolvedor paga e,
# em Runner > Signing & Capabilities, o Team da conta paga com "Automatically manage signing".
# Lembrete: cada novo envio precisa de número de build maior (número depois do "+" em version: no pubspec.yaml).
set -e
cd "$(dirname "$0")/.."

echo ">> Flutter:"; flutter --version | head -1
VERSAO=$(grep '^version:' pubspec.yaml | awk '{print $2}')
echo ">> Versão do app: $VERSAO"

echo ">> 1/3 Dependências e análise..."
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
( cd ios && pod install )

echo ">> 2/3 Gerando o pacote iOS (.ipa)..."
flutter build ipa --release --dart-define=STORE_BUILD=true

IPA=$(ls build/ios/ipa/*.ipa 2>/dev/null | head -1 || true)
[ -n "$IPA" ] || { echo "!! O .ipa não foi gerado. Veja o erro acima (geralmente Team/assinatura no Xcode)."; exit 1; }

echo ">> 3/3 Copiando..."
DEST="$HOME/Desktop/b2y-carbon-appstore-${VERSAO//+/-}.ipa"
cp "$IPA" "$DEST"
echo ">> Pronto: $DEST ($(du -h "$DEST" | awk '{print $1}'))"
echo ">> Envie pelo app Transporter (Mac App Store) ou: xcrun altool --upload-app -f \"$DEST\" -t ios -u SEU_APPLE_ID -p SENHA_ESPECIFICA_DE_APP"
