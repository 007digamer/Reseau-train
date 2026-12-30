# Sécurité / Security

**Signaler un problème** : onglet *Security* du dépôt → *Report a vulnerability* (privé) ; si le bouton n’existe pas, ouvrir une *issue* sans détails sensibles. Seule la dernière version est corrigée.
**Report an issue**: repository *Security* tab → *Report a vulnerability* (private); if unavailable, open an issue without sensitive details. Only the latest version is fixed.

## Limites connues

- **Pont ESP32** : le port de commande (3333) n’a pas d’authentification ; toute personne sur le même Wi-Fi peut piloter le réseau. Changer le mot de passe par défaut (`trains1234`) et ne pas utiliser un Wi-Fi public. La mise à jour du Mega par Wi-Fi n’est acceptée que 10 minutes après la mise sous tension.
- **Clés et jetons** (Gemini, Claude, cloud) : enregistrés en clair dans `Documents/Reseaux/parametres.json`. Si *Documents* est synchronisé (OneDrive…), ils le sont aussi. Ne pas partager ce fichier. Les sauvegardes cloud de l’application les retirent.
- **Synchronisation Wi-Fi** : protégée par un code à 6 chiffres, sans chiffrement. Réseau de confiance uniquement.
- **Installeur** non signé. La mise à jour intégrée vérifie l’empreinte SHA-256 annoncée par GitHub ; elle protège contre un fichier abîmé, pas contre un compte GitHub compromis (activer la double authentification).
- **Services externes** : au démarrage, l’application demande à GitHub la dernière version. La lecture de documents en ligne et la sauvegarde cloud envoient des données au service choisi.

## Known limits (summary)

No authentication on the ESP32 command port; API keys stored in plain text in `Documents/Reseaux/parametres.json`; Wi-Fi sync is unencrypted; installer is unsigned; the app contacts GitHub at start-up to look for updates.
