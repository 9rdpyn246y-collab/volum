# Volum — consignes pour Claude

- Volum = une app Mac (Swift, `Sources/`) **et** un site web (`web/`, HTML/JS sans étape de build, three.js dans `web/vendor/`). Les deux partagent le même dépôt, le même numéro de version (`Info.plist`) et le format de fichier `.volum`.
- Toute évolution de fonction se fait dans les deux versions, dans la même version. Voir la règle et la liste des écarts dans `A-FAIRE.md`.
- Le site est mis en ligne par `.github/workflows/web.yml` (GitHub Pages) via `scripts/build-web.sh`, qui écrit `version.json` (version + commit) et ajoute `?v=<commit>` aux fichiers. Le site détecte une nouvelle version et propose de rafraîchir.
- Tester le site en local : `cd web && python3 -m http.server` puis ouvrir `http://localhost:8000/?nointro&nowelcome` (plus de plan d'exemple depuis la v1.38 : créer un plan ou ouvrir un .volum).
- Pour mettre le site chez un autre hébergeur : `bash scripts/build-web.sh _site` et copier le dossier `_site` (fichiers statiques).
- Écrire à Marc en français, simplement.
- Symboles électriques : ne modifier que `web/js/symbols.js`, puis `node scripts/gen-symbols.mjs` (écrit `Sources/SymbolsData.swift`). Le schéma électrique (`web/js/schema.js`) est le même code sur Mac (copié par `build-app.sh`, chargé dans `SchemaWindow`).
- Catalogue des meubles : ne modifier que `web/js/catalog.js` (MODELS, CATEGORIES ; chaque meuble a une famille), puis `node scripts/gen-catalog.mjs` (réécrit la liste dans `Sources/Furniture.swift`).
