# Réseaux — conception et pilotage de réseaux Jouef HO (V3)

Flutter 3 (Dart 3) · Android 11+ (Galaxy Tab S5e, paysage) et Windows.

## Lancer le projet

### Option A — APK sans rien installer (recommandé)
1. Crée un dépôt GitHub (privé possible) et envoie-y le contenu de ce dossier.
2. Onglet **Actions** : le workflow **Build** démarre tout seul (ou « Run workflow »).
3. À la fin (~8 min) : run > **Artifacts** > `reseaux-android-apk` → `app-release.apk`.
   La version Windows est dans `reseaux-windows` (dossier à dézipper, lancer `reseaux.exe`).
4. Copie l'APK sur la tablette, ouvre-le, autorise « sources inconnues ».
5. Mise à jour sur place : Android refuse une APK signée par une autre clé. Sans réglage, chaque run CI utilise une clé neuve → **exporter ses plans** (menu ⋮) puis désinstaller avant d'installer. Pour une clé fixe : sur ton PC, `keytool -genkey -v -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"`, puis `base64 -w0 debug.keystore` (ou `certutil -encode` sous Windows) et colle le texte dans le secret GitHub `DEBUG_KEYSTORE_B64`.

### Option B — compiler sur ton PC Windows
1. Installe Flutter (stable) : https://docs.flutter.dev/get-started/install/windows
2. Pour l'APK : Android Studio (fournit le SDK Android). Pour Windows : Visual Studio 2022 avec « Développement Desktop en C++ ».
3. `flutter doctor` doit être vert pour la cible voulue.
4. Dans ce dossier :
   ```
   flutter create --platforms=android,windows --org fr.antoine --project-name reseaux .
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
- **Simulation** : plein écran ; colonne d'icônes à gauche : quitter (ou Échap), **plan 2D**, **3D**, **câblage**, **programmes par blocs**.
- **Courant (+ / −)** : bouton « ± » de la barre d'outils Conception. Chaque alimentation a une **polarité** (rail gauche + ou droit +, vu dans le sens du chemin). Rail + en rouge, rail − en bleu. Avec une **coupure simple** (une seule file coupée, choix gauche/droite dans le panneau), la file commune qui continue reste colorée avec son signe.
- **Rampes** : sélectionner un ou plusieurs rails (chaîne) puis « Raccorder les altitudes aux voisins » : l'altitude est reprise du voisin, et une chaîne entre deux voisins d'altitudes différentes devient une rampe régulière.
- **Infos** : configurateur NFC (PN532 sur Arduino, USB série), tags ↔ trains.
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

## V2 : 3D, câblage, programmes, NFC
- **3D** (Simulation > cube) : 1 doigt / souris = orbite (bouton « main » : déplacer), 2 doigts ou molette = zoom / déplacement, `×n` = exagération verticale (pentes), flèches = recentrer. Ponts (piles), tunnels (translucides), talus sous les voies en altitude.
- **Câblage** (Simulation > fil) : + ajoute un composant (Arduino Mega/Uno, ESP32, L298N, relais 1/2/4 voies, LED, ampoule, alim 12 V, composant personnalisé). Toucher une broche puis une autre = fil. Toucher un rail = liste de ses points électriques (bobines d'aiguillage, signal de détecteur, entrées de plaque…) ; toucher un marqueur d'alimentation = rail gauche / droit. Glisser l'en-tête d'un composant pour le déplacer. Triangle ⚠ = vérification (courts-circuits, 12 V sur E/S, broches requises non reliées, matériel non commandable).
- **Catalogue > Électrique > Points de connexion** : positions (mm, repère de la pièce), rôle, « approx. » ; par défaut un placement approximatif est utilisé.
- **Programmes** (Simulation > blocs) : palette par catégories ; toucher un emplacement « + » puis un bloc, ou maintenir un bloc pour le glisser. Toucher un paramètre pour le modifier ; toucher le libellé d'un bloc pour le sélectionner (dupliquer / supprimer). « Exécuter » simule (tension des sections, aiguillages, détecteurs à toucher pour simuler un train) ; « Code Arduino » exporte un `.ino` non bloquant (protothreads).
- **Trains (aperçu)** : un train simplifié suit les détecteurs franchis ; sa vitesse est estimée entre deux déclenchements (distance mesurée sur la voie). Rendu en 3D (bloc coloré) ; modèle prêt pour un affichage plus riche.
- **NFC** : voir `Infos`. Croquis de test PN532 (I2C, bibliothèque Adafruit PN532) fourni dans l'appli ; l'appli lit les lignes `UID:xxxxxxxx` sur le port série (Android : OTG + câble USB ; Windows : port COM).
