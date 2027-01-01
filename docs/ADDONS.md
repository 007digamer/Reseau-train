# Extensions (« addons »)

## Principe

Flutter compile l'application : elle ne peut pas charger de code Dart après installation. Une extension est donc **compilée avec l'application**, et chaque version publiée existe en plusieurs variantes :

| Fichier publié | Contenu |
|---|---|
| `Reseaux-Setup.exe`, `reseaux-android.apk` | application de base |
| `Reseaux-Setup-faller.exe`, `reseaux-android-faller.apk` | avec l'extension Faller |

**Bibliothèque** (écran d'accueil) : « Installer » ou « Retirer » télécharge la variante voulue, de la version actuelle ou plus récente, et l'installe par-dessus (même mécanisme que les mises à jour ; les plans ne sont pas touchés). Les mises à jour suivantes gardent les mêmes extensions. Sans extension, l'application reste légère.

## Où est quoi

| Élément | Emplacement |
|---|---|
| Interface des extensions (`kApiAddons`) | `lib/addons/api.dart` |
| Extensions compilées (réécrit à la composition) | `lib/addons/installes.dart` |
| Éléments posés sur un plan | `lib/addons/elements.dart` |
| Catalogue de la bibliothèque | `addons/catalogue.json` |
| Composition | `tool/composer.dart` |
| Code d'une extension | son propre dépôt GitHub public |

## Dépôt d'une extension

```
addon.json        {"id", "nom", "version", "api", "dependances": {"paquet": "^1.0.0"}}
lib/addon.dart    Addon creerAddon()
lib/…             imports relatifs entre eux, « package:reseaux/… » vers l'application
test/…            (facultatif) importent package:reseaux/addons/installes/<id>/…
assets/…          (facultatif) lus sous assets/addons/<id>/…
```

`id` : `[a-z][a-z0-9_]{1,23}`, définitif (noms de fichiers publiés et plans).

## Interface V1

Une extension **étend** `Addon` et déclare des `TypeElement` (taille en mm, extrémités raccordables, fonction de dessin). L'application gère la pose (bouton « pièce de puzzle » dans Conception), la sélection, le déplacement, l'accroche des extrémités, la rotation, la duplication, la suppression, annuler / rétablir et l'enregistrement. Les éléments apparaissent aussi sur le plan en Simulation.

Pas encore en V1 : vue 3D, vues par niveaux, sélection multiple ou par rectangle d'éléments, niveaux/altitude, réglages d'un élément, simulation et pilotage. Les comportements (V2) seront de nouveaux membres de `Addon`.

Une extension peut importer le reste de l'application, mais seul `api.dart` est stable : ce qui manque doit y être ajouté plutôt que contourné.

## Compatibilité

- Ajout à l'interface avec valeur par défaut : `kApiAddons` inchangé. Membre supprimé ou modifié : incrémenter `kApiAddons` ; le composeur refuse les extensions non adaptées.
- Les données d'un plan sont dans `addons.<id>` (JSON brut, format 7.2). Une application sans l'extension les **conserve** et signale le nombre d'éléments masqués. Champs inconnus conservés.
- Ne jamais renommer un `id` d'extension ou de type. Une extension qui change ses données lit aussi les anciennes (`addons.<id>.version`).
- Les applications antérieures à la 7.2 refusent les plans au format 7.2 : mettre à jour tous les appareils avant de synchroniser.

## Publier

1. Valider le code dans le dépôt de l'extension (`addon.json` : nouvelle `version`).
2. Dans `addons/catalogue.json` : même `version`, et `commit` = SHA complet de ce code.
3. Monter la version de l'application (`pubspec.yaml`, `lib/version.dart`, `CHANGELOG.md`) et fusionner dans `main` : la CI teste et publie toutes les variantes.

Le code épinglé est compilé dans des fichiers distribués aux utilisateurs : le relire avant de changer `commit`. Une nouvelle extension = une entrée de plus au catalogue.

**Limite** : la CI publie toutes les combinaisons (2ⁿ). Convenable jusqu'à 2 ou 3 extensions ; au-delà, restreindre `combinaisons()` dans `tool/composer.dart`.

## Développer

```
dart tool/composer.dart --local faller=../Reseaux-FallerCarSystem-addon
flutter pub get && flutter test && flutter run -d windows
dart tool/composer.dart        # application de base
```

La composition modifie `lib/addons/installes.dart` (et `pubspec.yaml` si l'extension a des dépendances ou des fichiers) : revenir à la base avant de valider.
