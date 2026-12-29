// V6.8 — Destination d'une sauvegarde : un espace de fichiers à plat (dossier
// local synchronisé par OneDrive, Google Drive ou OneDrive en ligne).
import 'dart:io';
import 'dart:typed_data';

class ErreurCloud implements Exception {
  ErreurCloud(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class DepotCloud {
  String get nom;
  Future<Set<String>> lister();
  Future<Uint8List> lire(String fichier);
  Future<void> ecrire(String fichier, Uint8List octets);
  Future<void> supprimer(String fichier);
  void fermer() {}
}

/// Dossier du disque (dossier OneDrive sous Windows, ou essais).
class DepotDossier extends DepotCloud {
  DepotDossier(this.dossier, {this.nom = 'Dossier OneDrive'});
  final Directory dossier;
  @override
  final String nom;

  String _chemin(String f) => '${dossier.path}${Platform.pathSeparator}$f';

  @override
  Future<Set<String>> lister() async {
    if (!await dossier.exists()) return {};
    return {
      await for (final f in dossier.list())
        if (f is File && !f.path.endsWith('.tmp')) f.uri.pathSegments.last
    };
  }

  @override
  Future<Uint8List> lire(String fichier) => File(_chemin(fichier)).readAsBytes();

  @override
  Future<void> ecrire(String fichier, Uint8List octets) async {
    await dossier.create(recursive: true);
    final tmp = File('${_chemin(fichier)}.tmp');
    await tmp.writeAsBytes(octets, flush: true);
    await tmp.rename(_chemin(fichier));
  }

  @override
  Future<void> supprimer(String fichier) async {
    final f = File(_chemin(fichier));
    if (await f.exists()) await f.delete();
  }
}

/// Dossier OneDrive de l'ordinateur, s'il y en a un.
Directory? dossierOneDrive([Map<String, String>? env]) {
  final e = env ?? Platform.environment;
  for (final k in const ['OneDrive', 'OneDriveConsumer', 'OneDriveCommercial']) {
    final v = e[k];
    if (v != null && v.isNotEmpty && Directory(v).existsSync()) {
      return Directory('$v${Platform.pathSeparator}Reseaux-sauvegarde');
    }
  }
  return null;
}
