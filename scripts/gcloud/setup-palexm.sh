#!/usr/bin/env bash
# Mise en place des deux premières apps (integrame et le solitaire) dans palexm-mobile-ci.
# Relançable sans risque. Aucun secret n'est affiché.
#
#   bash scripts/gcloud/setup-palexm.sh                 identifiants Firebase + 6 déclencheurs
#   bash scripts/gcloud/setup-palexm.sh --integrame-key  + clé d'importation d'integrame (lue dans
#                                                         le dépôt via la connexion GitHub de Cloud Build,
#                                                         avec l'accord du propriétaire)
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env
P=(--project "$PROJECT_ID")

put_public() { # nom, valeur (identifiants publics uniquement)
  gcloud secrets describe "$1" "${P[@]}" >/dev/null 2>&1 ||
    printf '%s' "$2" | gcloud secrets create "$1" "${P[@]}" --replication-policy=automatic --data-file=- --format=none
  gcloud secrets add-iam-policy-binding "$1" "${P[@]}" --format=none \
    --member="serviceAccount:$BUILDER_SA" --role=roles/secretmanager.secretAccessor
  echo "  ✓ $1"
}

echo "▶ Identifiants Firebase (publics)"
put_public INTEGRAME_FIREBASE_APP_ID 1:728105515594:android:1929b702f5f082a7b684b3
put_public SOLITAIRE_FIREBASE_APP_ID 1:890985269074:android:8d596e42ea6fa1455d5c8b

bash ./02-setup-app.sh --app INTEGRAME --repo integrame --triggers-only
bash ./02-setup-app.sh --app SOLITAIRE --repo la-cour-vivante --triggers-only

if [[ "${1:-}" == --integrame-key ]]; then
  echo "▶ Clé d'importation d'integrame → Secret Manager"
  token_version=$(gcloud builds connections describe "$CONNECTION" --region="$REGION" "${P[@]}" \
    --format='value(githubConfig.authorizerCredential.oauthTokenSecretVersion)')
  # Le jeton est dans un secret régional : projects/…/locations/…/secrets/NOM/versions/N
  secret=$(sed -E 's#.*/secrets/([^/]+)/versions/.*#\1#' <<<"$token_version")
  location=$(sed -nE 's#.*/locations/([^/]+)/secrets/.*#\1#p' <<<"$token_version")
  access=(gcloud secrets versions access "${token_version##*/}" --secret="$secret" "${P[@]}")
  if [[ -n "$location" ]]; then
    # Un secret régional se lit sur le point d'accès régional de Secret Manager.
    access=(env "CLOUDSDK_API_ENDPOINT_OVERRIDES_SECRETMANAGER=https://secretmanager.$location.rep.googleapis.com/"
            "${access[@]}" --location="$location")
  fi
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  # Seuls les deux fichiers de signature sont récupérés, puis effacés à la fin.
  git clone -q --depth 1 --filter=blob:none --no-checkout \
    "https://git:$("${access[@]}")@github.com/$GITHUB_OWNER/integrame.git" "$work/integrame"
  git -C "$work/integrame" checkout -q HEAD -- .signing/rost-upload.p12 android/signing.properties
  bash ./02-setup-app.sh --app INTEGRAME --repo integrame --secrets-only \
    --keystore "$work/integrame/.signing/rost-upload.p12" \
    --properties "$work/integrame/android/signing.properties" \
    --firebase-app-id 1:728105515594:android:1929b702f5f082a7b684b3
fi
echo "▶ Terminé."
