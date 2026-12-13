#!/usr/bin/env bash
# Décode la clé de signature reçue de Secret Manager et prépare les variables
# lues par Gradle. À utiliser avec « source » dans une étape Cloud Build :
#   source .mobile-ci/ci/keystore.sh
# Entrées (secretEnv) : CI_KEYSTORE_BASE64, CI_KEYSTORE_PASSWORD, CI_KEY_ALIAS, CI_KEY_PASSWORD
# Sortie : CI_KEYSTORE_PATH (fichier temporaire, jamais affiché ni archivé)
set -euo pipefail

: "${CI_KEYSTORE_BASE64:?secret CI_KEYSTORE_BASE64 absent}"
: "${CI_KEYSTORE_PASSWORD:?secret CI_KEYSTORE_PASSWORD absent}"
: "${CI_KEY_ALIAS:?secret CI_KEY_ALIAS absent}"
: "${CI_KEY_PASSWORD:?secret CI_KEY_PASSWORD absent}"

CI_DIR=${CI_DIR:-/workspace/.ci}
mkdir -p "$CI_DIR"
umask 077
CI_KEYSTORE_PATH="$CI_DIR/upload.keystore"
printf '%s' "$CI_KEYSTORE_BASE64" | tr -d '\r\n ' | base64 -d > "$CI_KEYSTORE_PATH"
if [[ ! -s "$CI_KEYSTORE_PATH" ]]; then echo "La clé décodée est vide : vérifier le secret *_KEYSTORE_BASE64." >&2; exit 1; fi
export CI_KEYSTORE_PATH CI_KEYSTORE_PASSWORD CI_KEY_ALIAS CI_KEY_PASSWORD
unset CI_KEYSTORE_BASE64
