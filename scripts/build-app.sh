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
# Chaque architecture est tentée ; si un Mac ne sait pas en compiler une (outils Apple récents sans Intel),
# on garde celle qui marche.
BUILT=()
for ARCH in arm64 x86_64; do
  if xcrun swiftc -O "$ROOT"/Sources/*.swift -o "$OUT/$EXE-$ARCH" -target $ARCH-apple-macos13.0 -framework Cocoa -framework SceneKit 2>"$OUT/swiftc-$ARCH.log"; then
    BUILT+=("$OUT/$EXE-$ARCH")
  else
    echo "  (version $ARCH ignorée sur ce Mac)"
  fi
done
if [ ${#BUILT[@]} -eq 0 ]; then
  cat "$OUT"/swiftc-*.log
  echo "❌ La compilation a échoué."
  exit 1
fi
# Sur les serveurs de GitHub (VOLUM_UNIVERSAL=1), l'app doit marcher sur tous les Mac, Apple (M1…) ET Intel :
# depuis fin 2026 on compile sur un serveur Apple Silicon (macos-15), il faut donc vérifier que la version Intel est bien là.
if [ "${VOLUM_UNIVERSAL:-}" = "1" ] && [ ${#BUILT[@]} -lt 2 ]; then
  cat "$OUT"/swiftc-*.log
  echo "❌ L'app doit contenir la version Apple (arm64) ET la version Intel (x86_64)."
  exit 1
fi
lipo -create "${BUILT[@]}" -output "$APP/Contents/MacOS/$EXE"
echo "  architectures : $(lipo -archs "$APP/Contents/MacOS/$EXE")"
rm -f "$OUT/$EXE-arm64" "$OUT/$EXE-x86_64" "$OUT"/swiftc-*.log

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
# Schéma électrique (v1.30) : le même code que le site, affiché dans une fenêtre de l'app
cp "$ROOT/web/js/symbols.js" "$ROOT/web/js/schema.js" "$ROOT/web/js/elecpro.js" "$APP/Contents/Resources/"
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
