# Feuille de route

Chaque version arrive par la mise à jour automatique.

## Règle : l'app Mac et le site web avancent ensemble
- Volum existe en **app Mac** (`Sources/`) et en **site web** (`web/`, en ligne sur GitHub Pages). Même dépôt, même numéro de version (celui d'`Info.plist`), mêmes fichiers `.volum`.
- Chaque nouvelle fonction se fait **des deux côtés** dans la même version. Seule la façon de l'utiliser change (menus du Mac ↔ menu ⋯ du site).
- Chaque push sur `main` remet le site en ligne (workflow « Site web ») ; la page ouverte propose « Rafraîchir » dès qu'une nouvelle version est en ligne.
- Pas encore dans le web (à rattraper) : connecteur app Claude (Mac seulement : le site ne peut pas lancer de connecteur local ; il a « Demander à Claude » par claude.ai), plan depuis des photos, scan iPhone (USDZ et All Data), création d'objets depuis une image ou un lien (l'import marche sur le site), vraies couleurs depuis les photos.

## À venir
<!-- Affiché dans Volum → À propos → À venir (site et Mac). Écrire simplement, pour tout le monde, une idée par ligne.
     Quand une idée sort : la retirer d'ici et l'écrire dans CHANGELOG.md (elle passe dans « Nouveautés »). -->
### Sur le site comme sur le Mac
- Importer le scan de ton iPhone (3d Scanner App) directement sur le site.
- Créer tes propres objets à partir d'une photo ou d'un lien, sur le site.
- Retrouver les vraies couleurs de ta pièce à partir des photos du scan, sur le site.

### Plus tard
- Des rendus encore plus réalistes : une lumière calculée comme en photo et des matières plus vraies.
- La vidéo d'une visite libre de ton projet, en marchant où tu veux.

## En cours
Ordre validé par Marc le 2026-12-09 : de v1.17 à v1.28, une MAJ par étape (Mac + site), puis les clés API ChatGPT / Gemini.

## Pour les pros (archi, maîtres d'œuvre) — ajouté le 2026-12-09
Ce qui manque face à AutoCAD, SketchUp, ArchiCAD et Twinmotion, dans l'ordre conseillé (le plus utile d'abord) :
- [ ] Plus tard : rendu par lancer de rayons (path tracing), matières photo-réalistes, vidéo d'une visite (parcours libre).
Atouts de Volum à garder en avant : scan iPhone avec vraies couleurs, IA qui modifie le plan, norme NF C 15-100, site web gratuit, prise en main en 5 minutes.

## Écarté
- Liste de courses / devis (choix de Marc, 2026-12-08).

## Fait
- [x] v1.50 — Types de portes (site dès la v1.46), demandé par Marc : simple, double battant (vantail principal réglable), va-et-vient, coulissante en applique, coulissante double, galandage, galandage double, pliante, garage sectionnelle ; dimensions, côté d'ouverture / du rail, sens gauche / droite et sens de coulissement ; symboles du plan, DXF, PDF, 3D, métrés, IFC (Mac + site ; même code web/js/doors.js ↔ Sources/Doors.swift). Choix faits seuls : gauche / droite vus depuis le côté où l'on pousse (battant) ou depuis le côté du rail (coulissante) ; en visite 3D les portes restent ouvertes (pas de vantail) comme avant ; le dernier type choisi sert pour les portes suivantes (pas gardé d'une session à l'autre).
- [x] v1.49 — « À propos de Volum » demandé par Marc (Mac : menu Volum ; site : menu ⋯ et lien de l'accueil) : Nouveautés (CHANGELOG.md), À venir (partie « ## À venir » de ce fichier), Notre histoire (HISTOIRE.md, écrite avec Marc par questions-réponses). Même code des deux côtés (web/js/about.js, chargé sur Mac par AboutWindow.swift), relu à chaque ouverture. Choix faits seuls : la feuille de route complète reste privée (seule la partie « À venir » est copiée par build-web.sh / build-app.sh) ; recherche dans les nouveautés ; dernière version dépliée.
- [x] v1.48 (site dès la v1.45) — Ouverture plus rapide, demandée par Marc (Mac + site) : l'intro joue à chaque ouverture (non négociable pour Marc) et sert à tout préparer (accueil lu en arrière-plan, 12 projets gardés en mémoire ; bibliothèque, menu des meubles et 3D préparés à la fin de l'animation ; site : 3D chargée pendant l'intro, modules préchargés) ; photos du panneau Claude plus relues à chaque modification ; mise à jour cherchée après l'intro.
- [x] v1.47 — Bouton « Schéma électrique » retiré de la page Plan électrique du panneau (demande de Marc ; reste dans les actions rapides et les menus) (Mac + site).
- [x] v1.38 — Plus de plans d'exemple, demandé par Marc : chambre d'exemple du site (?demo) retirée, case « Poser une porte, une fenêtre, une lampe… » retirée du nouveau plan sur Mac (Mac + site). Choix fait seul : le rectangle aux mesures tapées reste (c'est la pièce de l'utilisateur, pas un exemple) ; le test anti-plantage garde ses éléments de test, hors de l'app.
- [x] v1.37 — Panneau d'options en sous-pages (liste avec chevrons, retour « ‹ », valeur résumée sur chaque ligne) et onglets Mesures / Couleur pour un mur, demandé par Marc avec une capture de Pages (Mac + site). Choix faits seuls : c'est le panneau d'options (à droite) qui est découpé ; la page ouverte reste ouverte tant qu'on reste sur le même plan ; prises, lampes et meubles gardent une seule page (déjà courte).
- [x] v1.36 — Fin du style Apple : ciel de la 3D sombre en mode sombre sur Mac (écran seulement, rendus et exports restent clairs), « Réduire les animations » respecté sur Mac (accueil) et site (inertie de la 3D coupée) (Mac + site).
- [x] v1.35 — Style Apple (audit avec les règles d'Apple, demandé par Marc) : mode sombre automatique, contrastes ≥ 4,5:1, noms VoiceOver des boutons-icônes, focus clavier visible, textes qui suivent la taille du navigateur, animations réduites, une couleur = un sens, icônes au trait, titres sans majuscules, outils en groupes, cibles de 44 points au toucher (Mac + site). Choix faits seuls : le PDF, les façades et les images exportées restent clairs ; le ciel de la 3D devient sombre en mode sombre (sur Mac depuis la v1.36) ; effet « verre » (flou) seulement sur la barre du haut et les boutons de la 3D du site.
- [x] v1.34 — Lumières dans la 3D : clic sur un interrupteur (ses lampes reliées, sinon celles de sa pièce) ou sur une lampe, bouton Lumières avec la liste, tout allumer / éteindre, nuit (Mac + site). Choix faits seuls : l'état allumé / éteint n'est pas enregistré dans le projet (c'est la présentation du moment) ; interrupteur sans liaison = lampes de sa pièce.
- [x] v1.33 — Outils d'électricien : longueurs de câble par circuit (positions 3D, mode de pose), tableau en rangées de modules 18 mm relié au schéma (repères ID / Q), nomenclature et devis (prix modifiables, TVA, CSV), filtre du plan (circuit, pièce, type), dossier PDF avec renvois cliquables schéma ↔ plan ↔ tableau (Mac + site ; même code elecpro.js). Choix faits seuls : câble à angle droit le long des murs, plafond pour l'éclairage, sol / plinthe pour les prises, marge 5 à 10 % selon la pose + 30 cm par boîte ; point ajouté dans le schéma seulement = longueur estimée (≥ 6 m) ; tableau à 1,40 m, au début du premier mur tant qu'il n'est pas placé ; une rangée par différentiel ; prix indicatifs HT fin 2026 ; AGCP non compté (fourni par Enedis).
- [x] v1.32 — Personnalisation des couleurs visible en 3D : chaque côté d'un mur, sol pièce par pièce, finition des prises et interrupteurs, « Autre couleur… » libre, pinceau dans la 3D (Mac + site). Choix faits seuls : les côtés d'un mur portent le nom de la pièce de ce côté ; « une partie de mur » = couper le mur avec un coin puis colorer chaque morceau ; pas de finition pour les lampes (seulement prises et interrupteurs) ; le pinceau peint aussi les meubles.
- [x] v1.31 — Interrupteur → lampes réglable sur le plan 2D (mode « Relier », plusieurs lampes) et dans l'éditeur de schéma (cases « Allume », repères L1 / « → L1 L2 ») ; folios du schéma « à la suite » ou « un par pièce » avec la pièce de chaque circuit (Mac + site). Choix faits seuls : la pièce d'un circuit = celle où il a le plus de points ; en mode par pièce, chaque folio redessine le différentiel de ses circuits, et l'arrivée reste sur le folio 1.
- [x] v1.30 — Schéma électrique unifilaire complet aux normes (arrivée, câble de branchement, compteur, AGCP, terre, parafoudre, différentiels, disjoncteurs, câbles, chaque point), avec son éditeur, impression A3, et 33 symboles NF EN 60617 dans la bibliothèque, sur le plan et dans le PDF (Mac + site ; même code pour le schéma, chargé dans une fenêtre sur Mac). Choix faits seuls : valeurs par défaut d'une maison courante (9 kVA, Linky, AGCP 45 A 500 mA, câble 2 × 16 mm² alu, terre ≤ 100 Ω) ; différentiel de type A pour la plaque, le lave-linge et la borne de recharge ; au moins 2 différentiels, 8 circuits au plus chacun ; RJ45 / TV hors tableau (courant faible).
- [x] v1.29 — Clés API ChatGPT (API Responses d'OpenAI) et Gemini (generateContent de Google) : réponse directe et outils qui modifient le plan, comme Claude ; clé Claude aussi sur le site ; modèle réglable (Mac + site). Choix faits seuls : modèles par défaut gpt-6.2-astra et gemini-3.8-flash (ceux des documentations) ; sur le site, la clé est gardée dans le navigateur ; les photos de la pièce ne sont envoyées que sur Mac (le site n'a pas encore de photos de pièce).
- [x] v1.28 — Matières depuis une photo : sol, murs ou un mur avec une photo à sa taille réelle dans la 3D, couleur moyenne en 2D / façades / PDF, gardées dans le projet et le .volum (Mac + site). Choix faits seuls : Volum prend un carré au centre de la photo (pas encore d'outil pour recadrer : prendre la matière de près) ; sur le site, les photos comptent dans la mémoire du navigateur (alerte si elle est pleine).
- [x] v1.27 — Dessin précis : saisie longueur / longueur<angle / décalage dx;dy, accrochages fins (extrémité, milieu, intersection, perpendiculaire, sur le mur, sur une ligne), lignes de construction (C), arcs par 3 points (A), décaler un mur (copie parallèle) (Mac + site). Choix faits seuls : un arc est fait de petits murs droits (environ 40 cm), pour que la 3D, l'IFC, les métrés et les façades marchent sans changement ; les angles se comptent comme en DAO (0° à droite, sens inverse des aiguilles d'une montre, le haut positif).
- [x] v1.26 — Terrain : parcelle (rectangle avec reculs, ou trouvée au cadastre par l'adresse via les services de l'IGN), pente et sens de la pente en 3D avec soubassement, reculs et emprise au sol sur le plan, terrain naturel en façades et coupe, métrés du terrain, calque PARCELLE en DXF (Mac + site). Choix faits seuls : le terrain appartient au rez-de-chaussée ; la recherche cadastre n'a pas pu être essayée sur le vrai service depuis mon serveur (bloqué), à vérifier chez toi.
- [x] v1.25 — Rendus de présentation : image 4K, panorama 360° (métadonnées GPano), vidéo du tour (MP4), réalité virtuelle WebXR sur le site ; réglages « rendu » (ombres 4096, occlusion, reflets d'environnement sur le site) (Mac + site). Choix faits seuls : pas de VR sur Mac (pas de casque branché au Mac) ; pas de lancer de rayons (path tracing) : trop lent dans un navigateur, gardé pour plus tard.
- [x] v1.24 — Métrés et quantités de tout le projet (pièces, surfaces habitable / Carrez, murs à peindre, portes et fenêtres, murs par composition et par matière, dalles / planchers / poteaux / poutres, électricité, mobilier), export CSV pour Excel / Numbers (Mac + site). Choix faits seuls : pas de page « métrés » dans le PDF pour l'instant (le CSV suffit) ; habitable = pièces de 1,80 m et plus, sans plafonds en pente.
- [x] v1.23 — Structure : murs en couches (8 compositions toutes faites, couleurs par matière, retourner), poteaux et poutres (plan, 3D, façades, coupe), hauteur du bas des meubles, épaisseur du plancher de chaque étage, IFC (IfcColumn, IfcBeam, IfcSlab, couches des murs) export + import (Mac + site). Choix faits seuls : les planchers suivent le contour des pièces dans l'IFC ; la poutre se met sous le plafond par défaut.
- [x] v1.22 — Plans de pro : calques (meubles, électricité, fond DXF, murs hachurés, cotes en chaîne), murs hachurés, cotes des portes et fenêtres en chaîne, façades nord / sud / est / ouest et coupe A-A générées (tous les étages, ouvertures, toit, niveaux +0,00), aussi dans le dossier PDF (Mac + site). Choix fait seul : une seule coupe, au milieu du bâtiment d'est en ouest (on pourra la placer à la main plus tard).
- [x] v1.21 — IFC (BIM) : export IFC4 du projet entier (étages, murs avec axe et volume, portes et fenêtres dans leurs ouvertures, pièces, meubles, prises / interrupteurs / lampes), import IFC (étages, murs par axe / profil rectangle / contour, épaisseur par les couches de matériaux, portes, fenêtres), ajouté au projet sans rien effacer (Mac + site).
- [x] v1.20 — Dossier PDF de pro (Mac + site, le site sait maintenant faire des PDF) : choix des plans / étages, plan de la maison, plan électrique ou les deux, échelle 1/20 à 1/200 (l'échelle suivante si le plan ne tient pas), A4 / A3, page de garde (titre, client, adresse, auteur, indice, sommaire, image 3D), page légende et nomenclature (symboles + quantités, tableau électrique, pièces et surfaces), cadre avec repères et cartouche sur chaque page (indice, modification, date, projet, client, dessiné par, échelle, page). Infos du cartouche gardées dans le projet (Project.info).
- [x] v1.19 — Export DXF du plan (calques, cotes, pièces), export 3D (Mac : USDZ, OBJ, STL ; site : GLB, OBJ, USDZ, STL), import d'un DXF en fond de plan à décalquer. Choix faits seul (Marc dormait) : pas de DWG (format fermé d'Autodesk, le DXF s'ouvre partout, AutoCAD l'enregistre en DWG), pas de FBX (format fermé, remplacé par GLB / USDZ / OBJ que Twinmotion, SketchUp et Blender lisent), import DXF en fond de plan plutôt qu'en murs (un DXF n'a pas de murs, seulement des traits).
- [x] v1.18 — Étages (niveaux empilés en 3D, étage du dessous en gris sur le plan), escaliers, toit plat / 2 pans / 4 pans (Mac + site).
- [x] v1.17 — Plan électrique : circuits (nom, calibre, couleur), interrupteur → lampes, « Proposer les circuits » (NF C 15-100), affichage sur le plan + légende (Mac + site).
- [x] v1.16 — Sauvegarde manuelle (⌘S) + mode « Auto » tout à gauche de la barre, barre du haut centrée, outils cachés à l'accueil, 3D qui garde les couleurs (lampes plafonnées), heure de la 3D par défaut à chaque passage en 3D (Mac + site).
- [x] Présentation au premier lancement : générique, dossier des projets (Mac), bibliothèque d'objets, choix de l'IA (Claude, ChatGPT, Gemini) ; « Mes objets » sur le site (v1.15, Mac + web)
- [x] Claude sans clé API : connecteur dans l'app Claude (Mac), « Demander à Claude » par claude.ai + « Appliquer la réponse » (Mac + web) ; vraies couleurs relevées automatiquement sur les photos du zip du scan (v1.14)
- [x] Ajouter / enlever des éléments dans la vue 3D (clic droit), visite façon Street View avec un personnage à lâcher (v1.13, Mac + web)
- [x] Versions du plan (avant / après travaux) avec comparaison, mètre, redresser les angles à 90° (v1.12, Mac + web)
- [x] Visite 3D à hauteur d'yeux, lumière selon l'heure, ombres (v1.11, Mac + web)
- [x] Norme NF C 15-100 : vérification par pièce, alertes sur le plan, « Compléter selon la norme », type de pièce, spots encastrés (v1.10, Mac + web)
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
