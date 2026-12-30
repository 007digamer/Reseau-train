# Réseaux — dossier de conception (V3)

V1.2 : multi-sélection, positionnement précis, propriétés des rails posés, éditeur du catalogue (fichier utilisateur séparé), catalogue étendu (voie Jouef/Hornby actuelle, plaque tournante, rail de contact), Infos = fiche train NFC (à venir), Simulation plein écran, nouveau thème clair/sombre centralisé dans `lib/theme/theme.dart`. Format JSON `version_format: "1.2"`, migration automatique des fichiers V1 (`lib/model/migration.dart`).

## 1. Récapitulatif des réponses et décisions

| Thème | Réponse | Décision dans le MVP |
|---|---|---|
| Rails | Jouef (anciens à éclisses + autres), Melchior, un peu de Roco ; références et cotes non relevées | Catalogue JSON générique par marque, **toutes cotes `à_vérifier: true`, `reference: null`** |
| Types de pièces | non précisé | droit, courbe, aiguillage G/D, triple, enroulé, croisement, butoir, rail de raccordement ; TJD/plaque tournante via `chemins` libres |
| Cœur d'aiguillage | plastique en général, rarement métal | `coeur: isolant` par défaut, surcharge par rail ; avertissement si métal |
| Moteurs d'aiguillage | électriques | `commande: {type: solenoide, interface, sortie}` par aiguillage |
| Support | 3 rectangles en C | 3 rectangles éditables (cotes provisoires, `à_vérifier`) |
| Tablette | Galaxy Tab S5e, Android 11, sans stylet, paysage | Flutter, orientation paysage verrouillée, gestes au doigt |
| Version PC | souhaitée | même code, cible Windows (souris, molette, raccourcis clavier) |
| Outils | Windows, niveau intermédiaire, APK, projet complet | build APK par GitHub Actions (rien à installer) ou en local |
| Ergonomie | défauts : pan 1 doigt, zoom 2 doigts, appui long = multi-sélection, rotation libre aimantée 15°, aimantation 24 dp / 20°, grille 50/10 mm, extrémités libres en rouge, double trait + traverses | appliqués |
| Annuler | 50 actions | 50 instantanés |
| Thème / langue | sombre, français | V1.2 : clair / sombre / système, sobre (sans Material par défaut) |
| Projets | plusieurs, sauvegarde auto, export USB | liste de projets, autosave 2 s, export/import via le sélecteur Android (Drive, USB OTG) |
| Catalogue / custom | remplaçable sans recompiler ; custom dans projet + bibliothèque | import/export du catalogue ; rails custom copiés dans le projet ET la bibliothèque perso |
| Arduino | Uno/Mega en USB, ESP32 en Wi-Fi possible ; 10–16 V ; matériel flexible | liste d'`interfaces` (carte, liaison usb/wifi, adresse) ; tension min/max ; 1 alimentation = interface + sortie |
| Coupures | double par défaut | type `double`/`simple` par coupure |
| Sections | défauts | id stable `S1…`, renommables, palette auto ; grise si non alimentée ; avertissement canaux multiples ; détection des boucles de retournement |
| Capteurs | rails détecteurs, plus tard | champ `capteurs: []` réservé |

Points incertains signalés : cotes de toutes les pièces, dimensions du support, compatibilité file_picker avec les futures versions de Flutter (bornée à 10.x).

## 2. Technologie
**Flutter (Dart 3).** Un seul code pour la tablette Android et Windows ; rendu 2D accéléré (CustomPainter, tracés mis en cache par type de rail) fluide même avec plusieurs centaines de pièces ; gestes multitouch natifs ; et la 3D de la future simulation pourra s'ajouter (flutter_scene / three_js) sans changer de langage. Dépendances : `path_provider`, `file_picker`, `usb_serial`, `window_manager`, `url_launcher`.

## 3. Modèle de données
Unités : mm et degrés ; repère x → droite, y → bas, cap horaire.

```
Catalogue (JSON)                     Projet (JSON « reseaux » 3.0)
TrackDef ─┬─ chemins[] ─ TrackPath   ├─ niveaux[]        {id, nom, altitude_mm}
          │   (droit L | courbe R,A) ├─ support         {à_vérifier, rectangles[]}
          ├─ connecteurs[] (déduits) ├─ rails[]  RailInstance
          ├─ etats[[chemins actifs]] │     {id R12, def, x, y, cap, niveau,
          └─ coeur, connecteur,      │      altitudes{conn:mm}, ouvrage aucun|pont|tunnel,
             à_vérifier, reference   │      etat, coeur?, commande{type, interface, sortie}, notes}
                                     ├─ coupures[]      {id C3, type double|simple, Emplacement}
Emplacement = {rail, connecteur}     ├─ alimentations[] {id A1, interface, sortie, Emplacement}
           ou {rail, chemin, t mm}   ├─ sections[]      {id S2, nom, couleur, rails[], segments[], alimentations[]}
                                     ├─ interfaces[]    {id I1, carte uno|mega|esp32, liaison usb|wifi, adresse}
                                     ├─ electrique      {tension_alimentation_V{min,max}}
                                     ├─ definitions{} (copie des types utilisés ; ex-rails_custom)
                                     ├─ capteurs[] (réservé), compteurs{}
                                     └─ graphe (dérivé, pour la simulation) :
                                          noeuds[]  {id R12.c1, x, y, z, cap, relie_a}
                                          aretes[]  {id R12.p0, de, vers, longueur, rayon, pente_pourcent,
                                                     ouvrage, etats_actifs, actif, segments[{t0,t1,section}]}
                                          connexions[] {a, b, coupure}
```

- **Connexions** : recalculées géométriquement (extrémités à < 1 mm, caps opposés à 3° près), jamais saisies.
- **Sections** : union-find sur les segments électriques (un chemin coupé en son milieu donne plusieurs segments) ; les coupures cassent les liens ; les chemins d'une même pièce partageant une extrémité sont reliés (cœur plastique = branches alimentées). L'identifiant d'une section est conservé d'un calcul à l'autre par recouvrement maximal des segments.
- **Boucle de retournement** : union-find avec parité des files (gauche/droite) ; un cycle impair non coupé par des coupures doubles = court-circuit signalé.
- **Niveaux/pentes** : altitude par extrémité (défaut = niveau), pente calculée par chemin, ponts/tunnels par rail, avertissement si deux extrémités jointes ont des altitudes différentes.

## 4. UX de l'écran Conception
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ ←  Mon réseau            [Conception] Simulation  Infos         ↶  ↷  ⋮      │
├────┬───────────────────────────────────────────────────────┬─┬──────────────┤
│ ➤  │  grille 10/50 mm, support en C (orange = à vérifier)   │›│ Catalogue    │
│ ✂  │                                                        │ │ [+ custom]   │
│ ⚡ │      ══════╗          ◯ poignée de rotation            │ │ Tous Jouef   │
│────│            ║ ballast coloré par section                 │ │ Melchior Roco│
│ ⟲  │   ●  extrémité libre (rouge)   ▌coupure   ⚡A1 → S2      │ │ Perso        │
│ ⟳  │                                                        │ │ DROIT        │
│ 🗑  │ ┌ Propriétés ────────────┐                             │ │  ═ Droit     │
│────│ │ R12 — Aiguillage gauche │                             │ │ COURBE       │
│ ⛶  │ │ Niveau ▾  Altitudes c0..│                             │ │  ◜ Courbe R1 │
│ ☰  │ │ Ouvrage  Position  Cœur │                             │ │ AIGUILLAGE…  │
│ 🎨 │ │ Moteur  Interface Sortie│                             │ │              │
│ ⚠3 │ │ ⟲ ⟳ ⇄ 🗑               │                             │ │              │
│    │ └─────────────────────────┘                             │ │              │
│    │ 42 rails · 5 sections · 9,3 m · 1 px = 2,1 mm · aide   │ │              │
└────┴───────────────────────────────────────────────────────┴─┴──────────────┘
```

## 6. Prochaines étapes
1. Mesurer chaque pièce (longueur, rayon, angle, déviation des aiguillages, angle du croisement) et corriger `catalogue.json` ; idem pour le support.
2. Poser le réseau réel, placer coupures et alimentations, vérifier les sections et l'absence d'avertissement « boucle de retournement ».
3. Onglet Infos : lecture d'un tag NFC → fiche du train (la liste des pièces est passée dans le menu ⋮).
4. Simulation : parcours du `graphe` (arêtes actives selon l'état des aiguillages), trains virtuels, protocole série (USB) / UDP (Wi-Fi) vers Uno/Mega/ESP32 : commande `SECTION id PWM sens`, `AIG id position`.
5. Rails détecteurs (`capteurs`), puis rendu 3D de la simulation à partir des altitudes.

## 7. V2 (format 2.0)
Ajouts au JSON (migration automatique 1.2 → 2.0, ancien contenu intact) : `cablage {composants, fils}`, `programmes [{id, nom, carte, scripts[{blocs}]}]`, `trains`, `tags_nfc`, `Alimentation.polarite` (`g`/`d`), `Coupure.file` (`gauche`/`droite`, coupure simple), `RailInstance.params`, catalogue `electrique` (points de connexion).
- **Courant** (`logic/courant.dart`) : identité géométrique des files par parité de connecteurs ; graphe (segment, file) coupé aux coupures (double : deux files ; simple : la file choisie) ; chaque alimentation impose + / − ; conflits signalés.
- **Câblage** : bornes = broche de composant / point électrique de rail / borne g|d d'alimentation. `reseau_electrique.dart` déduit le matériel (sections → canal L298N, bobines → relais / pont en H / E/S, détecteurs → entrées, plaques → moteur). `cablage_validation.dart` : matrice de compatibilité des types de broches, courts-circuits directs et par nœud, broches requises.
- **Simulation** (`sim_engine.dart`) : scripts = coroutines (générateurs Dart) reprises à chaque pas ; mêmes sémantiques que le code généré (script déclenché non relancé tant qu'il tourne). `arduino_codegen.dart` : protothreads (switch/`__LINE__`), détecteurs INPUT_PULLUP actifs bas, front montant / descendant, L298N (EN = vitesse, IN1/IN2 = sens), relais actif bas par défaut.
- **3D** (`view3d/`) : maillage de triangles projeté en perspective, tri des triangles, un `drawVertices` ; aucune dépendance.
- **NFC** : PN532 sur Arduino, protocole texte `OK:` / `ERR:` / `UID:`. `usb_serial` (Android), `flutter_libserialport` (ordinateur).
- **Limites connues** : pas de pilotage temps réel de l'Arduino depuis l'appli (exports seulement) ; trains = aperçu ; plaque tournante commandée en durée (pas de capteur de position) ; boucles de retournement signalées comme court-circuit si non isolées.

## 8. V3 (format 3.0)
- Application « Réseaux » (paquet `reseaux`, identifiant `fr.antoine.reseaux`) ; plans « reseau-jouef » toujours lus.
- 3D : `view3d/projection.dart` (caméra, couches, découpage au plan proche, cadrage automatique).
- Câblage : coudes enregistrés (`Fil.points`), `ComposantInstance.rotation`, routage orthogonal (`logic/routage.dart`), 16 V alternatif distinct du continu.
- Pilotage : protocole texte (`logic/protocole.dart`), `services/liaison.dart` (USB / TCP), croquis généré (`logic/firmware.dart`). Détecteurs non gérés par le pilotage direct.
- NFC : `logic/presence_tag.dart` (ouverture à l'arrivée seulement, retrait après 2,5 s sans lecture), fiches `fiches/<UID>.json` (`services/fiches.dart`).
- Avertissements structurés (`logic/alertes.dart`), table réglable (`screens/table_screen.dart`).
- Vérification : GitHub Actions (analyse, tests, builds APK et Windows, compilation des croquis par arduino-cli).

## 9. V3.1 (format 3.0 inchangé)
- NFC : `Liaison` ne ferme plus le port USB quand la carte se tait (cause du redémarrage toutes les ~5 s : la réouverture remet l'Uno à zéro via DTR) ; compteur de redémarrages spontanés ; croquis PN532 avec délai d'attente I2C (AVR) et relance du lecteur.
- Aiguillages : commande par appui long (`EditorCanvas.surAppareilLong`, `Vue3D.surAppareilLong`, `EditorController.appareilSous`, `appareilSousEcran`) ; `Materiel.voiesAiguillage` masque les voies de relais qui ne servent qu'à l'impulsion de bobine.
- Lumières : `SimSession.commanderToutesLumieres`, interrupteur dans `SimulationView`.
- 3D : `view3d/modeles3d.dart` (lames, cœur, boîtier, plaque, traverses), détail (traverses) dessiné sous `kDistDetail`, projection sans allocation et sans triangles hors écran.


## V5.1
- Détecteur posé : capteur au choix, « ILS / contact » ou « Hall KY-035 » (champ JSON `capteur: "ky035"`). Le KY-035 est lu en analogique (écart au repos mesuré au démarrage, seuil `SEUIL` dans le croquis) ; entrées A0–A5 (Uno, A0–A3 utiles avec le PN532), A0–A15 (Mega), GPIO 32–39 (ESP32).
- PN532 : RSTO sur D4 (Uno, Mega) au lieu de D3 ; ESP32 inchangé. Sans tag, le lecteur est revérifié toutes les 5 s.

## V5.2 — mode auto, sons, profil en long

- Simulation, bouton ▶ « Mode auto et sons » : Marche, Gares, Trains, Sons.
- Arrêt en gare : détecteur associé à la gare, sinon position estimée (train calibré).
- Une commande manuelle sur la section d'un train reprend la main ; « Tout arrêter » coupe le mode auto.
- Sons : voix française de l'appareil, klaxons synthétisés, fichiers importés (non exportés avec le projet).
- 3D : raccords de pente adoucis ; voie en hauteur sur tablier et piliers, sans remblai.

## V5.3 — voie étroite HOe (format 5.3)
Champ `ecartement` (`HO` par défaut, `HOe` = 9 mm) sur les types de rails et les trains. HO et HOe ne se raccordent jamais : sections et circuits séparés ; le câblage automatique donne au HOe ses propres L298N et alimentation. Catalogue : 7 rails Jouef HOe (V60…V85, plusieurs cotes provisoires), 8 rails Roco H0e (322xx, 324xx).

## V5.4 — passage à niveau et carnet d'entretien (format 5.4)
Passage à niveau posé dans Conception, avec des détecteurs de chaque côté : fermé par le premier côté touché, rouvert après l'autre (délai réglable, réouverture de secours). Commande `PN <id> <0|1>` ; impulsions servo générées par le croquis, sans la bibliothèque Servo (qui prendrait un timer PWM). Carnet d'entretien : distance et temps estimés quand la carte est connectée, rappel tous les n mètres. Onglet NFC renommé « Trains ».

## V5.6 — réglages du croquis et PN532 sur le pont ESP32 (format 5.6)
- Dialogue « Croquis de pilotage » en 4 onglets : Réglages, Câblage, Code, Aide. Mode simple par défaut (carte, NFC, pont) ; interrupteur « Réglages avancés » : Wi-Fi (point d'accès ou box, SSID, mot de passe, port, IP fixe), sécurité et temps (impulsion, repos, chien de garde, débit), fonctions incluses (boutons, lumières, feux, passages, détecteurs, MP3, messages DBG), broches et temps du PN532. Chaque réglage a une icône ⓘ.
- PN532 sur l'ESP32 du pont : l'ESP32 lit le tag et envoie lui-même `OK:PN532`, `UID:…`, `LIBRE` à l'application ; l'Arduino ne porte plus le lecteur. Attente de tag 100 ms sur le pont (la lecture bloque le relais série), tampon série 1024 octets.
- Mode « box » : la carte rejoint le Wi-Fi (IP fixe facultative) ; sans réponse en 15 s, point d'accès de secours « Reseaux ».
- Modèle : `lib/model/options_croquis.dart` (JSON `electrique.croquis`, seules les valeurs modifiées sont écrites). Génération : `genererFirmware(..., opt:)` et `croquisPontEsp32(opt:, nfc:)`. Aide, câblage déduit, guide et dépannage : `lib/logic/aide_croquis.dart`.
- Non testé sur matériel : seuls la génération, les tests et la compilation CI (arduino-cli) sont vérifiés.

## V5.7 — tutoriels interactifs en français (format 5.7, aucun champ nouveau)
- Écran d'accueil : deux boutons, **Tutoriel : prise en main** et **Tutoriel : guide complet** (la prise en main est aussi dans le menu ⋮ d'un réseau).
- **Visites guidées sur l'écran réel** (`lib/tutoriel/visite.dart`, `ancres.dart`, `visites_contenu.dart`) : l'écran s'assombrit, l'élément à utiliser est cerclé d'un cadre lumineux et une bulle l'explique. Étapes « Touche… » : la zone éclairée laisse passer le toucher et la visite avance seule dès que le geste est détecté ; le reste de l'écran est bloqué. Si l'utilisateur n'est pas au bon endroit (autre onglet, plein écran, menu fermé, panneau de pilotage fermé ou sur un autre onglet…), une étape « POUR CONTINUER » éclaire d'abord le bouton qui y mène. Boutons Précédent / Passer / Suivant, croix pour quitter.
- **Prise en main** (`visiteBase()`, ~19 étapes) : ouvrir un réseau → Simulation → menu → pilotage (Conduire, TOUT ARRÊTER, onglets, Carte) → aiguillage (appui long) → lignes → mode auto → quitter.
- **Guide complet** (`guide_flottant.dart`) : fenêtre flottante comme le débogage (déplaçable, redimensionnable, réductible en pastille). Arborescence à gauche, chapitre à droite avec fil d'Ariane, Précédent / Suivant. Chaque chapitre qui a une visite (`kVisitesChapitre`) affiche **« Me montrer à l'écran »** : la fenêtre se masque pendant la visite et revient à la fin. `ouvrirGuide('chapitre.sous')` ouvre sur un chapitre.
- **Ancres** : `AncreTuto('id', child: …)` enveloppe un widget pour qu'une visite le retrouve (identifiant unique à la fois) ; `enregistrerAncreDyn` pour un élément calculé (aiguillage du plan). `id#k/n` = k-ième de n segments. Les notifiers `tutoOnglet`, `tutoPlein`, `tutoPilotage` donnent l'écran courant (`contexteActuel()`).
- Contenu : `contenu_tutoriel.dart` (guide, blocs **gras** géré) et `visites_contenu.dart` (visites). Ajouter une visite : une entrée dans `kVisitesChapitre`.
- Tests : `test/v57_test.dart` (intégrité du contenu et des visites, voile / blocage / avance automatique, détours, ancres, bouton « Me montrer à l'écran », guide). Non compilé ni exécuté localement : vérification par la CI ; **non essayé sur la tablette**.

## V6.8 — voie de garage, clé gratuite, sauvegarde cloud, mise à jour Wi-Fi (format 6.8)

- **Voie de garage** (`logic/garage.dart`) : section alimentée en cul-de-sac (≤ 1,5 m) ou marquée à la main
  (Pilotage › Traction) ; arrêt progressif en 3 s au plus vers le heurtoir.
- **Documents** : lecture en ligne avec une clé Google Gemini gratuite (ou Claude, payant).
- **Sauvegarde cloud** (`services/cloud/`) : bouton « Cloud » de l'accueil. Google Drive, OneDrive, dossier
  OneDrive du PC ou fichier unique. Seuls les fichiers modifiés sont envoyés ; les clés ne sortent pas de l'appareil.
- **Mise à jour du Mega par Wi-Fi** (`services/televersement.dart`) : STK500v2 à travers le pont ESP32
  (port TCP de commande + 1). Fils : GPIO18 → diode → RX0 (+ 10 kΩ vers 5 V), TX0 → diviseur → GPIO19, GPIO23 → diode → RESET.
