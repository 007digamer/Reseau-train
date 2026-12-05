// Fiches des tags NFC : un fichier JSON par UID, commun à tous les réseaux.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../model/fiche.dart';
import '../model/trains.dart';
import 'storage.dart';

const String kPrefixeImage = 'fichier:';

abstract class DepotFiches extends ChangeNotifier {
  Future<List<FicheTag>> lister();
  Future<FicheTag?> lire(String uid);
  Future<void> sauver(FicheTag f);
  Future<void> supprimer(String uid);

  /// Copie une image dans l'appli ; retourne sa référence.
  Future<String> ajouterImage(String uid, Uint8List octets, String extension);
  Future<Uint8List?> lireImage(String reference);

  /// Toutes les fiches et leurs images dans un seul document JSON.
  Future<String> exporterTout() async {
    final fiches = await lister();
    final images = <String, String>{};
    for (final f in fiches) {
      for (final r in f.images.where((r) => r.startsWith(kPrefixeImage))) {
        final o = await lireImage(r);
        if (o != null) images[r] = base64Encode(o);
      }
    }
    return jsonEncode({
      'format': 'reseaux-fiches',
      'fiches': [for (final f in fiches) f.toJson()],
      'images': images,
    });
  }

  /// Importe un export ; une fiche locale plus récente est conservée.
  /// Retourne le nombre de fiches écrites.
  Future<int> importerTout(String contenu) async {
    final j = jsonDecode(contenu);
    if (j is! Map || j['format'] != 'reseaux-fiches') throw const FormatException('Ce n\'est pas un export de fiches');
    final images = j['images'] is Map ? j['images'] as Map : const {};
    var n = 0;
    for (final e in (j['fiches'] as List? ?? const [])) {
      final f = FicheTag.fromJson(Map<String, dynamic>.from(e as Map));
      if (f.uid.isEmpty) continue;
      final locale = await lire(f.uid);
      final date = f.modifie ?? DateTime(2000);
      if (locale != null && !date.isAfter(locale.modifie ?? DateTime(2000))) continue;
      for (var i = 0; i < f.images.length; i++) {
        final b = images[f.images[i]];
        if (b is String) {
          final ext = f.images[i].split('.').last;
          f.images[i] = await ajouterImage(f.uid, base64Decode(b), ext);
        }
      }
      await sauver(f);
      n++;
    }
    return n;
  }
}

class DepotFichiers extends DepotFiches {
  DepotFichiers([Future<Directory> Function()? dossier]) : _dossier = dossier ?? (() => Storage.dossier('fiches'));

  static final DepotFichiers instance = DepotFichiers();

  final Future<Directory> Function() _dossier;
  Future<void> _file = Future.value();

  /// Les accès disque sont faits un par un, dans l'ordre des demandes.
  Future<T> _enFile<T>(Future<T> Function() f) {
    final r = _file.then((_) => f());
    _file = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  Future<File> _fichier(String nom) async => File('${(await _dossier()).path}${Platform.pathSeparator}$nom');

  Future<FicheTag?> _charger(File f) async {
    if (!await f.exists()) return null;
    try {
      return FicheTag.fromJson(Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map));
    } catch (_) {
      return null; // fichier illisible : ignoré
    }
  }

  @override
  Future<List<FicheTag>> lister() => _enFile(() async {
        final res = <FicheTag>[];
        await for (final f in (await _dossier()).list()) {
          if (f is! File || !f.path.endsWith('.json')) continue;
          final x = await _charger(f);
          if (x != null) res.add(x);
        }
        res.sort((a, b) => (b.modifie ?? DateTime(2000)).compareTo(a.modifie ?? DateTime(2000)));
        return res;
      });

  @override
  Future<FicheTag?> lire(String uid) => _enFile(() async => _charger(await _fichier('${normaliserUid(uid)}.json')));

  @override
  Future<void> sauver(FicheTag f) {
    // Instantané immédiat : la fiche peut encore changer avant l'écriture.
    final texte = const JsonEncoder.withIndent('  ').convert(f.toJson());
    return _enFile(() async {
      final tmp = await _fichier('${f.uid}.tmp');
      await tmp.writeAsString(texte, flush: true);
      await tmp.rename((await _fichier('${f.uid}.json')).path);
      notifyListeners();
    });
  }

  @override
  Future<void> supprimer(String uid) => _enFile(() async {
        final f = await _fichier('${normaliserUid(uid)}.json');
        final x = await _charger(f);
        for (final r in x?.images ?? const <String>[]) {
          final i = await _image(r);
          if (i != null && await i.exists()) await i.delete();
        }
        if (await f.exists()) await f.delete();
        notifyListeners();
      });

  Future<File?> _image(String reference) async {
    if (!reference.startsWith(kPrefixeImage)) return null;
    final nom = reference.substring(kPrefixeImage.length);
    if (!RegExp(r'^img_[A-Za-z0-9_]+\.[a-z0-9]+$').hasMatch(nom)) return null;
    return _fichier(nom);
  }

  @override
  Future<String> ajouterImage(String uid, Uint8List octets, String extension) => _enFile(() async {
        var ext = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (ext.isEmpty) ext = 'jpg';
        final base = 'img_${normaliserUid(uid)}_${DateTime.now().microsecondsSinceEpoch}';
        var nom = '$base.$ext';
        for (var i = 1; await (await _fichier(nom)).exists(); i++) {
          nom = '${base}_$i.$ext';
        }
        await (await _fichier(nom)).writeAsBytes(octets, flush: true);
        return '$kPrefixeImage$nom';
      });

  @override
  Future<Uint8List?> lireImage(String reference) => _enFile(() async {
        final f = await _image(reference);
        return f != null && await f.exists() ? f.readAsBytes() : null;
      });
}
