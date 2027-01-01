// V7.1 — Où sont les données : inventaire des dossiers de l'application.
import 'dart:io';

import 'secrets.dart';
import 'storage.dart';

class Emplacement {
  const Emplacement(this.titre, this.detail, this.chemin, this.fichiers, this.octets);
  final String titre, detail, chemin;
  final int fichiers, octets;

  String get resume => fichiers == 0
      ? 'vide'
      : '$fichiers fichier${fichiers > 1 ? 's' : ''} · ${octets < 100000 ? '${(octets / 1000).ceil()} Ko' : '${(octets / 1e6).toStringAsFixed(1)} Mo'}';
}

Future<(int, int)> _compter(String chemin) async {
  var n = 0, t = 0;
  try {
    final fichiers = await FileSystemEntity.isDirectory(chemin)
        ? await Directory(chemin).list(recursive: true, followLinks: false).toList()
        : [File(chemin)];
    for (final f in fichiers) {
      if (f is File && await f.exists()) {
        n++;
        t += await f.length();
      }
    }
  } catch (_) {
    // illisible : compté comme vide
  }
  return (n, t);
}

/// Tout ce que l'application écrit. [racine] et [prive] servent aux tests.
Future<List<Emplacement>> inventaire({Directory? racine, Directory? prive}) async {
  final r = (racine ?? await Storage.racine()).path;
  final p = (prive ?? await Secrets.dossier()).path;
  final s = Platform.pathSeparator;
  final liste = [
    ('Réseaux', 'Plans, câblage, trains, programmes', '$r${s}projets'),
    ('Copies automatiques', 'Versions précédentes des réseaux (30 par réseau)', '$r${s}sauvegardes'),
    ('Documents', 'Notices photographiées et leur texte', '$r${s}documents'),
    ('Fiches des trains', 'Fiches des tags NFC et leurs images', '$r${s}fiches'),
    ('Sons', 'Sons importés', '$r${s}sons'),
    ('Catalogue personnel', 'Rails modifiés ou ajoutés', '$r${s}catalogue_utilisateur.json'),
    ('Réglages', 'Thème, échelle, choix du modèle', '$r${s}parametres.json'),
    ('Clés d\'API (privé)', 'Jamais sauvegardées ni envoyées au cloud', '$p${s}secrets.json'),
    ('Comptes cloud (privé)', 'Connexions et dossiers choisis ; jamais sauvegardés', '$p${s}cloud.json'),
  ];
  return [
    for (final (titre, detail, chemin) in liste)
      await _compter(chemin).then((c) => Emplacement(titre, detail, chemin, c.$1, c.$2))
  ];
}
