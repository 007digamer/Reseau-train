# Versions

Les états antérieurs à la V7 restent dans l’historique git de `main`.

## 7.3.0 (V7.3)
- **Faller Car System 2.0.0** (extension) : choix Train | Voiture dans Conception et Simulation ; routes droites, courbes (rayon et périmètre) ou dessinées librement ; capteurs, arrêts, parkings, bifurcations, feux, barrières ; modules de logique Faller et libres ; simulation avec véhicules ; croquis Arduino (Mega, Uno, ESP32) et essai par USB.
- Les routes apparaissent estompées sur le plan des trains. Les éléments posés avec la version 1.0 sont convertis à l'ouverture.
- L'application de base gagne seulement l'interface d'extension (espace de travail, conversion, dessin de fond) ; aucun code Faller.
- Traffic-Control : durées et bornes à vérifier avec la notice. Non essayé sur matériel : vérifié par les tests automatiques.

## 7.2.0 (V7.2)
- Extensions : nouvel écran **Bibliothèque** pour les installer ou les retirer ; l'application de base reste sans elles (voir `docs/ADDONS.md`).
- Première extension, **Faller Car System** 1.0.0 : route droite et point d'arrêt à poser sur le plan. Pas encore de véhicules ni de commande.
- Les plans passent au format 7.2 : mettre à jour tous les appareils avant de synchroniser.
- Non essayé sur appareil : vérifié par les tests automatiques.

## 7.1.5 (V7.1.5)
- Éditeur du catalogue > Nouveau > « Avec une IA » : prompt à copier dans l’IA de son choix pour créer ses propres rails, et champ pour coller la réponse.

## 7.1.0 (V7.1)
- Cloud : dossiers OneDrive et Google Drive détectés sur PC, envoi en un geste sur tablette, sauvegardes en .zip ordinaire, inscription guidée avec import du fichier JSON de Google.
- Lecture en ligne : barre de progression et journal, annulation, nouvel essai et modèles de secours quand un service est saturé, écran de choix et de test des modèles, image envoyée en JPEG sans métadonnées.
- « Mes données » : où tout est rangé, export complet, ce qui quitte l'appareil.
- Confidentialité : clés et connexions sorties de `Documents`, mot de passe Wi-Fi retiré des exports sauf accord, recherche de mise à jour désactivable. Voir `PRIVACY.md`.

## 7.0.0 (V7)
- Installeur Windows sans droits administrateur et mise à jour en un clic, sans désinstaller.
- Voie de garage sur relais : coupée au repos, activée à la main dans le pilotage. Câblage existant : « Tout recâbler », et couper au moins une file à l’entrée du garage. Non essayé sur matériel.
- Android : APK arm64, à signature stable (une dernière désinstallation après export des plans).
- Sécurité : fenêtre de 10 minutes pour mettre à jour le Mega par Wi-Fi (recharger le croquis du pont), alerte sur le mot de passe par défaut, taille de synchronisation contrôlée.
- Optimisations de la simulation et de l’éditeur.
- Dépôt réorganisé, licence PolyForm Noncommercial.

## 6.x
- 6.9 : en marche arrière, le courant change de côté en simulation.
- 6.8 : voie de garage, clé Gemini gratuite, sauvegarde cloud, mise à jour du Mega par Wi-Fi.
- 6.7 : blocs au glisser-déposer, niveaux au choix, rangement du câblage.
- 6.6 : niveaux séparés.
- 6.5 : routage des fils, zones déplaçables, 3D plus fluide, tension de démarrage.
- 6.4 : un seul relais collé à la fois.
- 6.3 : fermeture des boucles.
- 6.2 : jeu des raccords réglable.
- 6.1 : noms suivant le zoom, mètre ruban.
- 6.0 : rails à l’échelle 1:1, courbes par la mesure.

## 5.x
- 5.9 : itinéraires de gare à gare, pilotage par train, extensions de câblage.
- 5.8 : incidents, mode invité, sauvegardes, synchronisation.
- 5.7 : tutoriels interactifs.
- 5.6 : réglages du croquis, lecteur NFC sur le pont ESP32.
- 5.5 : menu plein écran, sons, trains et feux en 3D.
- 5.4 : passage à niveau, carnet d’entretien.
- 5.3 : voie étroite HOe.
- 5.2 : mode auto, sons.
- 5.1 : détecteur à effet Hall.
- 5.0 : ILS, calibrage des vitesses, suivi des trains.

## 1 à 4
- 4.6 : assistant de montage, test matériel, itinéraires, feux, cantons.
- 4.5 : câblage automatique.
- 4.0 : mise en avant d’une ligne, débogage de la liaison.
- 3.x : vue 3D en volume, plaque tournante.
- 2 : câblage, polarité, simulation, NFC.
- 1 : éditeur de plan.
