#!/usr/bin/env bash
# Génère les fichiers CI d'une app à partir des modèles de mobile-ci.
#
#   bash scripts/bootstrap.sh --repo ../mon-app --app MONAPP --package fr.exemple.monapp \
#        --tech native|capacitor|expo|react-native|flutter [--label "Mon app"] [--flutter 3.35.7]
#
# Écrit dans le dépôt de l'app : cloudbuild.yaml, cloudbuild.promote.yaml,
# fastlane/Fastfile, fastlane/Appfile, et complète .gitignore. N'écrase rien
# sans --force. Affiche ensuite les modifs Gradle à faire (apps natives / Capacitor).
set -euo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
REF=$(tr -d ' \n' < "$HERE/VERSION")
repo="" app="" package="" tech="" label="" flutter="" force=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) repo=$2; shift 2 ;;
    --app) app=$2; shift 2 ;;
    --package) package=$2; shift 2 ;;
    --tech) tech=$2; shift 2 ;;
    --label) label=$2; shift 2 ;;
    --flutter) flutter=$2; shift 2 ;;
    --force) force=1; shift ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Option inconnue : $1" >&2; exit 1 ;;
  esac
done
[[ -d "$repo" ]] || { echo "--repo : dossier du dépôt de l'app introuvable" >&2; exit 1; }
[[ "$app" =~ ^[A-Z][A-Z0-9_]*$ ]] || { echo "--app : préfixe des secrets en MAJUSCULES (ex. INTEGRAME)" >&2; exit 1; }
[[ "$package" =~ ^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$ ]] || { echo "--package : identifiant Android invalide" >&2; exit 1; }
[[ -f "$HERE/templates/$tech/cloudbuild.yaml" ]] || { echo "--tech : native, capacitor, expo, react-native ou flutter" >&2; exit 1; }
if [[ "$tech" == flutter && -z "$flutter" ]]; then echo "--flutter : version Flutter figée (ex. 3.35.7)" >&2; exit 1; fi
label=${label:-$app}

render() { # modèle → destination
  local src=$1 dest=$2
  if [[ -e "$dest" && $force -eq 0 ]]; then echo "Existe déjà, ignoré : $dest (ajouter --force pour remplacer)"; return; fi
  mkdir -p "$(dirname "$dest")"
  sed -e "s|__APP__|$app|g" -e "s|__PACKAGE__|$package|g" -e "s|__MOBILE_CI_REF__|$REF|g" \
      -e "s|__APP_LABEL__|$label|g" -e "s|__FLUTTER_VERSION__|$flutter|g" "$src" > "$dest"
  echo "Écrit : $dest"
}

render "$HERE/templates/$tech/cloudbuild.yaml" "$repo/cloudbuild.yaml"
render "$HERE/templates/cloudbuild.promote.yaml" "$repo/cloudbuild.promote.yaml"
render "$HERE/templates/fastlane/Fastfile" "$repo/fastlane/Fastfile"
render "$HERE/templates/fastlane/Appfile" "$repo/fastlane/Appfile"

# .gitignore : dossiers temporaires du build, sorties Fastlane et fichiers de clés.
# Chaque motif n'est ajouté que s'il n'y figure pas déjà (les choix existants du dépôt sont gardés).
touch "$repo/.gitignore"
added=()
for pattern in /.ci/ /.mobile-ci/ /.tools/ /.bundle/ fastlane/report.xml fastlane/README.md \
               fastlane/test_output/ '*.jks' '*.keystore' '*.p12' 'service-account*.json'; do
  grep -qxF -- "$pattern" "$repo/.gitignore" || added+=("$pattern")
done
if [[ ${#added[@]} -gt 0 ]]; then
  { echo; echo "# mobile-ci : fichiers temporaires du build et de Fastlane, clés (jamais commités)"
    printf '%s\n' "${added[@]}"; } >> "$repo/.gitignore"
  echo "Complété : $repo/.gitignore (${added[*]})"
fi

cat <<EOF

Fichiers générés pour $label ($package, $tech, mobile-ci $REF).
Secrets attendus dans Secret Manager :
  ${app}_KEYSTORE_BASE64  ${app}_KEYSTORE_PASSWORD  ${app}_KEY_ALIAS
  ${app}_KEY_PASSWORD     ${app}_FIREBASE_APP_ID    PLAY_SERVICE_ACCOUNT_JSON (partagé)
EOF
case "$tech" in
  native|capacitor) echo "À faire : ajouter la lecture des variables CI_* au build.gradle de l'app (voir templates/gradle/SIGNATURE.md)." ;;
  *) echo "Rien à modifier dans Gradle : le build applique ci/gradle/ci-overrides.gradle." ;;
esac
echo "Ensuite : bash scripts/gcloud/02-setup-app.sh (secrets + 3 déclencheurs)."
