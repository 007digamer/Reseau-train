// Version de l'application et du format de fichier.
// À incrémenter à chaque livraison (V1.2, V1.3, V2…), avec « version » dans
// pubspec.yaml et kVersionNumero.
const String kNomApp = 'Réseaux';
const String kVersionApp = 'V7.3';

/// Même version, au format des publications (voir pubspec.yaml et mise_a_jour.dart).
const String kVersionNumero = '7.3.0';

/// Version du format JSON des projets et des catalogues.
/// 7.3 : aucun champ nouveau (ateliers d'extension).
/// 7.2 : données des extensions (« addons »), facultatives.
/// 7.0 : aucun champ nouveau (voies de garage sur relais).
/// 6.9 : aucun champ nouveau (courant inversé en marche arrière).
/// 6.8 : voies de garage marquées à la main (voies_de_garage).
/// 6.7 : zones « auto » créées par le rangement du câblage.
/// 6.6 : aucun champ nouveau (niveaux séparés).
/// 6.5.3 : aucun champ nouveau (blocs : éléments situés sur le plan).
/// 6.5 : aucun champ nouveau (routage des fils, étiquettes, zones déplaçables).
/// 6.4 : un seul relais à la fois (un_seul_relais dans les réglages du croquis).
/// 6.3 : aucun champ nouveau (fermer les boucles).
/// 6.2 : jeu des raccords (jeu_jonction_mm).
/// 6.1 : aucun champ nouveau (noms qui suivent le zoom, mètre ruban).
/// 6.0 : aucun champ nouveau (échelle 1:1, assistant courbe).
/// 5.8 : réglages de conduite (progressivité, ralentissements) et presets de vitesse par train.
/// 5.7 : aucun champ nouveau (tutoriels : prise en main et guide complet).
/// 5.6 : réglages du croquis à téléverser (Wi-Fi, temps, fonctions, PN532 sur le pont ESP32).
/// 5.4 : passages à niveau, carnet d'entretien des trains.
/// 5.3 : écartement HO / HOe des rails et des trains.
/// 5.2 : mode auto / horaires et réglages des sons.
/// 5.1 : type de capteur d'un détecteur posé (ILS ou Hall KY-035).
/// 5.0 : trains (vitesses apprises par tronçon, sens, marche arrière).
/// 4.6 : itinéraires, feux, cantons, tests du matériel, fils montés.
/// 4.5 : aucun champ nouveau (câblage automatique).
/// 4.0 : aucun champ nouveau (V4 : mise en avant d'une ligne, optimisations).
/// 3.2 : tensions d'alimentation, sections libres des fiches NFC, carte cible
/// de pilotage, couleurs de fils personnalisées, boîtier d'interrupteurs.
const String kVersionFormat = '7.2';

/// Compare deux versions « majeur.mineur » : <0, 0 ou >0.
int comparerVersions(String a, String b) {
  List<int> p(String v) =>
      v.split('.').map((e) => int.tryParse(e.trim()) ?? 0).toList();
  final pa = p(a), pb = p(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
