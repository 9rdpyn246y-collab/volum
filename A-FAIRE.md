# Feuille de route

Chaque version arrive par la mise à jour automatique.

## Règle : l'app Mac et le site web avancent ensemble
- Volum existe en **app Mac** (`Sources/`) et en **site web** (`web/`, en ligne sur GitHub Pages). Même dépôt, même numéro de version (celui d'`Info.plist`), mêmes fichiers `.volum`.
- Chaque nouvelle fonction se fait **des deux côtés** dans la même version. Seule la façon de l'utiliser change (menus du Mac ↔ menu ⋯ du site).
- Chaque push sur `main` remet le site en ligne (workflow « Site web ») ; la page ouverte propose « Rafraîchir » dès qu'une nouvelle version est en ligne.
- Pas encore dans le web (à rattraper) : Claude dans Volum, plan depuis des photos, scan iPhone (USDZ et All Data), export PDF, mes objets (image + lien), vraies couleurs depuis les photos.

## En cours
- [ ] **PRIORITÉ (v1.10)** — Normes de dessin des plans : symboles et placements selon la NF C 15-100 (prises, interrupteurs, points lumineux, hauteurs, nombre minimum par pièce, volumes de la salle de bain), vérification du plan avec alertes, pour que la 3D soit juste. Ajouter les spots (encastrés) comme type de lampe.
- [ ] v1.11 — Visite 3D à la première personne ; rendu plus réaliste (ombres, lumière selon l'heure).
- [ ] v1.12 — Versions du plan (avant / après travaux) ; règle, alignements et angles à 90°.
- [ ] v1.13 — Plan électrique : circuits, lien interrupteurs ↔ lampes.
- [ ] v1.14 — Plusieurs étages, escaliers, toit.
- [ ] Photos de la pièce : textures réalistes tirées des photos dans la 3D.

## Écarté
- Liste de courses / devis (choix de Marc, 2026-12-08).

## Fait
- [x] Export PDF avec choix du contenu ; import du zip « All Data » (toutes les pièces) ; scans maillage (v1.8.1 à v1.9)
- [x] Mes objets (image + lien produit), .volumobjet, projet .volum avec mode dégradé, vraies couleurs depuis photos (v1.8)
- [x] Plan depuis un scan iPhone (USDZ RoomPlan, ex. 3D Scanner App) (v1.7)
- [x] Plan depuis des photos (pièce ou plan papier) avec Claude, mesure de référence pour l'échelle (v1.6)
- [x] Look clair façon SketchUp, menus du Mac, cotes masquables, correctif plantage lampe (v1.5.3 à v1.5.8)
- [x] Projets : un dossier par projet dans Documents/Volum (v1.5)
- [x] Crayon façon SketchUp : traits = murs, longueur au clavier, aimantation, types de trait (v1.4)
- [x] Ergonomie : plus de panneau gauche, pièces de forme libre, coins, clic droit, nouveau plan guidé (v1.3)
- [x] Claude dans Volum : conversation qui connaît le plan et les photos, et qui modifie le plan (v1.2)
- [x] Meubles aux vraies dimensions, surfaces et périmètres, matières et couleurs (v1.1)
- [x] Barre du haut intégrée, cartes d'accueil centrées (v1.0.2)
- [x] Compilation sur Mac sans outils Intel (v1.0.1)
- [x] Plan 2D avec cotes, portes, fenêtres, prises, interrupteurs, lampes ; vue 3D ; annuler / rétablir (v1.0)
- [x] Intro Marc APP, mises à jour, .dmg (v1.0)
- [x] Intro animée propre à Volum (v1.8.2)
- [x] Écran d'accueil avec projets récents et aperçus (v1.8.3)
