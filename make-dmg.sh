#!/bin/bash
# Fabrique « Volum-<version>.dmg » (l'app + un raccourci Applications où la glisser),
# rangé par défaut dans le dossier « Marc APP » du Bureau. C'est ce fichier qu'on partage.
# Usage : bash make-dmg.sh [version] [depot-github] [dossier-de-sortie]
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Info.plist")}"
DEST="${3:-$HOME/Desktop/Marc APP}"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/stage"; mkdir -p "$STAGE"
bash "$ROOT/scripts/build-app.sh" "$STAGE" "$VERSION" "$2"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$DEST"
DMG="$DEST/Volum-$VERSION.dmg"
rm -f "$DMG"
echo "→ Création du .dmg…"
hdiutil create -volname "Volum" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "✅ $DMG"
open -R "$DMG" 2>/dev/null || true
