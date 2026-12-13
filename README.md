# mobile-ci

Logique CI/CD commune des apps Android de PalexM : Google Cloud Build, Secret Manager,
Firebase App Distribution et Google Play via Fastlane. Uniquement des outils Google gratuits.

- `develop` → tests → APK signé → testeurs Firebase
- `main` → AAB signé → piste interne Google Play
- tag `v*` → promotion du même build en production à 10 %, sans recompiler

**Mode d'emploi complet : [CI-SETUP.md](CI-SETUP.md)** (checklists, secrets, ajout d'une app,
production, retour arrière, plan de test, quota).

Ce dépôt ne contient **aucun secret** : il peut être public. Les apps l'utilisent à une version
figée (fichier `VERSION`, tag git du même nom).
