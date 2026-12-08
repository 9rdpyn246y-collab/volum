#!/bin/bash
# Construit Volum et l'installe dans /Applications (sans laisser de copie ailleurs).
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
bash "$ROOT/scripts/build-app.sh" "$WORK" "$1" "$2"
echo "→ Installation dans Applications…"
pkill -x Volum 2>/dev/null || true
rm -rf "/Applications/Volum.app"
ditto "$WORK/Volum.app" "/Applications/Volum.app"
xattr -dr com.apple.quarantine "/Applications/Volum.app" 2>/dev/null || true
touch "/Applications/Volum.app"
echo "✅ Volum est installé. Ouverture…"
open "/Applications/Volum.app"
