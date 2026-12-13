#!/usr/bin/env bash
# Secrets du Solitaire à partir du coffre chiffré du dépôt la-cour-vivante (mobile/coffre).
# À lancer dans Cloud Shell. La clé de récupération du coffre est tapée par le propriétaire
# à l'invite (masquée) ou lue dans un fichier qu'il a importé. Rien n'est affiché, et tous
# les fichiers déchiffrés sont effacés à la fin.
#
#   bash scripts/gcloud/setup-solitaire.sh [fichier-de-la-cle-de-recuperation]
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env
P=(--project "$PROJECT_ID")
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "▶ Archive chiffrée (dépôt la-cour-vivante, via la connexion GitHub de Cloud Build)"
token_version=$(gcloud builds connections describe "$CONNECTION" --region="$REGION" "${P[@]}" \
  --format='value(githubConfig.authorizerCredential.oauthTokenSecretVersion)')
secret=$(sed -E 's#.*/secrets/([^/]+)/versions/.*#\1#' <<<"$token_version")
location=$(sed -nE 's#.*/locations/([^/]+)/secrets/.*#\1#p' <<<"$token_version")
access=(gcloud secrets versions access "${token_version##*/}" --secret="$secret" "${P[@]}")
if [[ -n "$location" ]]; then
  access=(env "CLOUDSDK_API_ENDPOINT_OVERRIDES_SECRETMANAGER=https://secretmanager.$location.rep.googleapis.com/"
          "${access[@]}" --location="$location")
fi
git clone -q --depth 1 --filter=blob:none --no-checkout \
  "https://git:$("${access[@]}")@github.com/$GITHUB_OWNER/la-cour-vivante.git" "$work/repo"
git -C "$work/repo" checkout -q HEAD -- mobile/coffre
archive=$(find "$work/repo/mobile/coffre" -name '*.zip.gpg' | head -n 1)
[[ -n "$archive" ]] || { echo "Archive chiffrée introuvable dans mobile/coffre" >&2; exit 1; }

echo "▶ Ouverture du coffre"
if [[ -n "${1:-}" ]]; then
  cp "$1" "$work/recovery"
else
  read -r -s -p "  Clé de récupération du coffre (rien ne s'affiche pendant la frappe) : " recovery; echo
  printf '%s' "$recovery" > "$work/recovery"; unset recovery
fi
gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-file "$work/recovery" \
  --output "$work/solitaire.zip" --decrypt "$archive"
rm -f "$work/recovery"
unzip -q "$work/solitaire.zip" -d "$work/s"
cmp -s "$work/s/import-play/solitaire-upload.pem" "$work/repo/mobile/coffre/solitaire-upload.pem" ||
  { echo "  ✗ Le certificat de l'archive ne correspond pas à mobile/coffre/solitaire-upload.pem" >&2; exit 1; }
echo "  Fichiers de l'archive (noms seulement) :"; (cd "$work/s" && find . -type f | sort | sed 's/^/    /')

# Clé de démo : le seul autre keystore de l'archive (mot de passe « android », imposé par build-admob.sh).
demo=$(find "$work/s" -type f \( -name '*.keystore' -o -name '*.jks' -o -name '*.p12' \) ! -path '*/import-play/*' | head -n 1)
[[ -n "$demo" ]] || { echo "  ✗ Clé de démo introuvable dans l'archive" >&2; exit 1; }
base64 -w0 "$demo" > "$work/demo.b64"

# Paramètres éditeur publics (AdMob, RevenueCat) lus dans les fichiers texte de l'archive.
python3 - "$work/s" "$work" <<'PY'
import pathlib, re, sys
root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
wanted = {"SOLITAIRE_ADMOB_APP_ID": "COUR_ADMOB_APP_ID", "SOLITAIRE_ADMOB_REWARDED_ID": "COUR_ADMOB_REWARDED_ID",
          "SOLITAIRE_ADMOB_INTERSTITIAL_ID": "COUR_ADMOB_INTERSTITIAL_ID", "SOLITAIRE_REVENUECAT_KEY": "COUR_REVENUECAT_ANDROID_KEY"}
texts = []
for f in root.rglob("*"):
    if f.is_file() and f.stat().st_size < 200_000:
        try: texts.append(f.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, OSError): pass
for secret, var in wanted.items():
    for t in texts:
        m = re.search(var + r"""["']?\s*[:=]\s*["']?([^"'\s,}]+)""", t)
        if m:
            (out / secret).write_text(m.group(1)); break
PY

args=(--keystore "$work/s/import-play/solitaire-upload.p12" --alias solitaire-upload
      --password-file "$work/s/import-play/mot-de-passe.txt"
      --firebase-app-id 1:890985269074:android:8d596e42ea6fa1455d5c8b
      --extra-file "SOLITAIRE_DEMO_KEYSTORE_BASE64=$work/demo.b64")
for name in SOLITAIRE_ADMOB_APP_ID SOLITAIRE_ADMOB_REWARDED_ID SOLITAIRE_ADMOB_INTERSTITIAL_ID SOLITAIRE_REVENUECAT_KEY; do
  if [[ -s "$work/$name" ]]; then args+=(--extra-file "$name=$work/$name"); else args+=(--extra "$name"); fi
done
bash ./02-setup-app.sh --app SOLITAIRE --repo la-cour-vivante --secrets-only "${args[@]}"
echo "▶ Terminé : fichiers déchiffrés effacés."
