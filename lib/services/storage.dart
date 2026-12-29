// Fichiers : projets, catalogue utilisateur, paramètres, migration des fichiers V1,
// export / import via le sélecteur de fichiers (Drive, clé USB OTG, etc.).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class InfoProjet {
  final String id;
  final String nom;
  final DateTime modifie;
  final int nbRails;
  final String versionFormat; // « 1 » pour un projet V1 pas encore migré
  InfoProjet(this.id, this.nom, this.modifie, this.nbRails, this.versionFormat);
}

class Storage {
  static String get _sep => Platform.pathSeparator;

  static Future<Directory> _dossier([String? sous]) async {
    final base = await getApplicationDocumentsDirectory();
    final racine = Directory('${base.path}${_sep}Reseaux');
    // PC : reprise unique du dossier des versions précédentes (sur Android, la
    // nouvelle application a un espace de stockage neuf).
    final ancien = Directory('${base.path}${_sep}ReseauJouef');
    if (!await racine.exists() && await ancien.exists()) await ancien.rename(racine.path);
    final d = sous == null ? racine : Directory('${racine.path}$_sep$sous');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Sous-dossier des données de l'application (créé au besoin).
  static Future<Directory> dossier(String sous) => _dossier(sous);

  /// V6.8 : dossier de toutes les données de l'application (sauvegarde cloud).
  static Future<Directory> racine() => _dossier();

  static Future<File> _fichierProjet(String id) async =>
      File('${(await _dossier('projets')).path}$_sep$id.json');

  static Future<List<InfoProjet>> listerProjets() async {
    final d = await _dossier('projets');
    final res = <InfoProjet>[];
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        res.add(InfoProjet(
          j['id'] as String,
          (j['nom'] as String?) ?? 'Réseau',
          DateTime.tryParse('${j['modifie']}') ?? DateTime(2000),
          (j['rails'] as List?)?.length ?? 0,
          '${j['version_format'] ?? j['version'] ?? 1}',
        ));
      } catch (_) {
        // fichier illisible : ignoré
      }
    }
    res.sort((a, b) => b.modifie.compareTo(a.modifie));
    return res;
  }

  static Future<String?> lireProjet(String id) async {
    final f = await _fichierProjet(id);
    return await f.exists() ? f.readAsString() : null;
  }

  static Future<void> sauverProjet(String id, String contenu) async {
    final f = await _fichierProjet(id);
    await f.writeAsString(contenu, flush: true);
  }

  static Future<void> supprimerProjet(String id) async {
    final f = await _fichierProjet(id);
    if (await f.exists()) await f.delete();
  }

  // --- Paramètres de l'application (thème…) ---
  static Future<File> _fichierParametres() async =>
      File('${(await _dossier()).path}${_sep}parametres.json');

  static Future<Map<String, dynamic>> lireParametres() async {
    try {
      final f = await _fichierParametres();
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> sauverParametres(Map<String, dynamic> p) async {
    try {
      await (await _fichierParametres())
          .writeAsString(const JsonEncoder.withIndent('  ').convert(p), flush: true);
    } catch (_) {
      // paramètres non critiques
    }
  }

  // --- Catalogue utilisateur (modifications, séparé du catalogue par défaut) ---
  static Future<File> _fichierCatalogueUtilisateur() async =>
      File('${(await _dossier()).path}${_sep}catalogue_utilisateur.json');

  static Future<String?> lireCatalogueUtilisateur() async {
    final f = await _fichierCatalogueUtilisateur();
    return await f.exists() ? f.readAsString() : null;
  }

  static Future<void> sauverCatalogueUtilisateur(String contenu) async =>
      (await _fichierCatalogueUtilisateur()).writeAsString(contenu, flush: true);

  static Future<void> supprimerCatalogueUtilisateur() async {
    final f = await _fichierCatalogueUtilisateur();
    if (await f.exists()) await f.delete();
  }

  // --- Fichiers V1 (lus une fois pour migration, puis archivés en .bak) ---
  static Future<File> _fichierCatalogueV1() async =>
      File('${(await _dossier()).path}${_sep}catalogue.json');
  static Future<File> _fichierBiblioV1() async =>
      File('${(await _dossier()).path}${_sep}bibliotheque_custom.json');

  static Future<String?> lireCatalogueV1() async {
    final f = await _fichierCatalogueV1();
    return await f.exists() ? f.readAsString() : null;
  }

  static Future<List<Map<String, dynamic>>?> lireBibliothequeV1() async {
    final f = await _fichierBiblioV1();
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await f.readAsString());
      return (j as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _archiver(File f) async {
    if (!await f.exists()) return;
    final bak = File(f.path.replaceAll(RegExp(r'\.json$'), '_v1.bak.json'));
    if (await bak.exists()) await bak.delete();
    await f.rename(bak.path);
  }

  static Future<void> archiverCatalogueV1() async => _archiver(await _fichierCatalogueV1());
  static Future<void> archiverBibliothequeV1() async => _archiver(await _fichierBiblioV1());

  // --- Export / import ---
  static String nomFichier(String nom) {
    final s = nom.replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_');
    return '${s.isEmpty ? 'reseau' : s}.json';
  }

  /// Renvoie le chemin choisi, ou null si annulé.
  static Future<String?> exporter(String nomFichier, String contenu) async {
    final bytes = Uint8List.fromList(utf8.encode(contenu));
    final chemin = await FilePicker.platform.saveFile(
      dialogTitle: 'Exporter',
      fileName: nomFichier,
      bytes: bytes,
    );
    if (chemin != null && !(Platform.isAndroid || Platform.isIOS)) {
      await File(chemin).writeAsBytes(bytes, flush: true);
    }
    return chemin;
  }

  /// Feuille de partage du système (Quick Share, Bluetooth, e-mail…) : écrit le
  /// fichier dans le dossier temporaire puis le propose.
  static Future<void> partager(String nomFichier, String contenu) async {
    final dossier = await getTemporaryDirectory();
    final f = File('${dossier.path}${Platform.pathSeparator}$nomFichier');
    await f.writeAsString(contenu, flush: true);
    await Share.shareXFiles([XFile(f.path, mimeType: 'text/plain')], subject: nomFichier);
  }

  static Future<String?> importer() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    if (res == null || res.files.isEmpty) return null;
    final f = res.files.first;
    if (f.bytes != null) return utf8.decode(f.bytes!, allowMalformed: true);
    if (f.path != null) return File(f.path!).readAsString();
    return null;
  }
}
