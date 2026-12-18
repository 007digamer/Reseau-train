// V5.8 : sauvegardes automatiques des réseaux. Un instantané est pris à
// l'ouverture d'un réseau, puis au plus toutes les 15 minutes quand il change,
// et avant toute opération risquée (import, suppression, synchronisation,
// restauration). Les 30 plus récents sont gardés, par réseau, dans le dossier
// « sauvegardes » à côté des réseaux : ils survivent à la suppression d'un
// réseau, qui peut ainsi être récupéré.
import 'dart:convert';
import 'dart:io';

import 'storage.dart';

class InfoSauvegarde {
  final String projetId;
  final String fichier;
  final String chemin;
  final DateTime date;
  final String motif;
  final int taille;
  const InfoSauvegarde(this.projetId, this.fichier, this.chemin, this.date, this.motif, this.taille);

  String get libelleMotif => switch (motif) {
        'ouverture' => 'à l\'ouverture',
        'auto' => 'automatique',
        'avant-import' => 'avant un import',
        'avant-suppression' => 'avant une suppression',
        'avant-synchro' => 'avant une synchronisation',
        'avant-restauration' => 'avant une restauration',
        _ => motif,
      };
}

// ------------------------------------------------------------ politique (pure)

String _2(int n) => n.toString().padLeft(2, '0');

/// « 20261218-142530_auto.json »
String nomFichierSauvegarde(DateTime d, String motif) {
  final m = motif.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\-]+'), '');
  return '${d.year}${_2(d.month)}${_2(d.day)}-${_2(d.hour)}${_2(d.minute)}${_2(d.second)}_${m.isEmpty ? 'auto' : m}.json';
}

/// Date et motif d'après le nom de fichier ; null si le nom n'est pas le nôtre.
(DateTime, String)? lireNomSauvegarde(String nom) {
  final r = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})_([a-z0-9\-]+)\.json$').firstMatch(nom);
  if (r == null) return null;
  int g(int i) => int.parse(r.group(i)!);
  return (DateTime(g(1), g(2), g(3), g(4), g(5), g(6)), r.group(7)!);
}

/// Noms à supprimer pour ne garder que les [garder] plus récents.
List<String> aSupprimer(List<String> noms, {int garder = 30}) {
  final valides = noms.where((n) => lireNomSauvegarde(n) != null).toList()..sort();
  return valides.length <= garder ? const [] : valides.sublist(0, valides.length - garder);
}

/// Une sauvegarde automatique est due : jamais deux en moins de [intervalle].
bool sauvegardeDue(DateTime? derniere, DateTime maintenant, {Duration intervalle = const Duration(minutes: 15)}) =>
    derniere == null || maintenant.difference(derniere) >= intervalle;

// ------------------------------------------------------------ fichiers

class Sauvegardes {
  static final Map<String, DateTime> _derniere = {};
  static String get _sep => Platform.pathSeparator;

  static Future<Directory> _dossier(String id) => Storage.dossier('sauvegardes$_sep$id');

  /// Sauvegarde automatique : instantané seulement si le réseau a changé depuis
  /// la dernière sauvegarde et si l'intervalle est écoulé ([force] : à
  /// l'ouverture, sans attendre). Retourne vrai si un fichier a été écrit.
  static Future<bool> auto(String id, String contenu, {bool force = false, String motif = 'auto'}) async {
    final maintenant = DateTime.now();
    if (!force && !sauvegardeDue(_derniere[id], maintenant)) return false;
    return _ecrire(id, contenu, motif, maintenant, sauterSiIdentique: true);
  }

  /// Sauvegarde demandée avant une opération risquée.
  static Future<void> sauvegarder(String id, String contenu, {String motif = 'manuel'}) async {
    await _ecrire(id, contenu, motif, DateTime.now(), sauterSiIdentique: false);
  }

  static Future<bool> _ecrire(String id, String contenu, String motif, DateTime t,
      {required bool sauterSiIdentique}) async {
    try {
      final d = await _dossier(id);
      final fichiers = [
        await for (final f in d.list())
          if (f is File && lireNomSauvegarde(f.uri.pathSegments.last) != null) f
      ]..sort((a, b) => a.path.compareTo(b.path));
      if (sauterSiIdentique && fichiers.isNotEmpty && await fichiers.last.readAsString() == contenu) {
        _derniere[id] = t;
        return false;
      }
      var nom = nomFichierSauvegarde(t, motif);
      // Deux sauvegardes dans la même seconde : la seconde suivante.
      while (File('${d.path}$_sep$nom').existsSync()) {
        t = t.add(const Duration(seconds: 1));
        nom = nomFichierSauvegarde(t, motif);
      }
      await File('${d.path}$_sep$nom').writeAsString(contenu, flush: true);
      _derniere[id] = DateTime.now();
      for (final n in aSupprimer([...fichiers.map((f) => f.uri.pathSegments.last), nom])) {
        final f = File('${d.path}$_sep$n');
        if (await f.exists()) await f.delete();
      }
      return true;
    } catch (_) {
      return false; // une sauvegarde qui échoue ne doit jamais gêner le travail
    }
  }

  /// Sauvegardes d'un réseau, ou de tous (réseaux supprimés compris), la plus récente d'abord.
  static Future<List<InfoSauvegarde>> lister({String? id}) async {
    final res = <InfoSauvegarde>[];
    try {
      final racine = await Storage.dossier('sauvegardes');
      final dossiers = id != null
          ? [Directory('${racine.path}$_sep$id')]
          : [
              await for (final e in racine.list())
                if (e is Directory) e
            ];
      for (final d in dossiers) {
        if (!await d.exists()) continue;
        final pid = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
        await for (final f in d.list()) {
          if (f is! File) continue;
          final nom = f.uri.pathSegments.last;
          final l = lireNomSauvegarde(nom);
          if (l == null) continue;
          res.add(InfoSauvegarde(pid, nom, f.path, l.$1, l.$2, await f.length()));
        }
      }
    } catch (_) {
      // dossier illisible : liste vide
    }
    res.sort((a, b) => b.date.compareTo(a.date));
    return res;
  }

  static Future<String?> lire(InfoSauvegarde i) async {
    try {
      return await File(i.chemin).readAsString();
    } catch (_) {
      return null;
    }
  }

  /// Nom du réseau d'après le contenu d'une sauvegarde.
  static String nomDe(String contenu) {
    try {
      final j = jsonDecode(contenu);
      if (j is Map && j['nom'] is String) return j['nom'] as String;
    } catch (_) {}
    return 'Réseau';
  }
}
