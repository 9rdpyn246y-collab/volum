# Volum Cloud : comptes et projets en ligne (v1.53, entreprises en v1.55)

```
Site Volum / app Mac  ──►  le « gardien » (Cloudflare, gratuit)  ──►  dépôt GitHub PRIVÉ volum-projets
                                                                      entreprises/<entreprise>/entreprise.json, logo.png
                                                                      comptes/<identifiant>.json
                                                                      emails/<e-mail>.json
                                                                      projets/<entreprise>/<identifiant>/<Nom>.volum
                                                                      projets/<entreprise>/<identifiant>/<Nom>.fiche.json
                                                                      partages/<identifiant>.json
```

- Depuis la v1.55, plus d'inscription libre : l'admin (Marc) et le gérant d'une entreprise ajoutent les personnes
  (nom + e-mail, dans Mon compte → Mon entreprise ou Administration). Volum invente un mot de passe provisoire valable
  7 jours ; la personne se connecte avec son e-mail et choisit le sien.
- Rôles : admin (tout), gérant (son entreprise), membre. Seul l'admin nomme les gérants.
- Chaque projet a une fiche (chef de projet, client, adresse, échéance, statut) et un partage « voir » / « modifier ».
- Le **tout premier compte créé est l'admin** (seule inscription possible quand le dépôt est vide).
- Les comptes et projets d'avant la v1.55 vont dans l'entreprise Volum (les projets sont déplacés au premier passage).
rès la mise en ligne.
- Les projets restent sur l'ordi (dossier des projets sur Mac, navigateur sur le site) **et** une copie part dans le cloud
  quelques secondes après chaque modification. Chaque envoi est un commit : l'historique de git garde toutes les versions.
- Le jeton GitHub n'est jamais dans le site ni dans l'app (le dépôt volum est public) : seul le gardien le connaît.
- Mots de passe : hachés (PBKDF2 + sel + secret du gardien), jamais écrits en clair.

## Mise en place (une seule fois, par Marc)

1. **Dépôt de stockage** : sur github.com → « New repository » → nom `volum-projets`, **Private**, cocher « Add a README ».
2. **Jeton GitHub** limité à ce dépôt : github.com → photo de profil → Settings → Developer settings → Personal access tokens
   → Fine-grained tokens → Generate new token.
   - Repository access : « Only select repositories » → `volum-projets`.
   - Permissions → Repository : **Contents** = Read and write, **Issues** = Read and write.
   - Copier le jeton (il commence par `github_pat_`).
3. **Cloudflare** (gratuit) : créer un compte sur dash.cloudflare.com, ouvrir « Workers & Pages » une fois (choisir le nom
   de sous-domaine proposé).
   - Noter l'**Account ID** (colonne de droite de « Workers & Pages », ou dans l'adresse de la page).
   - Créer un jeton : photo de profil → My Profile → API Tokens → Create Token → modèle **« Edit Cloudflare Workers »** → Continue → Create.
4. Dans le dépôt **volum** : Settings → Secrets and variables → Actions → New repository secret, trois fois :
   - `CLOUDFLARE_API_TOKEN` = le jeton Cloudflare
   - `CLOUDFLARE_ACCOUNT_ID` = l'Account ID
   - `VOLUM_STOCKAGE_TOKEN` = le jeton GitHub `github_pat_…`
5. Dans le dépôt volum : Actions → « Cloud (comptes et projets en ligne) » → Run workflow.
   L'adresse du gardien s'affiche à la fin (`https://volum-cloud.<ton-sous-domaine>.workers.dev`).
6. Mettre cette adresse dans `Info.plist` (clé `VolumCloudURL`) : le site et l'app Mac l'utilisent à la version suivante.
7. **Créer tout de suite le compte de Marc** (le premier compte = l'admin).

Le secret qui protège les mots de passe (`VOLUM_SECRET`) est créé tout seul par le workflow au premier passage, puis gardé.
Ne jamais le supprimer dans Cloudflare : tous les mots de passe deviendraient faux.

## Tester sans rien mettre en ligne

`node` + un faux GitHub : voir les essais de la PR v1.53. Sur le site, `?cloud=<adresse>` force une adresse de gardien.

## Limites (plan gratuit)

- 100 000 demandes par jour, 10 ms de calcul par demande : le gardien ne fait que transmettre (le projet arrive déjà en base64).
- Projet de 45 Mo au plus (photos comprises).
- GitHub : 5 000 appels par heure avec le jeton, largement assez pour quelques dizaines de personnes.
