// Catalogue des types de rails = catalogue par défaut (embarqué, lecture seule)
// + fichier utilisateur séparé (types modifiés, dupliqués ou créés).
// Une entrée utilisateur de même id remplace celle du catalogue par défaut ;
// « réinitialiser » supprime l'entrée utilisateur.
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../services/storage.dart';
import '../version.dart';
import 'migration.dart';
import 'track_def.dart';

String _canon(dynamic v) {
  if (v is Map) {
    final cles = v.keys.map((e) => '$e').toList()..sort();
    return '{${cles.map((k) => '${jsonEncode(k)}:${_canon(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(_canon).join(',')}]';
  if (v is num && v == v.roundToDouble()) return v.toInt().toString();
  return jsonEncode(v);
}

/// Vrai si deux définitions JSON sont équivalentes (ordre des clés ignoré).
bool memesDefinitions(Map<String, dynamic> a, Map<String, dynamic> b) =>
    _canon(a) == _canon(b);

List<Map<String, dynamic>> _entrees(String contenu, String quoi) {
  final j = jsonDecode(contenu);
  if (j is! Map || j['rails'] is! List) {
    throw FormatException('$quoi : objet avec une liste « rails » attendu');
  }
  final m = migrerCatalogue(Map<String, dynamic>.from(j));
  return [
    for (final e in m['rails'] as List)
      if (e is Map) Map<String, dynamic>.from(e)
  ];
}

class Catalogue {
  Catalogue._(this.rails, this.erreurs, this.defaut, this.utilisateur, this.remarque)
      : parId = {for (final r in rails) r.id: r};

  final List<TrackDef> rails;
  final Map<String, TrackDef> parId;
  final List<String> erreurs;
  final Map<String, Map<String, dynamic>> defaut;
  final Map<String, Map<String, dynamic>> utilisateur;
  final String remarque;

  static const String chemin = 'assets/catalogue/catalogue.json';
  static String? _defautCache;

  bool estModifie(String id) => utilisateur.containsKey(id) && defaut.containsKey(id);
  bool estPerso(String id) => utilisateur.containsKey(id) && !defaut.containsKey(id);
  bool existe(String id) => parId.containsKey(id);

  /// Construit le catalogue fusionné. Les entrées invalides sont ignorées
  /// et listées dans [erreurs] ; une structure invalide lève FormatException.
  static Catalogue construire(String defautJson, String? utilisateurJson) {
    final erreurs = <String>[];
    final jd = jsonDecode(defautJson);
    final remarque = jd is Map ? '${jd['remarque'] ?? ''}' : '';
    final defaut = <String, Map<String, dynamic>>{};
    for (final e in _entrees(defautJson, 'Catalogue par défaut')) {
      final id = e['id'];
      if (id is String && id.isNotEmpty) defaut.putIfAbsent(id, () => e);
    }
    final util = <String, Map<String, dynamic>>{};
    if (utilisateurJson != null) {
      try {
        for (final e in _entrees(utilisateurJson, 'Catalogue utilisateur')) {
          final id = e['id'];
          if (id is String && id.isNotEmpty) util[id] = e;
        }
      } catch (ex) {
        erreurs.add('Fichier utilisateur illisible, ignoré : $ex');
      }
    }
    final rails = <TrackDef>[];
    void ajouter(Map<String, dynamic> j, bool perso) {
      try {
        rails.add(TrackDef.fromJson(j, custom: perso));
      } catch (ex) {
        erreurs.add('$ex');
      }
    }

    for (final e in defaut.entries) {
      final u = util[e.key];
      ajouter(u ?? e.value, false);
    }
    for (final e in util.entries) {
      if (!defaut.containsKey(e.key)) ajouter(e.value, true);
    }
    return Catalogue._(rails, erreurs, defaut, util, remarque);
  }

  static Future<String> _lireDefaut() async =>
      _defautCache ??= await rootBundle.loadString(chemin);

  /// Charge le catalogue ; migre au passage les fichiers V1 (catalogue
  /// personnalisé complet, bibliothèque de rails custom) vers le fichier
  /// utilisateur V1.2.
  static Future<Catalogue> charger() async {
    final d = await _lireDefaut();
    await _migrerFichiersV1(d);
    return construire(d, await Storage.lireCatalogueUtilisateur());
  }

  static Future<void> _migrerFichiersV1(String defautJson) async {
    final ancienCat = await Storage.lireCatalogueV1();
    final biblio = await Storage.lireBibliothequeV1();
    if (ancienCat == null && biblio == null) return;
    final defaut = <String, Map<String, dynamic>>{
      for (final e in _entrees(defautJson, 'Catalogue par défaut'))
        if (e['id'] is String) e['id'] as String: e
    };
    final util = <String, Map<String, dynamic>>{};
    final existant = await Storage.lireCatalogueUtilisateur();
    if (existant != null) {
      try {
        for (final e in _entrees(existant, 'Catalogue utilisateur')) {
          if (e['id'] is String) util[e['id'] as String] = e;
        }
      } catch (_) {}
    }
    void integrer(Map<String, dynamic> e) {
      final id = e['id'];
      if (id is! String || id.isEmpty || util.containsKey(id)) return;
      final dd = defaut[id];
      // Les champs informatifs ajoutés en V1.2 (gamme, note, source) ne
      // comptent pas : une entrée V1 restée d'origine n'est pas « modifiée ».
      Map<String, dynamic> sansInfos(Map<String, dynamic> m) =>
          Map.of(m)..removeWhere((k, _) => const ['gamme', 'note', 'source'].contains(k));
      if (dd != null && memesDefinitions(sansInfos(dd), sansInfos(e))) return;
      util[id] = e;
    }

    if (ancienCat != null) {
      try {
        _entrees(ancienCat, 'Catalogue V1').forEach(integrer);
      } catch (_) {}
    }
    biblio?.forEach(integrer);
    await Storage.sauverCatalogueUtilisateur(_serialiser(util.values));
    if (ancienCat != null) await Storage.archiverCatalogueV1();
    if (biblio != null) await Storage.archiverBibliothequeV1();
  }

  static String _serialiser(Iterable<Map<String, dynamic>> rails,
          {String format = 'catalogue-utilisateur'}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': format,
        'version_format': kVersionFormat,
        'application': '$kNomApp $kVersionApp',
        'rails': rails.toList(),
      });

  /// Catalogue complet (défaut + modifications) pour l'export.
  String exporterFusion() => const JsonEncoder.withIndent('  ').convert({
        'format': 'catalogue-rails',
        'version_format': kVersionFormat,
        'application': '$kNomApp $kVersionApp',
        'remarque': remarque,
        'rails': [for (final r in rails) r.json],
      });

  Future<Catalogue> _ecrire(Map<String, Map<String, dynamic>> util) async {
    if (util.isEmpty) {
      await Storage.supprimerCatalogueUtilisateur();
    } else {
      await Storage.sauverCatalogueUtilisateur(_serialiser(util.values));
    }
    return construire(await _lireDefaut(),
        util.isEmpty ? null : _serialiser(util.values));
  }

  /// Enregistre un type (modifié ou nouveau). Lève FormatException si invalide.
  /// Un type redevenu identique au catalogue par défaut est réinitialisé.
  Future<Catalogue> enregistrerType(Map<String, dynamic> json) async {
    final d = TrackDef.fromJson(json);
    final util = Map<String, Map<String, dynamic>>.of(utilisateur);
    final dd = defaut[d.id];
    if (dd != null && memesDefinitions(dd, json)) {
      util.remove(d.id);
    } else {
      util[d.id] = json;
    }
    return _ecrire(util);
  }

  Future<Catalogue> reinitialiserType(String id) async {
    final util = Map<String, Map<String, dynamic>>.of(utilisateur)..remove(id);
    return _ecrire(util);
  }

  /// Supprime un type créé par l'utilisateur (les projets qui l'utilisent
  /// gardent sa copie dans « definitions »).
  Future<Catalogue> supprimerType(String id) => reinitialiserType(id);

  Future<Catalogue> reinitialiserTout() => _ecrire({});

  /// Importe un catalogue : chaque entrée différente du défaut va dans le
  /// fichier utilisateur. Renvoie (catalogue, nb entrées retenues, erreurs).
  Future<(Catalogue, int, List<String>)> importer(String contenu) async {
    final util = Map<String, Map<String, dynamic>>.of(utilisateur);
    final erreurs = <String>[];
    var n = 0;
    for (final e in _entrees(contenu, 'Catalogue importé')) {
      try {
        final d = TrackDef.fromJson(e);
        final dd = defaut[d.id];
        if (dd != null && memesDefinitions(dd, e)) {
          util.remove(d.id);
        } else {
          util[d.id] = e;
          n++;
        }
      } catch (ex) {
        erreurs.add('$ex');
      }
    }
    return (await _ecrire(util), n, erreurs);
  }

  /// Identifiants de [contenu] qui remplaceraient un type différent déjà présent.
  List<String> idsRemplaces(String contenu) => [
        for (final e in _entrees(contenu, 'Catalogue importé'))
          if (parId[e['id']] != null && !memesDefinitions(parId[e['id']]!.json, e))
            '${e['id']}'
      ];

  /// Identifiant libre dérivé de [base] (pour dupliquer / créer).
  String idLibre(String base) {
    final b = base.replaceAll(RegExp(r'[^A-Za-z0-9_]+'), '_').toLowerCase();
    var id = b;
    var n = 2;
    while (parId.containsKey(id) || defaut.containsKey(id) || utilisateur.containsKey(id)) {
      id = '${b}_$n';
      n++;
    }
    return id;
  }
}
