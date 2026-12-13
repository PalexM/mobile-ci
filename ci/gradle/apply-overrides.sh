#!/usr/bin/env bash
# Ajoute ci-overrides.gradle à la fin du build.gradle(.kts) du module app, dans
# l'espace de travail du build seulement (rien n'est commité).
# Usage : bash .mobile-ci/ci/gradle/apply-overrides.sh android/app
set -euo pipefail
module=${1:?chemin du module Android, ex. android/app}
overrides="$(cd "$(dirname "$0")" && pwd)/ci-overrides.gradle"
if [[ -f "$module/build.gradle.kts" ]]; then
  printf '\napply(from = "%s")\n' "$overrides" >> "$module/build.gradle.kts"
elif [[ -f "$module/build.gradle" ]]; then
  printf '\napply from: "%s"\n' "$overrides" >> "$module/build.gradle"
else
  echo "Aucun build.gradle dans $module" >&2; exit 1
fi
