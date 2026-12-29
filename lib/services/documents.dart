// V6.7 — Stockage des documents : images copiées dans « documents » et index
// JSON à côté.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../model/document.dart';
import 'storage.dart';

class DepotDocuments extends ChangeNotifier {
  DepotDocuments({Directory? dossier}) : _dossier = dossier;
  static final DepotDocuments instance = DepotDocuments();

  Directory? _dossier;
  List<DocumentNotice> documents = [];
  bool _charge = false;

  Future<Directory> _racine() async => _dossier ??= await Storage.dossier('documents');

  String chemin(PageDocument p) => '${_dossier!.path}${Platform.pathSeparator}${p.fichier}';

  Future<File> _index() async => File('${(await _racine()).path}${Platform.pathSeparator}index.json');

  Future<void> charger() async {
    if (_charge) return;
    final f = await _index();
    if (await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        documents = [
          for (final e in j['documents'] as List) DocumentNotice.fromJson(Map<String, dynamic>.from(e as Map))
        ];
      } catch (_) {
        // Index illisible : on le met de côté plutôt que de l'écraser.
        await f.rename('${f.path}.illisible');
      }
    }
    _charge = true;
    notifyListeners();
  }

  /// V6.8 : relit l'index (après une restauration).
  Future<void> recharger() async {
    _charge = false;
    documents = [];
    await charger();
  }

  Future<void> sauver() async {
    final f = await _index();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'documents': [for (final d in documents) d.toJson()]}), flush: true);
    await tmp.rename(f.path);
    notifyListeners();
  }

  /// Copie l'image et l'ajoute comme page de [d].
  Future<PageDocument> ajouterPage(DocumentNotice d, String source) async {
    final racine = await _racine();
    final ext = RegExp(r'\.[A-Za-z0-9]{1,5}$').firstMatch(source)?.group(0)?.toLowerCase() ?? '.jpg';
    final p = PageDocument('${d.id}_${DateTime.now().microsecondsSinceEpoch}$ext');
    await File(source).copy('${racine.path}${Platform.pathSeparator}${p.fichier}');
    d.pages.add(p);
    return p;
  }

  DocumentNotice nouveau(String titre) {
    final d = DocumentNotice('D${DateTime.now().microsecondsSinceEpoch}', titre);
    documents.insert(0, d);
    return d;
  }

  Future<void> supprimer(DocumentNotice d) async {
    documents.remove(d);
    await sauver();
    for (final p in d.pages) {
      final f = File(chemin(p));
      if (await f.exists()) await f.delete();
    }
  }

  Future<void> supprimerPage(DocumentNotice d, PageDocument p) async {
    d.pages.remove(p);
    await sauver();
    final f = File(chemin(p));
    if (await f.exists()) await f.delete();
  }
}
