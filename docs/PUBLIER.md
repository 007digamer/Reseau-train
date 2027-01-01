# Publier une version

1. Mettre le même numéro dans `pubspec.yaml` (`version: X.Y.Z+N`, N toujours croissant) et `lib/version.dart`.
2. Ajouter une section `## X.Y.Z` dans `CHANGELOG.md`.
3. Pousser sur `main`. Le workflow **Build** teste, construit et crée la publication `vX.Y.Z` (rien si elle existe déjà).

Les applications installées proposent alors la mise à jour.

## Clé Android (à faire une seule fois)

Android n’installe une mise à jour que si elle est signée par la même clé.

1. Créer la clé :
   `keytool -genkeypair -keystore debug.keystore -storepass android -keypass android -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"`
2. L’encoder : `base64 -w0 debug.keystore`
3. Dépôt → *Settings → Secrets and variables → Actions* → secret `ANDROID_KEYSTORE_B64`.
4. Garder une copie privée. Ne jamais la mettre dans le dépôt.

Sans ce secret, l’APK n’est pas joint à la publication. Si le secret est ajouté après coup : *Actions → Build → Run workflow* sur `main`, l’APK est ajouté à la publication existante.

## Identifiants cloud intégrés (facultatif, une seule fois)

Avec ces secrets (*Settings → Secrets and variables → Actions*), le bouton « Connecter » de l’application demande seulement un code :

| Secret | Valeur |
|---|---|
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | client Google « TV et appareils à saisie limitée » |
| `MICROSOFT_CLIENT_ID` | ID d’application Entra (flux clients publics autorisés) |

Puis publier une nouvelle version. **Ces valeurs se retrouvent dans les fichiers publiés** : n’importe qui peut les extraire et consommer le quota de ton projet (jamais lire tes fichiers), et l’écran d’autorisation Google montre l’adresse d’assistance du projet.
