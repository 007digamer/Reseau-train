# Confidentialité / Privacy

L’application n’a ni compte, ni serveur, ni publicité, ni mesure d’audience de son auteur.
*No account, no server, no ads and no analytics from the author.*

| Quand / When | Vers / To | Données / Data |
|---|---|---|
| Démarrage (désactivable dans « Mes données ») / Start-up (can be turned off) | GitHub | demande de la dernière version, adresse IP / latest-version request, IP address |
| Écran « Bibliothèque » (à l'ouverture) / Add-on library (when opened) | GitHub | liste des extensions et dernière version, adresse IP / add-on list and latest version, IP address |
| « Relire en ligne (IA) » | Google Gemini ou Anthropic | la page choisie, en JPEG sans métadonnées / the chosen page, metadata stripped. Gemini free tier: Google may use it to improve its products |
| Sauvegarde cloud / Cloud backup | ton Drive ou OneDrive / your Drive or OneDrive | éléments cochés, jamais les clés / ticked items, never keys |
| Synchronisation, ESP32 | réseau local / local network | plans, commandes (non chiffré / unencrypted) |
| Image d’une fiche par adresse web / Image by URL | le site de l’image / that site | adresse IP / IP address |
| Lecture hors ligne Android / Offline OCR | Google (ML Kit) | statistiques d’utilisation, pas l’image / usage metrics, not the image |

Où sont les données : bouton **Mes données** à l’accueil (Windows : `Documents\Reseaux` ; clés dans `%APPDATA%`).
