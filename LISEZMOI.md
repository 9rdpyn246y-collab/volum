![Volum](banniere.png)

# Volum

Volum sert à faire le plan d'une pièce, d'une maison ou d'un extérieur, avec les cotes, puis à le voir en 3D.

## Version web

Volum marche aussi dans le navigateur (Mac, Windows, tablette) : https://9rdpyn246y-collab.github.io/volum/

Les projets restent dans le navigateur. Menu ⋯ → **Enregistrer en .volum** pour les garder ou les ouvrir sur le Mac (et inversement).

## Installer sur ton Mac

Colle cette ligne dans le Terminal :

```
bash ~/Downloads/Volum/build.sh
```

Volum se construit, s'installe dans Applications et s'ouvre. La première fois, si le Mac le demande, installe les outils de développement Apple puis relance la ligne.

## Utiliser Volum

1. Choisis un type de plan : une pièce, maison complète ou extérieur. Une pièce de 350 × 300 cm est posée pour commencer.
2. Clique sur un mur pour taper sa longueur, sa hauteur et son épaisseur à droite. Tire un bout pour l'allonger : les murs accrochés suivent.
3. Pour une autre forme : outil **Mur**, clique-glisse. Maj garde le mur bien droit.
4. Pose les **portes**, **fenêtres**, **prises**, **interrupteurs** (en cliquant sur un mur) et les **lampes** (n'importe où au plafond). Règle leurs mesures à droite.
5. Clique sur **Vue 3D** (⌘2) et fais tourner la pièce à la souris. ⌘1 pour revenir au plan.
6. Pour faire pièce par pièce : le bouton **+** en bas à gauche ajoute un plan. Double-clique sur un nom pour le renommer.

## Raccourcis

| Touche | Action |
|---|---|
| V | Sélection |
| M | Mur |
| P | Porte |
| F | Fenêtre |
| E | Prise |
| I | Interrupteur |
| L | Lampe |
| Effacer | Supprimer l'élément choisi |
| Échap | Revenir à la sélection |
| ⌘Z / ⇧⌘Z | Annuler / rétablir |
| ⌘1 / ⌘2 | Plan 2D / vue 3D |
| ⌘0 | Recentrer |
| ⌘S / ⌘O | Exporter / ouvrir un projet |
| ⌘E | Exporter une image |
| ⌘⌃F | Plein écran |

## Claude dans Volum (avec ton propre compte, sans clé API)

1. Installe l'app Claude pour Mac (claude.ai/download) et connecte-toi avec ton compte.
2. Dans Volum : menu Plan → « Brancher Volum à l'app Claude… » → Brancher, puis « Rouvrir Claude ».
3. Dans une conversation Claude, demande par exemple : « Regarde mon plan Volum et place un bureau sous la fenêtre ». Laisse Volum ouvert : les changements apparaissent en direct (⌘Z pour annuler).

Sans l'app Claude : bouton « Demander à Claude » (⌘K) → ta question s'ouvre dans claude.ai avec tout le plan ; copie la réponse de Claude puis « Appliquer la réponse de Claude ».

## Où sont mes plans ?

Tout est enregistré automatiquement, projet par projet, dans **Documents/Volum/** :

```
Documents/Volum/<nom du projet>/projet.json   ← les plans
Documents/Volum/<nom du projet>/Photos/       ← les photos des pièces
```

On change de projet dans la barre de menus du Mac : Fichier → Nouveau projet / Ouvrir un projet / Afficher le projet dans le Finder. Les plans se gèrent dans le menu Plan (nouveau plan, changer de plan avec ⌥⌘1…9, renommer, supprimer).
La clé API de Claude reste dans `~/Library/Application Support/Volum/`.

## Partager (.dmg)

```
bash ~/Downloads/Volum/make-dmg.sh
```

Le fichier arrive dans le dossier « Marc APP » du Bureau. Celui qui le reçoit fait, la première fois : clic droit sur Volum → Ouvrir → Ouvrir.

## Mises à jour

Volum vérifie tout seul au lancement, ou via le menu Volum → « Rechercher des mises à jour… ».
Pour publier une version : augmenter le numéro dans `Info.plist`, ajouter la section dans `CHANGELOG.md`, envoyer sur `main`. GitHub fabrique le .dmg et publie la Release.

## Charte graphique

Couleurs, typo, logo et bannière : https://claude.ai/artifact/QjnNmKJs4BreDCyW8xUmqH
