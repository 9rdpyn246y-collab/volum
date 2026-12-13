#!/usr/bin/env bash
# Prépare la version web de Volum pour la mise en ligne (GitHub Pages ou n'importe quel hébergeur).
# Usage : bash scripts/build-web.sh <dossier de sortie> [sha du commit]
# Le dossier produit est statique : il suffit de le copier sur un hébergeur (pas de serveur à faire tourner).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-_site}"
SHA="${2:-$(git rev-parse HEAD 2>/dev/null || date +%s)}"
VERSION=$(python3 -c 'import plistlib;print(plistlib.load(open("Info.plist","rb"))["CFBundleShortVersionString"])')
SHORT="${SHA:0:12}"
# v1.52 : adresse du cloud (comptes et projets en ligne), la même que l'app Mac (clé VolumCloudURL d'Info.plist)
CLOUD=$(python3 -c 'import plistlib;print(plistlib.load(open("Info.plist","rb")).get("VolumCloudURL",""))')

rm -rf "$OUT"
cp -R web "$OUT"
# numéro de version partagé avec l'app Mac + identifiant du commit (sert à détecter les mises à jour)
printf '{"version":"%s","sha":"%s","date":"%s","cloud":"%s"}\n' "$VERSION" "$SHA" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CLOUD" > "$OUT/version.json"
# chaque fichier .js/.css porte la version dans son adresse : après « Rafraîchir », le navigateur prend les nouveaux
find "$OUT" -name '*.js' -o -name '*.html' | while read -r f; do
  sed -i.bak -E "s/\.(js|css)(['\"])/.\1?v=$SHORT\2/g" "$f" && rm -f "$f.bak"
done
# « À propos » (v1.49) : journal des versions, partie « À venir » de la feuille de route, histoire de Volum
mkdir -p "$OUT/about"
cp CHANGELOG.md "$OUT/about/"
[ -f HISTOIRE.md ] && cp HISTOIRE.md "$OUT/about/"
awk '/^## À venir/{f=1} /^## /&&!/^## À venir/{f=0} f' A-FAIRE.md > "$OUT/about/A-VENIR.md"
touch "$OUT/.nojekyll"
echo "Site prêt dans $OUT (Volum v$VERSION, $SHORT)"
