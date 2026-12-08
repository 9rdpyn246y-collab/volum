#!/bin/bash
# Construit « Volum.app » dans le dossier donné.
# Usage : scripts/build-app.sh <dossier-de-sortie> [version] [depot-github]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"; VERSION="$2"; REPO="$3"
NAME="Volum"; EXE="Volum"
APP="$OUT/$NAME.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Les outils de développement Apple ne sont pas installés."
  echo "Une fenêtre va s'ouvrir : cliquez sur « Installer », puis relancez la commande."
  xcode-select --install || true
  exit 1
fi

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ Compilation…"
# Binaire universel : marche sur les Mac Apple (M1…) et les Mac Intel. Ajouter les -framework utiles (WebKit…).
xcrun swiftc -O "$ROOT"/Sources/*.swift -o "$OUT/$EXE-arm64" -target arm64-apple-macos12.0 -framework Cocoa -framework SceneKit
xcrun swiftc -O "$ROOT"/Sources/*.swift -o "$OUT/$EXE-x86_64" -target x86_64-apple-macos12.0 -framework Cocoa -framework SceneKit
lipo -create "$OUT/$EXE-arm64" "$OUT/$EXE-x86_64" -output "$APP/Contents/MacOS/$EXE"
rm -f "$OUT/$EXE-arm64" "$OUT/$EXE-x86_64"

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
[ -n "$VERSION" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
[ -n "$REPO" ] && /usr/libexec/PlistBuddy -c "Set :NAUpdateRepo $REPO" "$APP/Contents/Info.plist"
# Empreinte du commit : fournie par GitHub (BUILD_SHA), sinon celle du dépôt git local s'il y en a un.
SHA="${BUILD_SHA:-$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)}"
[ -n "$SHA" ] && /usr/libexec/PlistBuddy -c "Set :NABuildSHA $SHA" "$APP/Contents/Info.plist"

echo "→ Icône…"
ICONSET="$OUT/AppIcon.iconset"; rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ROOT/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ROOT/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "→ Signature locale…"
codesign --force --deep --sign - "$APP"
