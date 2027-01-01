# Réseaux

[English](README.md) · **Français**

Concevoir, simuler et piloter un réseau de trains miniatures analogique (Jouef HO, HOe) depuis un PC Windows ou une tablette Android.

- **Concevoir** : plan à l’échelle, catalogue de rails, niveaux et rampes, vue 3D.
- **Simuler** : sections alimentées et polarité, aiguillages, câblage automatique, itinéraires, mode auto.
- **Piloter** : Arduino Uno/Mega ou ESP32 (USB ou Wi-Fi), L298N, relais, identification des trains par NFC.

## Installer

### Windows 10/11

1. Télécharger **[Reseaux-Setup.exe](https://github.com/007digamer/Reseau-train/releases/latest/download/Reseaux-Setup.exe)**.
2. Le lancer. Aucun droit administrateur requis. L’installeur n’est pas signé : au premier lancement, SmartScreen peut avertir : *Informations complémentaires → Exécuter quand même*.

Mises à jour : un bouton apparaît sur l’accueil quand une version sort. Un clic la télécharge, vérifie son empreinte SHA-256 et l’installe par-dessus. Les plans restent dans `Documents/Reseaux`.

Ancienne version MSIX : exporter ses plans, la désinstaller une dernière fois, puis utiliser l’installeur.

### Android (arm64)

Télécharger `reseaux-android.apk` depuis la [dernière publication](https://github.com/007digamer/Reseau-train/releases/latest) et l’ouvrir. Les versions suivantes s’installent par-dessus.

## Extensions

Écran d'accueil → **Bibliothèque** : installer des fonctions facultatives (la première : [Faller Car System](https://github.com/007digamer/Reseaux-FallerCarSystem-addon)). L'application de base reste sans elles. Développeurs : [docs/ADDONS.md](docs/ADDONS.md).

## Prudence

L’application commute du matériel réel. Utiliser une alimentation très basse tension isolée et limitée en courant, prévue pour les trains, jamais le secteur, et ne pas laisser un réseau en marche sans surveillance. Sauf mention contraire dans le [journal des versions](CHANGELOG.md), les fonctions matérielles ne sont vérifiées que par logiciel.

## Documentation

[Guide d’utilisation](docs/GUIDE.fr.md) · [Conception](docs/CONCEPTION.md) · [Publier une version](docs/PUBLIER.md) · [Sécurité](SECURITY.md) · [Compiler](README.md#build-it-yourself)

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md) : utilisation, modification et partage libres pour tout usage non commercial. La vente est interdite.

Projet sans lien avec Jouef, Hornby, Roco ou les autres marques citées ; leurs noms servent uniquement à identifier les pièces compatibles.
