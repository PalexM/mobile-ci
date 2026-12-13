#!/usr/bin/env bash
# Checklist B automatisée, pour UNE app : secrets dans Secret Manager + 3 déclencheurs.
# À lancer dans Cloud Shell, après 01-setup-project.sh. Aucun secret n'est affiché :
# les mots de passe sont lus dans un fichier .properties ou tapés à l'invite (masqués).
#
#   bash scripts/gcloud/02-setup-app.sh --app INTEGRAME --repo integrame \
#        --keystore chemin/cle.p12 [--alias rost-upload] [--properties android/signing.properties | --password-file mdp.txt] \
#        [--firebase-app-id 1:123:android:abc | --google-services chemin/google-services.json --package fr.x.y] \
#        [--dev-branch develop] [--prod-branch main] [--extra NOM_SECRET ...] [--extra-file NOM=fichier ...] \
#        [--ignored-files '**/*.md,docs/**'] [--secrets-only | --triggers-only]
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env
P=(--project "$PROJECT_ID")

app="" repo="" keystore="" alias="" props="" pwfile="" fid="" gsj="" pkg="" dev=develop prod=main
ignored='**/*.md,docs/**,.github/**,LICENSE'
extras=() extra_files=() do_secrets=1 do_triggers=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) app=$2; shift 2 ;;
    --repo) repo=$2; shift 2 ;;
    --keystore) keystore=$2; shift 2 ;;
    --alias) alias=$2; shift 2 ;;
    --properties) props=$2; shift 2 ;;
    --password-file) pwfile=$2; shift 2 ;;
    --firebase-app-id) fid=$2; shift 2 ;;
    --google-services) gsj=$2; shift 2 ;;
    --package) pkg=$2; shift 2 ;;
    --dev-branch) dev=$2; shift 2 ;;
    --prod-branch) prod=$2; shift 2 ;;
    --extra) extras+=("$2"); shift 2 ;;
    --extra-file) extra_files+=("$2"); shift 2 ;;
    --ignored-files) ignored=$2; shift 2 ;;
    --secrets-only) do_triggers=0; shift ;;
    --triggers-only) do_secrets=0; shift ;;
    *) echo "Option inconnue : $1" >&2; exit 1 ;;
  esac
done
[[ "$app" =~ ^[A-Z][A-Z0-9_]*$ ]] || { echo "--app : préfixe en MAJUSCULES (ex. INTEGRAME)" >&2; exit 1; }
[[ -n "$repo" ]] || { echo "--repo : nom du dépôt GitHub (ex. integrame)" >&2; exit 1; }

say() { printf '\n▶ %s\n' "$*"; }
prop() { [[ -n "$props" ]] && sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$props" | tail -n 1 | tr -d '\r' || true; }
ask() { local v; read -r -s -p "  $1 : " v; echo >&2; printf '%s' "$v"; }

# Crée le secret (ou ajoute une version) à partir de l'entrée standard, puis
# autorise SEULEMENT le compte des builds à le lire.
put_secret() {
  local name=$1
  if gcloud secrets describe "$name" "${P[@]}" >/dev/null 2>&1; then
    gcloud secrets versions add "$name" "${P[@]}" --data-file=- >/dev/null
  else
    gcloud secrets create "$name" "${P[@]}" --replication-policy=automatic --data-file=- >/dev/null
  fi
  gcloud secrets add-iam-policy-binding "$name" "${P[@]}" \
    --member="serviceAccount:$BUILDER_SA" --role=roles/secretmanager.secretAccessor >/dev/null
  echo "  ✓ $name"
}

if [[ $do_secrets -eq 1 ]]; then
  say "Secrets de $app"
  [[ -f "$keystore" ]] || { echo "--keystore : fichier de la clé d'importation introuvable" >&2; exit 1; }
  store_pw=$(prop storePassword)
  [[ -n "$store_pw" || -z "$pwfile" ]] || store_pw=$(head -n 1 "$pwfile" | tr -d '\r\n')
  [[ -n "$store_pw" ]] || store_pw=$(ask "Mot de passe du keystore")
  [[ -n "$pwfile" && -z "$(prop keyPassword)" ]] && key_pw_default=$store_pw || key_pw_default=""
  key_pw=$(prop keyPassword); key_pw=${key_pw:-$key_pw_default}
  [[ -n "$key_pw" ]] || key_pw=$(ask "Mot de passe de la clé (Entrée = même que le keystore)")
  [[ -n "$key_pw" ]] || key_pw=$store_pw
  alias=${alias:-$(prop keyAlias)}
  [[ -n "$alias" ]] || { read -r -p "  Alias de la clé : " alias; }
  # Contrôle AVANT tout envoi : le mot de passe ouvre le keystore et l'alias existe.
  if command -v keytool >/dev/null; then
    STORE_PW=$store_pw keytool -list -keystore "$keystore" -alias "$alias" -storepass:env STORE_PW >/dev/null 2>&1 ||
      { echo "  ✗ Le keystore refuse ce mot de passe ou cet alias : rien n'a été enregistré." >&2; exit 1; }
  fi
  base64 -w0 "$keystore" | put_secret "${app}_KEYSTORE_BASE64"
  printf '%s' "$store_pw" | put_secret "${app}_KEYSTORE_PASSWORD"
  printf '%s' "$key_pw"   | put_secret "${app}_KEY_PASSWORD"
  printf '%s' "$alias"    | put_secret "${app}_KEY_ALIAS"
  unset store_pw key_pw

  if [[ -z "$fid" && -n "$gsj" ]]; then
    fid=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(next(c["client_info"]["mobilesdk_app_id"] for c in d["client"] if c["client_info"]["android_client_info"]["package_name"]==sys.argv[2]))' "$gsj" "$pkg")
  fi
  [[ -n "$fid" ]] || read -r -p "  Firebase App ID (Paramètres du projet → Vos applications) : " fid
  [[ "$fid" =~ ^1:[0-9]+:android:[0-9a-f]+$ ]] || { echo "  ✗ Firebase App ID invalide : $fid" >&2; exit 1; }
  printf '%s' "$fid" | put_secret "${app}_FIREBASE_APP_ID"

  for name in "${extras[@]}"; do ask "$name" | put_secret "$name"; done
  for pair in "${extra_files[@]}"; do put_secret "${pair%%=*}" < "${pair#*=}"; done
fi

if [[ $do_triggers -eq 1 ]]; then
  say "Lien du dépôt $GITHUB_OWNER/$repo"
  res="projects/$PROJECT_ID/locations/$REGION/connections/$CONNECTION/repositories/$repo"
  gcloud builds repositories describe "$repo" --connection="$CONNECTION" --region="$REGION" "${P[@]}" >/dev/null 2>&1 ||
    gcloud builds repositories create "$repo" --remote-uri="https://github.com/$GITHUB_OWNER/$repo.git" \
      --connection="$CONNECTION" --region="$REGION" "${P[@]}" >/dev/null
  base=$(echo "$repo" | tr '[:upper:]_.' '[:lower:]--')
  sa="projects/$PROJECT_ID/serviceAccounts/$BUILDER_SA"
  common=(--region="$REGION" "${P[@]}" --repository="$res" --service-account="$sa")

  make_trigger() { # nom, puis options
    local name=$1; shift
    if gcloud builds triggers describe "$name" --region="$REGION" "${P[@]}" >/dev/null 2>&1; then
      echo "  = $name existe déjà (supprimer-le dans la console pour le recréer)"
    else
      gcloud builds triggers create github --name="$name" "${common[@]}" "$@" >/dev/null && echo "  ✓ $name"
    fi
  }
  say "Déclencheurs"
  make_trigger "$base-testers" --branch-pattern="^${dev}\$" --build-config=cloudbuild.yaml \
    --substitutions=_LANE=testers --ignored-files="$ignored" \
    --description="Push sur $dev : tests, APK signé, Firebase App Distribution"
  make_trigger "$base-internal" --branch-pattern="^${prod}\$" --build-config=cloudbuild.yaml \
    --substitutions=_LANE=internal --ignored-files="$ignored" \
    --description="Push / merge sur $prod : AAB signé, piste interne Google Play"
  make_trigger "$base-production" --tag-pattern='^v.*$' --build-config=cloudbuild.promote.yaml \
    --description="Tag v* : promotion du build interne en production (10 %)"
fi
say "Terminé pour $app."
