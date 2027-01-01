// V7.1 — Clés d'API et connexions aux comptes : dans le dossier privé de
// l'application, hors de « Documents » (souvent synchronisé avec OneDrive) et
// hors de toute sauvegarde. Les versions précédentes les laissaient dans
// Documents/Reseaux : elles sont déplacées au premier lancement.
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'storage.dart';

class Secrets {
  /// Dossier imposé par les tests.
  static Directory? dossierTest;

  static Future<Directory> dossier() async {
    final d = dossierTest ?? await getApplicationSupportDirectory();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> fichier(String nom) async => File('${(await dossier()).path}${Platform.pathSeparator}$nom');

  static Future<Map<String, dynamic>> lire() async {
    try {
      final f = await fichier('secrets.json');
      if (await f.exists()) return _objet(await f.readAsString());
    } catch (_) {
      // dossier ou fichier illisible : aucune clé
    }
    return {};
  }

  static Future<void> sauver(Map<String, dynamic> m) async =>
      (await fichier('secrets.json')).writeAsString(jsonEncode(m), flush: true);

  /// Sort de [racine] la configuration cloud et les clés de lecture en ligne.
  static Future<void> migrer({Directory? racine}) async {
    final r = racine ?? await Storage.racine();
    final sep = Platform.pathSeparator;

    final ancien = File('${r.path}${sep}cloud.json');
    if (await ancien.exists()) {
      final neuf = await fichier('cloud.json');
      if (!await neuf.exists()) await neuf.writeAsBytes(await ancien.readAsBytes(), flush: true);
      await ancien.delete();
    }

    final p = File('${r.path}${sep}parametres.json');
    if (!await p.exists()) return;
    final j = _objet(await p.readAsString());
    final cles = {
      for (final e in j.entries)
        if (e.key.startsWith('ocr_cle')) e.key: e.value
    };
    if (cles.isEmpty) return;
    await sauver({...cles, ...await lire()});
    j.removeWhere((k, _) => cles.containsKey(k));
    await p.writeAsString(const JsonEncoder.withIndent('  ').convert(j), flush: true);
  }

  static Map<String, dynamic> _objet(String s) {
    try {
      final j = jsonDecode(s);
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }
}
