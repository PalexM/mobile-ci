#!/usr/bin/env bash
# Prépare un build : numéro de version, identifiant du commit et notes de version.
# Écrit dans $CI_DIR (par défaut /workspace/.ci) :
#   version.env        CI_VERSION_CODE, CI_VERSION_SUFFIX, CI_SHORT_SHA, CI_LANE
#   release-notes.txt  derniers messages de commit (pour Firebase et Google Play)
# Usage : LANE=testers|internal bash .mobile-ci/ci/prepare.sh
set -euo pipefail

CI_DIR=${CI_DIR:-/workspace/.ci}
mkdir -p "$CI_DIR"

lane=${LANE:-testers}
case "$lane" in testers|internal) ;; *) echo "LANE inconnue : $lane (testers ou internal)" >&2; exit 1 ;; esac

# versionCode : secondes écoulées depuis le 1er janvier 2020 (UTC).
# Toujours croissant, jamais deux fois le même, et sous la limite Google Play
# (2 100 000 000) jusqu'en 2086. Le même numéro sert à toute la durée du build.
code=$(( $(date -u +%s) - 1577836800 ))

sha=${SHORT_SHA:-}
if [[ -z "$sha" ]]; then sha=$(git rev-parse --short=7 HEAD 2>/dev/null || echo local); fi

# Les builds testeurs portent un suffixe visible dans l'app : 1.2.0-dev.abc1234
suffix=""
if [[ "$lane" == testers ]]; then suffix="-dev.${sha}"; fi

cat > "$CI_DIR/version.env" <<EOF
CI_VERSION_CODE=$code
CI_VERSION_SUFFIX=$suffix
CI_SHORT_SHA=$sha
CI_LANE=$lane
EOF

# Notes de version : Cloud Build ne récupère que le dernier commit. On essaie
# d'en lire un peu plus ; sans accès, on garde au moins le dernier message.
git fetch --quiet --deepen=30 origin >/dev/null 2>&1 || true
notes=$(git log -n 15 --no-merges --pretty='• %s' 2>/dev/null || true)
if [[ -z "$notes" ]]; then notes="Build ${sha}"; fi
printf '%s\n' "$notes" > "$CI_DIR/release-notes.txt"

echo "Version ${code}${suffix:+ (${suffix#-})} · commit ${sha} · piste ${lane}"
