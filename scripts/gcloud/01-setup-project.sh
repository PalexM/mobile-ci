#!/usr/bin/env bash
# Checklist A automatisée : à lancer UNE fois, dans Cloud Shell (console.cloud.google.com,
# icône >_ en haut à droite) ou sur un poste où « gcloud auth login » est fait.
#
#   bash scripts/gcloud/01-setup-project.sh [--create]
#
# Fait : (projet) → facturation → API → comptes de service → clé du compte
# « publisher » rangée directement dans Secret Manager → connexion GitHub → alerte budget.
# Chaque étape peut être relancée sans risque. Aucun secret n'est affiché.
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env

say() { printf '\n▶ %s\n' "$*"; }
P=(--project "$PROJECT_ID")

if [[ "${1:-}" == --create ]]; then
  say "Création du projet $PROJECT_ID"
  gcloud projects describe "$PROJECT_ID" >/dev/null 2>&1 || gcloud projects create "$PROJECT_ID" --name="Mobile CI"
fi

if [[ -n "$BILLING_ACCOUNT" ]]; then
  say "Rattachement au compte de facturation $BILLING_ACCOUNT"
  gcloud billing projects link "$PROJECT_ID" --billing-account="$BILLING_ACCOUNT" >/dev/null
else
  echo "BILLING_ACCOUNT vide : rattacher la facturation à la main (Facturation → Mes projets), puis relancer."
fi

number=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')

say "Activation des API"
gcloud services enable "${P[@]}" \
  cloudbuild.googleapis.com secretmanager.googleapis.com iam.googleapis.com \
  cloudresourcemanager.googleapis.com androidpublisher.googleapis.com \
  firebaseappdistribution.googleapis.com firebase.googleapis.com billingbudgets.googleapis.com

say "Comptes de service"
for sa in mobile-ci-builder play-publisher; do
  gcloud iam service-accounts describe "$sa@$PROJECT_ID.iam.gserviceaccount.com" "${P[@]}" >/dev/null 2>&1 ||
    gcloud iam service-accounts create "$sa" "${P[@]}" --display-name="$sa"
done
# Un compte tout juste créé met quelques secondes à être visible par IAM.
for _ in $(seq 1 12); do
  gcloud iam service-accounts describe "$BUILDER_SA" "${P[@]}" >/dev/null 2>&1 &&
    gcloud iam service-accounts describe "$PUBLISHER_SA" "${P[@]}" >/dev/null 2>&1 && break
  sleep 5
done
sleep 10
# Le compte qui exécute les builds écrit ses journaux, et rien d'autre au niveau projet.
gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:$BUILDER_SA" \
  --role=roles/logging.logWriter --condition=None >/dev/null
# Le compte « publisher » peut envoyer aux testeurs Firebase dans chaque projet Firebase.
for fp in $FIREBASE_PROJECTS; do
  gcloud projects add-iam-policy-binding "$fp" --member="serviceAccount:$PUBLISHER_SA" \
    --role=roles/firebaseappdistro.admin --condition=None >/dev/null &&
    echo "  Firebase App Distribution Admin sur $fp" ||
    echo "  ⚠ Impossible sur $fp : vérifier que tu en es propriétaire."
done

say "Clé du compte « publisher » → secret PLAY_SERVICE_ACCOUNT_JSON"
if gcloud secrets describe PLAY_SERVICE_ACCOUNT_JSON "${P[@]}" >/dev/null 2>&1; then
  echo "  Le secret existe déjà : rien à faire."
else
  # La clé passe directement de gcloud à Secret Manager : elle n'est jamais écrite sur disque.
  if ! gcloud iam service-accounts keys create /dev/stdout --iam-account="$PUBLISHER_SA" "${P[@]}" 2>/tmp/key-error.txt |
       gcloud secrets create PLAY_SERVICE_ACCOUNT_JSON "${P[@]}" --replication-policy=automatic --data-file=- >/dev/null; then
    gcloud secrets delete PLAY_SERVICE_ACCOUNT_JSON "${P[@]}" --quiet >/dev/null 2>&1 || true
    if grep -q -i 'constraint' /tmp/key-error.txt; then
      cat <<EOF
  ⚠ Une règle de l'organisation interdit les clés de compte de service.
    Lever la règle pour CE projet seulement (rôle « Administrateur des règles d'administration » requis) :
      gcloud org-policies reset iam.managed.disableServiceAccountKeyCreation --project=$PROJECT_ID
      gcloud org-policies reset iam.disableServiceAccountKeyCreation --project=$PROJECT_ID
    puis relancer ce script. (Détails dans CI-SETUP.md, checklist A.)
EOF
    else
      cat /tmp/key-error.txt
    fi
    rm -f /tmp/key-error.txt; exit 1
  fi
  rm -f /tmp/key-error.txt
fi
gcloud secrets add-iam-policy-binding PLAY_SERVICE_ACCOUNT_JSON "${P[@]}" \
  --member="serviceAccount:$BUILDER_SA" --role=roles/secretmanager.secretAccessor >/dev/null

say "Connexion Cloud Build ↔ GitHub ($CONNECTION, $REGION)"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:service-$number@gcp-sa-cloudbuild.iam.gserviceaccount.com" \
  --role=roles/secretmanager.admin --condition=None >/dev/null
if gcloud builds connections describe "$CONNECTION" --region="$REGION" "${P[@]}" >/dev/null 2>&1; then
  gcloud builds connections describe "$CONNECTION" --region="$REGION" "${P[@]}" --format='value(installationState.stage,installationState.actionUri)'
else
  gcloud builds connections create github "$CONNECTION" --region="$REGION" "${P[@]}"
  echo "  → Ouvre le lien affiché ci-dessus, autorise « Google Cloud Build » sur GitHub,"
  echo "    installe l'app sur les dépôts integrame, la-cour-vivante et mobile-ci, puis relance ce script."
fi

if [[ -n "$BILLING_ACCOUNT" ]]; then
  say "Alerte de budget à $BUDGET_AMOUNT"
  if gcloud billing budgets list --billing-account="$BILLING_ACCOUNT" --format='value(displayName)' | grep -qx "mobile-ci"; then
    echo "  Déjà en place."
  else
    gcloud billing budgets create --billing-account="$BILLING_ACCOUNT" --display-name="mobile-ci" \
      --budget-amount="$BUDGET_AMOUNT" --filter-projects="projects/$number" \
      --threshold-rule=percent=0.01 --threshold-rule=percent=0.5 --threshold-rule=percent=1.0 >/dev/null
    echo "  Courriel dès le premier centime dépensé, puis à 50 % et 100 % de $BUDGET_AMOUNT."
  fi
fi

say "Terminé. Reste à inviter $PUBLISHER_SA dans la Play Console (voir CI-SETUP.md, A5)."
