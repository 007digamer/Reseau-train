# Réseaux — conception de réseaux Jouef HO (V1.2)

Flutter 3 (Dart 3) · Android 11+ (Galaxy Tab S5e, paysage) et Windows.

## Lancer le projet

### Option A — APK sans rien installer (recommandé)
1. Crée un dépôt GitHub (privé possible) et envoie-y le contenu de ce dossier.
2. Onglet **Actions** : le workflow **Build** démarre tout seul (ou « Run workflow »).
3. À la fin (~8 min) : run > **Artifacts** > `reseaux-android-apk` → `app-release.apk`.
   La version Windows est dans `reseaux-windows` (dossier à dézipper, lancer `reseau_jouef.exe`).
4. Copie l'APK sur la tablette, ouvre-le, autorise « sources inconnues ».
5. Mise à jour sur place : Android refuse une APK signée par une autre clé. Sans réglage, chaque run CI utilise une clé neuve → **exporter ses plans** (menu ⋮) puis désinstaller avant d'installer. Pour une clé fixe : sur ton PC, `keytool -genkey -v -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"`, puis `base64 -w0 debug.keystore` (ou `certutil -encode` sous Windows) et colle le texte dans le secret GitHub `DEBUG_KEYSTORE_B64`.

### Option B — compiler sur ton PC Windows
1. Installe Flutter (stable) : https://docs.flutter.dev/get-started/install/windows
2. Pour l'APK : Android Studio (fournit le SDK Android). Pour Windows : Visual Studio 2022 avec « Développement Desktop en C++ ».
3. `flutter doctor` doit être vert pour la cible voulue.
4. Dans ce dossier :
   ```
   flutter create --platforms=android,windows --org fr.antoine --project-name reseau_jouef .
   dart run tool/nommer_app.dart    # nom affiché « Réseaux »
   flutter pub get
   flutter test
   flutter build apk --release      # -> build/app/outputs/flutter-apk/app-release.apk
   flutter run -d windows           # version PC
   ```
   `flutter create .` génère uniquement les dossiers `android/` et `windows/` manquants ; il ne touche pas à `lib/`.

## Utilisation
- **Ajouter** : toucher une pièce du catalogue (elle s'accroche à l'extrémité libre du rail sélectionné) ou la glisser sur le plan.
- **Sélection** : toucher un rail. **Rectangle** : glisser dans le vide (gauche → droite : rails entièrement contenus ; droite → gauche : rails touchés). **Multi-sélection** : appui long, puis toucher = ajouter / retirer (PC : Maj ou Ctrl + clic).
- **Groupe** : glisser = déplacer ; poignée ou 2 doigts = tourner autour du centre ; dupliquer (Ctrl+D), supprimer. Tout est annulable.
- **Position précise** : panneau Propriétés → X, Y (mm), angle (°), boutons ±1/±10 mm et ±1/±15°, « Aller à… ». Repère d'un rail seul : extrémité c0 ou centre. **Aimantation** : bouton aimant (Alt maintenu = suspendue).
- **Rail posé** : niveau, altitude, pente, pont/tunnel, position d'aiguillage, cran de plaque tournante, cœur, moteur, notes.
- **Vue** : outil « déplacer la vue » ou 2 doigts ; PC : molette = zoom, clic droit/milieu glissé = déplacer.
- **Clavier** : Ctrl+Z / Ctrl+Y, Suppr, R / Maj+R (±15°), [ ] (±1°), flèches (±1 mm, Maj ±10 mm), Ctrl+A, Ctrl+D, Échap.
- **Coupures / alimentations** : outils ciseaux et éclair, toucher une jonction ou un rail ; glisser un marqueur pour le déplacer.
- **Simulation** : plein écran sans barre ; sortie par le rond en haut à gauche, Échap ou retour. **Infos** : fiche train par tag NFC (à venir).
- Sauvegarde automatique (2 s) ; menu ⋮ : export/import JSON, support, niveaux, interfaces, liste des pièces, éditeur du catalogue, thème clair/sombre.

## Corriger les cotes du catalogue
Menu ⋮ > **Éditeur du catalogue** (ou bouton crayon du panneau Catalogue) : modifier un type, en dupliquer, en créer (formulaire ou JSON brut, aperçu en direct). Les changements sont enregistrés dans `catalogue_utilisateur.json`, séparé du catalogue par défaut embarqué ; « Réinitialiser » revient aux valeurs par défaut. Export / import du catalogue complet depuis l'éditeur.
Champs : `id` (unique, figé après création), `marque`, `gamme`, `nom`, `reference` (vide si inconnue), `gabarit` + cotes, `coeur` (`isolant`/`metal`/`sans_objet`), `connecteur`, `capteur` (`contact`/`detection`), `alimentation`, `à_vérifier`, `note` (ce qui manque), `source`.

Gabarits : `droit(longueur)`, `courbe(rayon, angle, cote)`, `aiguillage(longueur, rayon, angle, cote)`,
`aiguillage_triple(longueur, rayon, angle)`, `aiguillage_courbe(rayon, angle, rayon2, angle2, cote)`, `croisement(longueur, angle)`, `butoir(longueur)`,
`plaque_tournante(diametre, diametre_fosse, pas, sorties)` — voie d'index i au cap 180° + i × pas ; une seule voie alimentée à la fois (celle du pont).

Forme libre (pièce spéciale, TJD…) : remplacer `gabarit` par `chemins` :
```json
{ "id": "special", "marque": "Jouef", "nom": "Pièce spéciale",
  "chemins": [
    { "type": "droit", "longueur": 222 },
    { "type": "courbe", "rayon": 600, "angle": 15, "sens": "droite" },
    { "type": "droit", "x": 0, "y": -50, "cap": 0, "longueur": 100, "fin_fermee": true }
  ],
  "etats": [[0], [1, 2]], "noms_etats": ["droit", "dévié"] }
```
Repère local : x vers la droite, y vers le bas, cap en degrés (horaire). Les extrémités qui coïncident (±0,5 mm) deviennent un même connecteur.
