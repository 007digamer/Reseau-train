# V5.9 — itinéraires gare à gare, invité sobre, pilotage par train, extensions Uno (branche `v5.9`, base V5.8)

**État de vérification.** Développé sans pouvoir compiler localement (pas de Flutter dans l'environnement) : tout a été validé par la **CI GitHub — analyse + ~280 tests (dont `v59_test.dart`, `v59_extensions_test.dart`) : verte** (android, windows, croquis ; Rendu3D vert ; windows-msix en cours à la rédaction). Corrigé grâce à la CI : identifiants non ASCII (`poses`), `IntrinsicWidth` du soulignement invité, `SwitchListTile` dans le panneau câblage, 2 tests ajustés. Vérification locale en plus : logique du protocole Mega ↔ Uno (relais, I2C, datation par âge) en C++ avec une carte simulée. **Rien n'est testé sur le circuit réel ni sur la tablette** : tout ce qui touche au matériel est « à vérifier sur le circuit réel ».

## Livré
1. **Windows** : rien à coder (Kaspersky + moniteur d'applications désactivé).
2. **Itinéraires gare à gare** : un itinéraire = suite de **gares** (2 ou plus), arrêt/attente/vitesse par étape, mode une fois / boucle / aller-retour, chemin le plus court ou le moins d'aiguillages, départ maintenant / à l'heure / sur détecteur, reroutage si bloqué (sinon attente). **Les aiguillages se règlent seuls** (un à la fois, jamais sous un train). Le planificateur (Dijkstra) calcule le chemin et les positions. Horaires V5.2 : toujours dans l'onglet Gares, appliqués aussi aux trains en mission. **Mode auto = promenade au hasard** (réglable : « Promenade au hasard », probabilité d'arrêt). Anciens itinéraires (par positions) : toujours là, éditeur « ancien ».
3. **Mode invité** = simulation plein écran sans fenêtres de débogage ni choix de train ; trains existants à choisir, pas d'ajout/suppression/édition ; aiguillages, feux, auto, itinéraires conservés. **Sortie : appui long 3 s sur la ligne de texte (soulignement qui grandit)** dans le menu en haut à droite.
4. **Synchronisation** : découverte automatique (UDP, port 8766) des appareils dont l'appli attend ; puces cliquables remplissent l'adresse ; saisie manuelle conservée.
5. **Feux de signalisation −30 %** (rayon).
6. **Extensions Uno** (voir ci-dessous).
7. **Pilotage par train** (onglet Conduire → « Trains ») : vitesse = tension du rail, sens = polarité, arrêt, préréglages, « Libérer ». Le train occupe sa section de tête, anticipe 150 mm devant et couvre son corps ; avertissements (section devant occupée, même section qu'un autre, freiné car canton suivant occupé).
8. **Itinéraire évite le train conduit à la main** : sections/rails occupés exclus du planificateur ; si la route est bloquée → reroutage sinon attente ; anti-collision freine le train manuel avec avertissement.

### Extensions Uno (item 6)
- **Carte d'extension** : sur une carte Arduino du Câblage, interrupteur « Carte d'extension », liaison **Série** (Serial1–3 du Mega) ou **I2C** (adresse 8–119), mixables. L'Uno porte relais / ILS / signaux (broches ~18 par Uno).
- **Protocole** : le Mega relaie chaque commande reçue aux extensions ; les extensions n'émettent que des lignes `ETAT …` ; les événements de détecteur sont envoyés avec leur **âge** et datés par le Mega avec sa propre horloge (mesure de vitesse entre 2 ILS cohérente). I2C : le Mega interroge toutes les 20 ms (esclave Uno : file d'entrée/sortie). Un élément inconnu du Mega répond `OK` (il peut appartenir à une extension).
- **Zones** (bouton rectangle de la barre du Câblage) : rectangle autour d'un groupe de composants, nom, couleur, position/taille numériques, « Entourer des composants… », **sections desservies**. Une carte appartient à la zone où elle est posée. Le câblage auto fait **une passe par carte** : l'extension ne câble que les composants de sa zone et les éléments des sections choisies ; le Mega fait le reste ; les modules ajoutés pour une extension sont rangés dans sa zone (la zone grandit si besoin). Sans extension : comportement d'avant, inchangé.
- Contrôles (avertissements dans la vérification du câblage et le dialogue du croquis) : port/adresse en double, Serial1 vs pont ESP32, 0x24 = NFC, liaison série avec un Uno comme carte principale, extension hors zone, zone trop chargée, sections communes à deux zones. Le dialogue du croquis propose un croquis par carte ; la liste de matériel mentionne les liaisons ; **alimentation des Uno : à décider par toi** (notée dans la liste).

## Comment tester
- **CI** : lancer le workflow, lire les erreurs d'analyse/tests en premier (probables : API supposées dans les tests, voir plus bas).
- Itinéraire : Gares ≥ 2 → Itinéraires → Nouveau (par gares) → Lancer en simulation : le train va de gare en gare, aiguillages réglés seuls ; boucle/aller-retour ; bloquer un chemin → reroutage ou attente.
- Auto : « Promenade au hasard » → les trains errent ; le décocher → ancien comportement.
- Invité : lancer, vérifier l'absence de débogage / sélection de train, sortir par appui long 3 s.
- Synchro : deux appareils, l'un « Attend » : l'autre le voit sans taper l'IP.
- Pilotage par train : conduire un train, lancer un itinéraire avec un autre, vérifier l'évitement.
- Extensions : Câblage → carte Uno → « Carte d'extension » ; zone autour des composants + sections ; « Auto » ; croquis du Mega et de l'Uno (téléverser l'Uno **sans le fil RX/0** en mode série).
- **À vérifier sur le circuit réel** : liaisons série/I2C Mega ↔ Uno (croisement TX/RX, masses, résistances de tirage I2C), délai de relais, datation des ILS, suffisance du 5 V pour les Uno, comportement des L298N (1 sortie par section, sans relais), position estimée par moyennes entre 2 ILS.

## Écarts à connaître
- Horaires V5.2 par gare restent dans l'onglet Gares (ils s'appliquent aussi aux missions) — non déplacés dans Itinéraires.
- Mode auto : promenade au hasard **par défaut** (désactivable).
- Invité : si plusieurs trains sont posés, le lancement d'un itinéraire demande lequel.
- Un élément inconnu répond `OK` côté Mega (au lieu de `ERR:element inconnu`) quand il y a des extensions.
- Extension I2C : file de sortie de 256 octets, une ligne `ETAT` est perdue si elle déborde (l'état se redemande par `ETATS`).
- Pas de glisser de zone à la main sur le plan : position/taille numériques ou « Entourer… ».

## Limites des tests
La datation des ILS d'extension par leur âge (code du croquis) n'est couverte que par la simulation C++ locale, pas par un test Dart (aucun ILS dans le plan de test d'extension).

## Fichiers
Nouveaux : `lib/logic/{planificateur,parcours,extensions}.dart`, `lib/logic/sim_missions.dart`, `lib/logic/sim_pilotage.dart`, `lib/screens/{itineraires_ui,invite_ui}.dart`, `lib/cablage/zones_ui.dart`, `test/v59_test.dart`, `test/v59_extensions_test.dart`. Modifiés : `model/{automatismes,horaires,cablage}.dart`, `logic/{auto_trains,sim_session,autocablage,firmware,arduino_codegen,montage,cablage_validation}.dart`, `services/synchro.dart`, `screens/{synchro_ui,automatismes_ui,auto_ui,panneau_pilotage,simulation_view,projet_screen,dialogue_firmware}.dart`, `cablage/{cablage_view,cablage_painter,autocablage_ui}.dart`, `editor/layout_painter.dart`. Supprimé : `invite_view.dart`.
