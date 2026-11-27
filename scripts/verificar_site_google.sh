#!/bin/zsh
# Uso: bash scripts/verificar_site_google.sh "CODIGO_DA_TAG"
# CODIGO_DA_TAG = so o valor de content="..." da meta tag do Search Console
set -e
CODE="$1"
if [ -z "$CODE" ]; then echo "Falta o codigo. Uso: bash scripts/verificar_site_google.sh CODIGO"; exit 1; fi
if ! echo "$CODE" | grep -Eq '^[A-Za-z0-9_-]{20,80}$'; then
  echo "Codigo com formato estranho. Cole so o valor de content=\"...\" (sem aspas)."; exit 1
fi
FILE="${FILE_OVERRIDE:-/Users/leonardoalves/Documents/carbon_site/public/index.html}"
if grep -q "content=\"$CODE\"" "$FILE"; then
  echo "Esta tag ja existe no index.html (so vou publicar)."
else
  cp "$FILE" "$FILE.bak_verificacao"
  CODE="$CODE" perl -0pi -e 's|<head>|<head>\n    <meta name="google-site-verification" content="$ENV{CODE}">|' "$FILE"
  echo "Tag inserida."
fi
grep -n 'google-site-verification' "$FILE"
if [ -n "$FILE_OVERRIDE" ]; then echo "(modo teste: nao publiquei)"; exit 0; fi
cd /Users/leonardoalves/Developer/carbon-main
./publicar.sh site
echo "Site publicado. Volte ao Search Console e clique em VERIFICAR."
