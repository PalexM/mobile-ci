#!/usr/bin/env bash
# Ajoute à l'image Android publique les outils qui lui manquent, en versions figées.
# Rien n'est stocké dans Artifact Registry : tout est téléchargé pendant le build.
# Usage (avec « source » pour garder le PATH) :
#   source .mobile-ci/ci/tools.sh --node 24.11.1 --gradle 8.14.3 --python
set -euo pipefail

TOOLS=${TOOLS_DIR:-/workspace/.tools}
mkdir -p "$TOOLS"

need_apt=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --node)
      v=$2; shift 2
      if [[ ! -x "$TOOLS/node-v$v/bin/node" ]]; then
        curl -fsSL "https://nodejs.org/dist/v$v/node-v$v-linux-x64.tar.xz" -o "$TOOLS/node.tar.xz"
        mkdir -p "$TOOLS/node-v$v" && tar -xJf "$TOOLS/node.tar.xz" -C "$TOOLS/node-v$v" --strip-components=1
        rm -f "$TOOLS/node.tar.xz"
      fi
      export PATH="$TOOLS/node-v$v/bin:$PATH" ;;
    --gradle)
      v=$2; shift 2
      if [[ ! -x "$TOOLS/gradle-$v/bin/gradle" ]]; then
        command -v unzip >/dev/null || need_apt+=(unzip)
        if [[ ${#need_apt[@]} -gt 0 ]]; then apt-get update -qq && apt-get install -y -qq "${need_apt[@]}" >/dev/null; need_apt=(); fi
        curl -fsSL "https://services.gradle.org/distributions/gradle-$v-bin.zip" -o "$TOOLS/gradle.zip"
        unzip -q "$TOOLS/gradle.zip" -d "$TOOLS" && rm -f "$TOOLS/gradle.zip"
      fi
      export PATH="$TOOLS/gradle-$v/bin:$PATH" ;;
    --python)
      shift
      command -v python3 >/dev/null || need_apt+=(python3)
      command -v zip >/dev/null || need_apt+=(zip)
      command -v unzip >/dev/null || need_apt+=(unzip) ;;
    *) echo "Option inconnue : $1" >&2; exit 1 ;;
  esac
done
if [[ ${#need_apt[@]} -gt 0 ]]; then
  apt-get update -qq && apt-get install -y -qq "${need_apt[@]}" >/dev/null
fi
export ANDROID_HOME=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
