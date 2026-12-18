# Réseaux — conception et pilotage de réseaux Jouef HO (V4.6)

Flutter 3 (Dart 3) · Android 11+ (Galaxy Tab S5e, paysage) et Windows.

## Lancer le projet

### Option A — APK sans rien installer (recommandé)
1. Crée un dépôt GitHub (privé possible) et envoie-y le contenu de ce dossier.
2. Onglet **Actions** : le workflow **Build** démarre tout seul (ou « Run workflow »).
3. À la fin (~8 min) : run > **Artifacts** > `reseaux-android-apk` → `app-release.apk`.
   La version Windows est dans `reseaux-windows` (dossier à dézipper, lancer `reseaux.exe`). Si Windows affiche « appareil non sécurisé » : double-clic sur `Debloquer.cmd` (dans le dossier) puis relancer — ou, mieux, installation signée (ci-dessous).
   **Installation Windows signée (usage perso, recommandé)** : une seule fois, sur ton PC, `tool/windows/Creer-Certificat.ps1` crée ton certificat personnel ; colle les deux valeurs affichées dans les secrets GitHub `WINDOWS_PFX_B64` et `WINDOWS_PFX_PASSWORD`. Le CI produit alors `reseaux-windows-msix` : lance `Installer-Reseaux.ps1` (clic droit → Exécuter avec PowerShell) sur chaque PC, il fait confiance à ton certificat puis installe l'appli.
   **Synchro tablette ↔ PC** : accueil → « Synchroniser (Wi-Fi) » (même réseau Wi-Fi, code à 6 chiffres). Des sauvegardes automatiques sont gardées (« Sauvegardes »).
   **Mode invité** : menu ⋮ d'un réseau → « Mode invité » ; sortie par appui long de 3 s sur le cadenas.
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
- **Nouveau réseau** : après le nom, réglage de la table (rectangles en mm, glissables ; modèle en C par défaut). Ensuite : menu ⋮ > « Table du réseau… ».
- **Simulation** : s'ouvre en plein écran (2D / 3D, barres Android masquées) avec 3 boutons flottants : commandes, 2D/3D, quitter. Hors plein écran : plan, 3D, câblage, programmes.
- **Avertissements** (icône de la barre d'outils) : liste par rubrique et gravité ; toucher une ligne cadre et fait clignoter l'élément.
- **Courant (+ / −)** : bouton « ± » de la barre d'outils Conception. Chaque alimentation a une **polarité** (rail gauche + ou droit +, vu dans le sens du chemin). Rail + en rouge, rail − en bleu. Avec une **coupure simple** (une seule file coupée, choix gauche/droite dans le panneau), la file commune qui continue reste colorée avec son signe.
- **Rampes** : sélectionner un ou plusieurs rails (chaîne) puis « Raccorder les altitudes aux voisins » : l'altitude est reprise du voisin, et une chaîne entre deux voisins d'altitudes différentes devient une rampe régulière.
- **NFC** : lecture continue tant que l'onglet est ouvert ; un tag qui arrive ouvre sa fiche (titre, histoire, informations, images, liens), enregistrée par UID. « Avancé » : câblage PN532 Arduino / ESP32, croquis, journal, export / import des fiches.
- Sauvegarde automatique (2 s) ; menu ⋮ : export/import JSON, table, niveaux, interfaces, liste des pièces, éditeur du catalogue, thème clair/sombre.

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

## 3D, câblage, programmes
- **3D** : rails en volume (ballast en profil, traverses de près), aiguillages à deux états (lames fermée/écartée, cœur, boîtier avec tringle et voyant), plaque tournante (fosse, moyeu, pont orienté). 1 doigt = orbite (bouton « main » : déplacer), 2 doigts ou molette = zoom / déplacement, double toucher ou flèches = recentrer, `×n` = exagération verticale.
- **Câblage** : + ajoute un composant (cartes, L298N, relais, boutons, LED, ampoule, alim 12 V continu, alim **16 V alternatif** pour les aiguillages). Glisser un composant pour le déplacer, bouton pivoter (ou R) pour 90°. Toucher une broche puis une autre = fil (toucher le fond pose un coude). Fil sélectionné : glisser coudes et segments, appui long / double toucher = ajouter, appui long sur un coude / clic droit = supprimer, couleur au choix.
- **Catalogue > Électrique > Points de connexion** : positions (mm, repère de la pièce), rôle, « approx. ».
- **Programmes** : liste continue de blocs, une couleur par catégorie ; « Code Arduino » exporte un `.ino` non bloquant (boutons physiques compris).

## Nouveautés V5.7
- **Tutoriels interactifs** (écran d'accueil) : **Prise en main** = visite guidée *sur l'écran réel* (cadre lumineux sur le bouton à toucher, la visite avance quand tu fais le geste, et te montre le chemin si tu es au mauvais endroit) ; **Guide complet** = fenêtre flottante à arborescence (démarrer, conception, simulation, câblage, blocs, trains / NFC, matériel, gestes), avec un bouton « Me montrer à l'écran » par chapitre.

## Nouveautés V4.6
- **Montage** (Câblage → icône livre) : fils à cocher un à un ; **liste de matériel** avec alimentations et longueurs de fil estimées.
- **Pilotage** : itinéraires, feux 3 couleurs (posés sur le plan, toucher = rouge forcé, appui long = réglage), détecteurs simulables, anti-collision par cantons, **test du matériel**.
- **Extensions 74HC595** ajoutées par « Auto » quand les broches manquent (OE à la masse, MR au 5 V).
- **Débogage** : fenêtre flottante sur tous les écrans (menu ⋮ ou bouton terminal).
- **Surlignage** des voies désactivable (pastille en bas du plan).
- **Pont ESP32** : composants sur l'Arduino, Wi-Fi par ESP32. Croquis de pilotage → « Wi-Fi par pont ESP32 » → « Croquis ESP32… ». Diviseur 1 kΩ / 2 kΩ obligatoire sur Arduino TX → ESP32 GPIO16 ; Mega : TX1 18 / RX1 19 ; Uno : D1 / D0 (à débrancher pour téléverser). Dans l'appli : liaison Wi-Fi.
- **Après mise à jour, téléverser à nouveau le croquis.**

## Câblage automatique (V4.5)

Simulation → Câblage → bouton **Auto** : ajoute les composants manquants et les fils (voies, aiguillages, plaques, détecteurs, lampes, boutons). Si des fils existent, choix entre « Garder et compléter » et « Tout recâbler ». Un aperçu précède l'application ; « Annuler » revient en arrière en une fois. Le câblage manuel reste identique.

## Simulation (V4.5)
- **Débogage** (bouton terminal) : tout ce qui est envoyé (TX) ou reçu (RX) par la carte, alertes (commande non envoyée, erreur, redémarrage), filtres, copie et envoi manuel d'une commande (ex. `AIG R1 1`).
- **Appui long** sur un aiguillage ou une plaque : refusé avec un message si l'appareil n'est pas câblé (relais + moteur, ou boîtier Jouef pour les aiguillages).
- **Mise en avant d'une ligne** : pastilles en bas à gauche (dès deux sections alimentées), ou toucher une voie (plan ou 3D), ou toucher « Section … » dans le pilotage. Les autres lignes sont estompées ; « Toutes » ou toucher à côté rétablit.
- **Appui long sur un aiguillage** (plan ou 3D) = position suivante ; sur une plaque tournante = choix de la voie. Le panneau de pilotage n'a plus de sélecteur d'aiguillage.
- **Relais d'aiguillage** : le relais n'envoie qu'une impulsion de 16 V alternatif (200 ms) sur la bobine ; ses voies n'apparaissent donc plus comme relais libres (panneau, blocs « relais » ignorés avec avertissement).
- **Interrupteur « Lumières »** (en bas à droite du plan / de la 3D) : allume ou éteint toutes les lampes câblées.

## Pilotage réel
1. Câblage dans l'appli, puis panneau de commandes > croquis de pilotage ; le téléverser (Mega/Uno/ESP32). Avec lecteur NFC : bibliothèques « Adafruit PN532 » et « Adafruit BusIO ».
2. USB (câble OTG) ou Wi-Fi ESP32 (réseau `Reseaux`, mot de passe `trains1234`, 192.168.4.1:3333 ; modifiables en tête du croquis).
3. Sécurités : impulsions d'aiguillage 200 ms, arrêt de la traction sans nouvelle de l'appli pendant 3 s. Carte muette en USB : le port reste ouvert (pas de réouverture, donc pas de redémarrage de l'Uno) ; un redémarrage spontané est compté et signalé (alimentation ?).
4. Un croquis de programme par blocs remplace le croquis de pilotage : l'appli ne pilote plus la carte tant qu'il est téléversé.
