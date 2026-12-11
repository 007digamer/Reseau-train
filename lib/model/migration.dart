// Migration des fichiers JSON (projets et catalogues) vers le format courant.
// V1   : projet {format: "reseau-jouef", version: 1, rails_custom, …}
//        catalogue {format: "catalogue-rails", version: 1}
// V2.0 : projet + cablage, programmes, trains, tags_nfc ; alimentation.polarite,
//        coupure.file ; catalogue : types avec section « electrique ».
// V3.0 : projet {format: "reseaux", …} ; composants orientables, fils à coudes.
// V3.2 : format 3.2 (tensions d'alimentation, sections de fiche, carte cible,
//        couleurs de fils libres, boîtier d'interrupteurs) : champs optionnels
//        avec valeurs par défaut ; migration 3.0/3.1 -> 3.2 = simple montée de version.
// V4   : format 4.0, aucun champ nouveau (3.2 -> 4.0 = montée de version).
// V4.5 : format 4.5, aucun champ nouveau.
// V1.2 : projet {format: "reseau-jouef", version_format: "1.2", …}
//        rails[].notes ajouté ; rails_custom fusionné dans definitions.
//        catalogue {format: "catalogue-rails", version_format: "1.2"}
import '../version.dart';

Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Version d'un document : "version_format" (≥ 1.2) ou "version" entier (V1).
String versionDocument(Map<String, dynamic> j) {
  final vf = j['version_format'];
  if (vf is String && vf.isNotEmpty) return vf;
  if (vf is num) return vf.toString();
  final v = j['version'];
  if (v is num) return '${v.toInt()}';
  return '1';
}

void _refuserFutur(String v) {
  if (comparerVersions(v, kVersionFormat) > 0) {
    throw FormatException(
        'Fichier au format $v, plus récent que cette application ($kVersionApp, format $kVersionFormat). Mets à jour Réseaux.');
  }
}

/// Renvoie une copie du projet au format courant (lève FormatException).
Map<String, dynamic> migrerProjet(Map<String, dynamic> source) {
  final j = Map<String, dynamic>.from(source);
  final v = versionDocument(j);
  _refuserFutur(v);
  if (comparerVersions(v, '1.2') < 0) {
    // V1 -> V1.2
    final rails = (j['rails'] is List) ? j['rails'] as List : const [];
    j['rails'] = [
      for (final r in rails) {..._m(r), 'notes': _m(r)['notes'] ?? ''}
    ];
    final defs = _m(j['definitions']);
    _m(j['rails_custom']).forEach((k, v) => defs.putIfAbsent(k, () => _m(v)));
    j['definitions'] = defs;
    j.remove('rails_custom');
    j.remove('version');
    j['migre_depuis'] = v;
  }
  if (comparerVersions(v, '2.0') < 0) {
    // 1.2 -> 2.0 : câblage, programmes, trains et tags NFC (vides) ;
    // alimentations (polarité) et coupures (file coupée) prennent leurs
    // valeurs par défaut à la lecture.
    j.putIfAbsent('cablage', () => {'composants': <dynamic>[], 'fils': <dynamic>[]});
    j.putIfAbsent('programmes', () => <dynamic>[]);
    j.putIfAbsent('trains', () => <dynamic>[]);
    j.putIfAbsent('tags_nfc', () => <dynamic>[]);
    j.putIfAbsent('migre_depuis', () => v);
  }
  // 2.0 -> 3.0 : seul l'identifiant du format change (les nouveaux champs ont
  // des valeurs par défaut).
  if (j['format'] == 'reseau-jouef') j['format'] = 'reseaux';
  if (comparerVersions(v, '3.0') < 0) j.putIfAbsent('migre_depuis', () => v);
  // 3.0/3.1 -> 3.2 : nouveaux champs absents = valeurs par défaut à la lecture.
  if (comparerVersions(v, '3.2') < 0) j.putIfAbsent('migre_depuis', () => v);
  j['version_format'] = kVersionFormat;
  return j;
}

/// Catalogue (par défaut, utilisateur ou importé) au format courant.
Map<String, dynamic> migrerCatalogue(Map<String, dynamic> source) {
  final j = Map<String, dynamic>.from(source);
  final v = versionDocument(j);
  _refuserFutur(v);
  j.remove('version');
  j['version_format'] = kVersionFormat;
  return j;
}
