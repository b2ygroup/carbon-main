#!/bin/zsh
set -e
APP=/Users/leonardoalves/Developer/carbon-main
SITE=/Users/leonardoalves/Documents/carbon_site
WHAT="$1"

publicar_servidor() {
  cd $APP
  firebase login:use lionsolutioncorp@gmail.com || true
  firebase deploy --only firestore:rules,firestore:indexes,storage,functions --project b2y-carbon-app
}

publicar_auditoria() {
  cd $APP
  firebase login:use lionsolutioncorp@gmail.com || true
  firebase deploy --only firestore:rules,firestore:indexes,storage --project b2y-carbon-app
  firebase deploy --only functions:saveEmissionDeclaration,functions:deleteEmissionDeclaration,functions:registerAuditDocument --project b2y-carbon-app
  sleep 45
  firebase deploy --only functions:removeAuditDocument,functions:runInventoryValidation,functions:getInventoryDossier --project b2y-carbon-app
  sleep 45
  firebase deploy --only functions:submitInventoryForVerification,functions:getAuditTrail --project b2y-carbon-app
}

publicar_ofertas() {
  cd $APP
  firebase login:use lionsolutioncorp@gmail.com || true
  firebase deploy --only firestore:rules,firestore:indexes,storage --project b2y-carbon-app
  firebase deploy --only functions:requestCertifiedOffset,functions:adminManageCertifiedOffset --project b2y-carbon-app
  sleep 45
  firebase deploy --only functions:getEngagementFeed,functions:publicEngagement --project b2y-carbon-app
}

publicar_app() {
  cd $APP
  flutter analyze --no-fatal-infos --no-fatal-warnings
  flutter build web --release
  firebase login:use lionsolutioncorp@gmail.com || true
  firebase deploy --only hosting --project b2y-carbon-app
  cd $SITE
  ./publish_apk.sh
}

publicar_ios() {
  cd $APP
  ID=$(flutter devices --machine | python3 -c "import json,sys; d=[x['id'] for x in json.load(sys.stdin) if x['targetPlatform']=='ios' and not x['emulator']]; print(d[0] if d else '')")
  if [ -z "$ID" ]; then
    echo "iPhone nao encontrado. Conecte o cabo, destrave o aparelho e toque em Confiar."
    exit 1
  fi
  flutter run --release -d $ID
}

publicar_site() {
  cd $SITE
  ./make_backup.sh
  firebase login:use b2ylion@gmail.com || true
  firebase deploy --only hosting --project carbonsite-8f282
}

case "$WHAT" in
  app) publicar_app ;;
  servidor) publicar_servidor ;;
  auditoria) publicar_auditoria ;;
  ofertas) publicar_ofertas ;;
  ios) publicar_ios ;;
  site) publicar_site ;;
  tudo) publicar_servidor; publicar_app; publicar_site ;;
  *) echo "Use: ./publicar.sh app | ios | servidor | auditoria | ofertas | site | tudo" ;;
esac
