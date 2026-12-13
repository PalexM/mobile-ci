# CI/CD Android — mode d'emploi

Ce dépôt contient la logique commune de publication de toutes les apps Android.
Une fois la mise en place terminée, tu n'as plus qu'à pousser ou fusionner sur
GitHub : le build, la signature, l'envoi aux testeurs et la publication sur
Google Play se font seuls.

Tout repose sur des outils Google gratuits : Cloud Build pour les builds,
Secret Manager pour les clés, Firebase App Distribution pour les testeurs et
l'API Google Play Developer via Fastlane pour la publication.

Les apps branchées pour l'instant sont **Integrame românești** (dépôt `integrame`)
et **Solitaire – Cartes vivantes** (dépôt `la-cour-vivante`).

---

## 1. Le flux

```mermaid
flowchart LR
  dev["push sur develop"] --> t1["Cloud Build<br/>tests + APK signé"] --> fad["Firebase App Distribution<br/>groupe « testers »"]
  main["push / merge sur main"] --> t2["Cloud Build<br/>AAB signé"] --> internal["Google Play<br/>piste INTERNE"]
  tag["tag v1.2.0"] --> t3["Cloud Build<br/>sans recompiler"] --> prod["Google Play<br/>PRODUCTION 10 %"]
  internal -. même fichier .-> prod
```

| Tu fais | Déclencheur | Ce qui se passe | Durée estimée |
|---|---|---|---|
| `git push` sur `develop` | `<app>-testers` | tests → APK signé → testeurs Firebase, avec les derniers messages de commit en notes | 12 à 14 min |
| push ou fusion de PR sur `main` | `<app>-internal` | AAB signé → piste interne Google Play | 12 à 14 min |
| `git tag v1.2.0` puis `git push --tags` | `<app>-production` | le build de la piste interne passe en production pour 10 % des utilisateurs | 3 min |

Les changements qui ne touchent que la documentation (`*.md`, `docs/`) ne lancent aucun build.
Pour sauter un build, écrire `[skip ci]` dans le message de commit.

**Numéros de version.** Le `versionCode` est calculé à chaque build (secondes écoulées
depuis 2020) : il augmente toujours et ne peut pas être utilisé deux fois. Le `versionName`
vient de ton fichier de version habituel (`package.json` pour Integrame,
`mobile/native/AndroidManifest.xml` pour le Solitaire). Les builds testeurs ont un suffixe
`-dev.abc1234` (Integrame). ⚠️ Le premier envoi fera passer le `versionCode` de 40 ou 54
à environ 220 000 000. C'est sans retour : Google Play n'accepte jamais un code plus petit.

**Builds locaux.** Rien ne change : sans les variables du CI, Gradle utilise tes fichiers de
signature locaux et le `versionCode` écrit dans le dépôt.

### Ce que contient chaque dépôt d'app

| Fichier | Rôle |
|---|---|
| `cloudbuild.yaml` | les étapes de build (testeurs et piste interne) |
| `cloudbuild.promote.yaml` | la promotion en production sur tag |
| `fastlane/Fastfile` | une seule instruction : importer les lanes de `mobile-ci` à une version figée |
| `fastlane/Appfile` | le nom du package Android |
| modifs Gradle | Integrame : lecture de la clé et du `versionCode` depuis les variables `CI_*`. Solitaire : aucune |

### Ce que contient `mobile-ci`

| Chemin | Rôle |
|---|---|
| `fastlane/Fastfile` | lanes `testers`, `internal`, `production`, `rollout` |
| `Gemfile` | Fastlane 2.228.0, version figée |
| `ci/` | scripts appelés pendant les builds : version, clé, outils |
| `templates/` | modèles par techno : natif, Capacitor, Expo, React Native, Flutter |
| `scripts/bootstrap.sh` | génère les fichiers d'une nouvelle app |
| `scripts/gcloud/` | checklists A et B automatisées |

**Images de build** (publiques, versions figées, rien dans Artifact Registry) :
- `saschpe/android-sdk:36-jdk21.0.10_7`
- `node:22.12.0-bookworm`
- `ruby:3.3.6-bookworm`

Node 24, Gradle 8.14.3 et Python sont ajoutés pendant le build quand une app en a besoin.

---

## 2. Checklist A — à faire une seule fois

> Les libellés de menus sont ceux de la console en français ; ils peuvent varier légèrement.
> Les commandes se lancent dans **Cloud Shell** : console.cloud.google.com, icône `>_` en
> haut à droite. Cloud Shell est gratuit et `gcloud` y est déjà connecté.

### Avant de commencer : récupérer mobile-ci dans Cloud Shell

```bash
git clone https://github.com/PalexM/mobile-ci.git && cd mobile-ci
nano scripts/gcloud/config.env      # vérifier PROJECT_ID, BILLING_ACCOUNT (Ctrl+O, Entrée, Ctrl+X)
```

Pour connaître ton compte de facturation : `gcloud billing accounts list`.

### Ce qu'il faut faire

| # | Étape | Où / comment | Script |
|---|---|---|---|
| A1 | Projet Cloud `palexm-mobile-ci` | Menu ☰ → Sélecteur de projet → **Nouveau projet** | `01-setup-project.sh --create` |
| A2 | Rattacher la facturation (obligatoire, même en gratuit) | ☰ → **Facturation** → **Associer un compte de facturation** | idem, si `BILLING_ACCOUNT` est rempli |
| A3 | Activer les API : Cloud Build, Secret Manager, Google Play Android Developer, Firebase App Distribution | ☰ → **API et services** → **Bibliothèque** | idem |
| A4 | Comptes de service `mobile-ci-builder` (exécute les builds) et `play-publisher` (Google Play + Firebase) ; clé de `play-publisher` rangée directement dans le secret `PLAY_SERVICE_ACCOUNT_JSON` | ☰ → **IAM et administration** → **Comptes de service** | idem |
| A5 | Inviter `play-publisher@palexm-mobile-ci.iam.gserviceaccount.com` dans la Play Console | voir détail ci-dessous | à la main |
| A6 | Ajouter le projet Cloud à Firebase, pour App Distribution du Solitaire | console.firebase.google.com → **Ajouter un projet** → choisir `palexm-mobile-ci` | à la main |
| A7 | Connecter GitHub à Cloud Build | ☰ → **Cloud Build** → **Dépôts** → onglet **2e génération** → **Créer une connexion hôte** → GitHub → autoriser, puis installer l'app sur `integrame`, `la-cour-vivante` et `mobile-ci` | `01-setup-project.sh` affiche le lien |
| A8 | Alerte de budget à 1 € | ☰ → **Facturation** → **Budgets et alertes** → **Créer un budget** → 1 € → seuils 1 %, 50 %, 100 % | idem |

```bash
bash scripts/gcloud/01-setup-project.sh --create   # relançable sans risque
```

**Détail de A5, la Play Console.** Va dans **Utilisateurs et autorisations** →
**Inviter de nouveaux utilisateurs**. Saisis l'adresse
`play-publisher@palexm-mobile-ci.iam.gserviceaccount.com`. Dans l'onglet
**Autorisations des applications**, ajoute *Integrame românești* et *Solitaire* et coche :
- **Afficher les informations de l'application** (lecture seule)
- **Publier des applications sur des canaux de test**
- **Gérer les versions de production et de test**

Puis clique sur **Inviter l'utilisateur**. Rien d'autre à cocher.

**Si A4 échoue avec « constraint… disableServiceAccountKeyCreation ».** Depuis mai 2024,
les nouvelles organisations Google Cloud interdisent par défaut les clés de compte de
service. Fastlane en a pourtant besoin pour l'API Google Play. Lève la règle pour ce
projet seulement :

```bash
gcloud org-policies reset iam.managed.disableServiceAccountKeyCreation --project=palexm-mobile-ci
gcloud org-policies reset iam.disableServiceAccountKeyCreation --project=palexm-mobile-ci
```

Il faut le rôle « Administrateur des règles d'administration » : ☰ → **IAM** →
sélecteur sur l'organisation → **Accorder l'accès** → ton adresse → ce rôle. Relance
ensuite le script.

**Rester gratuit.** Le budget ne bloque rien : il t'envoie un courriel dès le premier
centime dépensé. Les seuls coûts possibles sont :
- **Cloud Build**, au-delà de 2 500 minutes par mois (voir section 9) ;
- **Secret Manager**, au-delà de 6 versions de secret actives. 16 secrets coûtent
  environ 0,60 $ par mois.

---

## 3. Checklist B — à faire pour chaque app

| Étape | Integrame (`integrame`) | Solitaire (`la-cour-vivante`) |
|---|---|---|
| B1. Fusionner la PR `ci/setup-pipeline` | à faire | à faire |
| B2. Créer la branche `develop` | à faire (seule `main` existe) | à faire (seule `main` existe) |
| B3. App Firebase | existe déjà dans le projet `rost-4d0aa` | à créer : Firebase → projet `palexm-mobile-ci` → ⚙ **Paramètres du projet** → **Vos applications** → **Ajouter une application** → Android → `fr.popsolutions.courvivante` |
| B4. Lien Firebase ↔ Google Play | facultatif (nous envoyons des APK) | facultatif |
| B5. Groupe de testeurs `testers` | Firebase `rost-4d0aa` → **App Distribution** → **Testeurs et groupes** → **Ajouter un groupe** « testers » | idem dans `palexm-mobile-ci` |
| B6. Clé → Secret Manager | lue dans `.signing/rost-upload.p12` et `android/signing.properties` (rien à taper) | à extraire du coffre chiffré `mobile/coffre/` avec ta clé de récupération |
| B7. Les 3 déclencheurs | `02-setup-app.sh` | `02-setup-app.sh` |
| B8. Premier envoi sur Play à la main | déjà fait (piste interne publiée) | **à faire** : l'AAB 0.13.3 signé sur ton Drive, via la Play Console → **Tests internes** → **Créer une version** |
| B9. Plan de test (section 8) | à faire | à faire |

### Integrame — commande B6 + B7

Dans Cloud Shell, récupère le dépôt. Il est privé : Cloud Shell te demande ton
identifiant GitHub et un jeton. Sinon, importe les trois fichiers avec **⋮** →
**Importer**.

```bash
cd ~/mobile-ci
bash scripts/gcloud/02-setup-app.sh --app INTEGRAME --repo integrame \
  --keystore ~/integrame/.signing/rost-upload.p12 \
  --properties ~/integrame/android/signing.properties \
  --google-services ~/integrame/android/app/google-services.json --package fr.popsolutions.rost \
  --dev-branch develop --prod-branch main
```

### Solitaire — commande B6 + B7

Commence par ouvrir le coffre, en suivant `mobile/coffre/README.md` du dépôt
`la-cour-vivante`. Fais-le dans Cloud Shell, dans un dossier hors du dépôt, puis
supprime ce dossier à la fin. L'archive contient la clé d'importation
(`import-play/solitaire-upload.p12` et `mot-de-passe.txt`), la clé de démo et les
identifiants AdMob et RevenueCat.

```bash
cd ~/mobile-ci
D=<dossier où l'archive a été ouverte>
bash scripts/gcloud/02-setup-app.sh --app SOLITAIRE --repo la-cour-vivante \
  --keystore "$D/import-play/solitaire-upload.p12" --alias solitaire-upload \
  --password-file "$D/import-play/mot-de-passe.txt" \
  --firebase-app-id 1:XXXXXXXXXXXX:android:XXXXXXXXXXXXXXXX \
  --extra-file SOLITAIRE_DEMO_KEYSTORE_BASE64=<(base64 -w0 "$D/<chemin de la clé de démo>") \
  --extra SOLITAIRE_ADMOB_APP_ID --extra SOLITAIRE_ADMOB_REWARDED_ID \
  --extra SOLITAIRE_ADMOB_INTERSTITIAL_ID --extra SOLITAIRE_REVENUECAT_KEY \
  --dev-branch develop --prod-branch main
rm -rf "$D"
```

Les quatre `--extra` te demandent la valeur à l'écran, masquée. Les valeurs sont
dans l'archive.

---

## 4. Inventaire des secrets (Secret Manager)

Seul le compte `mobile-ci-builder` peut lire ces secrets, et seulement eux.

| Secret | Contenu | Utilisé par |
|---|---|---|
| `PLAY_SERVICE_ACCOUNT_JSON` | clé JSON du compte `play-publisher` (créée par `01-setup-project.sh`) | toutes les apps : Google Play et Firebase |
| `INTEGRAME_KEYSTORE_BASE64` | `.signing/rost-upload.p12` en base64 | Integrame |
| `INTEGRAME_KEYSTORE_PASSWORD` | `storePassword` de `android/signing.properties` | Integrame |
| `INTEGRAME_KEY_ALIAS` | `keyAlias` (rost-upload) | Integrame |
| `INTEGRAME_KEY_PASSWORD` | `keyPassword` | Integrame |
| `INTEGRAME_FIREBASE_APP_ID` | App ID Firebase de `fr.popsolutions.rost` (projet `rost-4d0aa`) | Integrame (testeurs) |
| `SOLITAIRE_KEYSTORE_BASE64` | clé d'importation `solitaire-upload.p12` en base64 | Solitaire (piste interne) |
| `SOLITAIRE_KEYSTORE_PASSWORD` | `mot-de-passe.txt` de l'archive | Solitaire |
| `SOLITAIRE_KEY_ALIAS` | `solitaire-upload` | Solitaire |
| `SOLITAIRE_KEY_PASSWORD` | même mot de passe (PKCS12) | Solitaire |
| `SOLITAIRE_DEMO_KEYSTORE_BASE64` | clé de démo en base64 (mot de passe `android`, imposé par `build-admob.sh`) | Solitaire (testeurs) |
| `SOLITAIRE_ADMOB_APP_ID` | `COUR_ADMOB_APP_ID` (`ca-app-pub-…~…`) | Solitaire (piste interne) |
| `SOLITAIRE_ADMOB_REWARDED_ID` | `COUR_ADMOB_REWARDED_ID` | Solitaire (piste interne) |
| `SOLITAIRE_ADMOB_INTERSTITIAL_ID` | `COUR_ADMOB_INTERSTITIAL_ID` | Solitaire (piste interne) |
| `SOLITAIRE_REVENUECAT_KEY` | `COUR_REVENUECAT_ANDROID_KEY` (`goog_…`) | Solitaire (piste interne) |
| `SOLITAIRE_FIREBASE_APP_ID` | App ID Firebase créé à l'étape B3 | Solitaire (testeurs) |

Tous ces secrets doivent exister avant le premier build de l'app : Cloud Build les
charge tous au démarrage.

Pour **changer une valeur**, relance `02-setup-app.sh … --secrets-only`. Une nouvelle
version est ajoutée et les builds utilisent toujours la dernière. ⚠️ Ne change jamais
le keystore d'une app sans décision explicite : Google Play refuse un AAB signé avec
une autre clé d'importation.

---

## 5. Ajouter une nouvelle app

1. Dans `mobile-ci`, génère les fichiers dans le dépôt de l'app :
   ```bash
   bash scripts/bootstrap.sh --repo ../mon-app --app MONAPP --package fr.exemple.monapp \
     --tech native|capacitor|expo|react-native|flutter --label "Mon app" [--flutter 3.x.y]
   ```
2. Pour une app native ou Capacitor, ajoute la lecture des variables `CI_*` dans
   `app/build.gradle` (voir `templates/gradle/SIGNATURE.md`). Expo, React Native et
   Flutter n'ont rien à modifier.
3. Pour Flutter et React Native, seule la partie Android est construite : le dossier
   `ios/` n'est jamais touché.
4. Ouvre une PR depuis une branche `ci/setup-pipeline`.
5. Suis la checklist B : app Firebase, groupe `testers`, puis
   `02-setup-app.sh --app MONAPP --repo mon-app …`.
6. Ajoute l'app au compte `play-publisher` dans la Play Console (A5).
7. Si l'app n'a jamais été envoyée sur Google Play, fais le premier envoi à la main :
   l'API refuse de créer une app.

---

## 6. Publier en production

1. Fusionne sur `main` et attends la fin du build `<app>-internal` : la version arrive
   sur la piste interne.
2. Teste cette version depuis la piste interne.
3. Pose le tag **sur ce même commit** et pousse-le :
   ```bash
   git checkout main && git pull
   git tag v1.2.0 && git push origin v1.2.0
   ```
4. Le build `<app>-production` vérifie que la piste interne contient bien le build de ce
   commit. Il le promeut ensuite en production pour **10 %** des utilisateurs, sans
   recompiler. Si `main` a bougé entre-temps, il refuse et explique pourquoi.
5. Pour élargir le déploiement : Play Console → **Production** → **Gérer le déploiement**
   → 50 %, puis 100 %.

⚠️ **Comptes développeur personnels créés après le 13 novembre 2023.** Google bloque la
production tant qu'un **test fermé** n'a pas réuni **12 testeurs pendant 14 jours d'affilée**.
La piste interne ne compte pas. Les comptes « organisation » ne sont pas concernés.

---

## 7. Retour arrière

| Situation | Que faire |
|---|---|
| Mauvaise version chez les testeurs | Dans l'app Firebase App Tester, les testeurs peuvent réinstaller une version précédente. Tu peux aussi relancer le déclencheur `<app>-testers` sur un ancien commit (☰ → Cloud Build → Déclencheurs → **Exécuter** → SHA du commit). |
| Mauvaise version sur la piste interne | Relance `<app>-internal` sur le bon commit. Comme le `versionCode` vient de l'heure du build, l'ancien code repart avec un numéro plus grand et Google Play l'accepte. |
| Mauvaise version en production | 1. Play Console → **Production** → **Arrêter le déploiement** : plus personne ne la reçoit. 2. Annule le changement sur `main` (`git revert`), attends le build interne, puis pose un nouveau tag `v1.2.1`. Les utilisateurs déjà mis à jour reçoivent la correction. |
| Déclencheur qui se lance par erreur | ☰ → Cloud Build → **Historique** → **Annuler la compilation**. |

---

## 8. Plan de test par app

À faire dans l'ordre, pour chaque app, juste après les checklists A et B.

| # | Test | Comment | Résultat attendu |
|---|---|---|---|
| 1 | Vérification Google Play **sans rien publier** | Cloud Shell : `gcloud builds triggers run <app>-internal --region=europe-west1 --branch=main --substitutions=_VALIDATE_ONLY=true` | build vert, avec « Vérification Google Play réussie (rien n'a été publié) » |
| 2 | Envoi **réel** aux testeurs Firebase | pousser un commit sur `develop`, ou `gcloud builds triggers run <app>-testers --region=europe-west1 --branch=develop` | courriel aux testeurs ; version visible dans Firebase → App Distribution |
| 3 | Envoi réel sur la piste interne | fusionner une PR sur `main` | nouvelle version dans Play Console → **Tests internes** |
| 4 | Promotion vérifiée sans rien publier | créer d'abord un tag de test sur le commit de l'étape 3 **avant** la création du déclencheur production, ou lancer à la main : `gcloud builds triggers run <app>-production --region=europe-west1 --tag=<tag existant> --substitutions=_VALIDATE_ONLY=true` | « Version … promue » en mode vérification |
| 5 | Production | uniquement sur ta décision : section 6 | 10 % des utilisateurs |

Noms des déclencheurs : `integrame-testers`, `integrame-internal`, `integrame-production`,
`la-cour-vivante-testers`, `la-cour-vivante-internal`, `la-cour-vivante-production`.

---

## 9. Quota gratuit : 2 500 minutes par mois, pour toutes les apps

Ces durées sont estimées, pas encore mesurées. La première vraie compilation les
précisera : ☰ → Cloud Build → **Historique**, colonne Durée.

| Étape d'un build | Integrame | Solitaire |
|---|---|---|
| Téléchargement des images (Android, Node, Ruby) | ~2 min | ~1,5 min |
| Node 24 + Gradle + Python | — | ~1 min |
| JS : `npm ci`, tests, build, `cap sync` | ~0,5 min | ~0,5 min (tests) |
| Gradle : dépendances (pas de cache) + compilation | ~7 min | ~7 min |
| Fastlane : installation + envoi | ~2 min | ~2 min |
| **Total par build testeurs ou interne** | **~12 min** | **~12 à 14 min** |
| Promotion en production (tag) | ~3 min | ~3 min |

Exemple de mois chargé, par app : 20 pushes sur `develop`, 6 fusions sur `main` et
2 tags, soit environ 320 à 350 minutes. **Pour les deux apps : environ 670 minutes, soit
27 % du quota.** Il faudrait environ 190 builds dans le mois pour dépasser.

Pour économiser des minutes :
- regroupe tes commits avant de pousser sur `develop` ;
- écris `[skip ci]` dans le message des commits sans importance ;
- les commits qui ne touchent que la documentation ne coûtent rien.

---

## 10. Dépannage

| Message | Cause probable |
|---|---|
| `secret … not found` / `Permission denied on secret` | secret absent, ou `02-setup-app.sh` pas lancé pour cette app |
| `The caller does not have permission` (Google Play) | `play-publisher` pas invité dans la Play Console, ou app non cochée (A5) |
| `Package not found` (Google Play) | l'app n'a jamais été envoyée à la main sur Google Play (B8) |
| `APK specifies a version code that has already been used` | impossible avec le calcul automatique : un `versionCode` est resté écrit en dur |
| `Firebase App Distribution a répondu 403` | rôle Firebase App Distribution Admin absent dans ce projet Firebase (`FIREBASE_PROJECTS` dans `config.env`) |
| `La piste interne ne contient pas le build du commit …` | le tag n'est pas sur le commit publié en interne, ou le build interne n'était pas terminé |
| `You can't rollout this release` / production refusée | test fermé à 12 testeurs exigé (section 6) |
| image `saschpe/…` refusée (`toomanyrequests`) | limite Docker Hub : relancer plus tard |

## 11. Mettre à jour mobile-ci

1. Modifie `mobile-ci`, puis change `VERSION` (par exemple `v1.1.0`).
2. Pose le tag correspondant : `git tag v1.1.0 && git push origin v1.1.0`.
3. Dans chaque app, remplace `v1.0.0` par la nouvelle version dans `cloudbuild.yaml`,
   `cloudbuild.promote.yaml` et `fastlane/Fastfile`, par une PR.

Une erreur dans `mobile-ci` ne casse donc jamais toutes les apps d'un coup.
