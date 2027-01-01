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

/// V7.1 : dossier d'un service de synchronisation déjà installé sur le PC.
class DossierSync {
  const DossierSync(this.nom, this.chemin);
  final String nom, chemin;
}

const String kSousDossier = 'Reseaux-sauvegarde';

/// Dossiers OneDrive et Google Drive (pour ordinateur) trouvés sur ce PC.
List<DossierSync> dossiersSynchronises(
    {Map<String, String>? env, bool Function(String)? existe, bool? windows, String? sep}) {
  if (!(windows ?? Platform.isWindows)) return const [];
  final e = env ?? Platform.environment;
  final s = sep ?? Platform.pathSeparator;
  final la = existe ?? (String d) {
    try {
      return Directory(d).existsSync();
    } catch (_) {
      return false; // lecteur sans support, accès refusé
    }
  };
  final res = <DossierSync>[];
  final vus = <String>{};
  void ajouter(String nom, String? racine) {
    if (racine == null || racine.isEmpty || !la(racine) || !vus.add(racine.toLowerCase())) return;
    res.add(DossierSync(nom, '$racine$s$kSousDossier'));
  }

  ajouter('OneDrive', e['OneDriveConsumer']);
  ajouter('OneDrive', e['OneDrive']);
  ajouter('OneDrive (travail ou école)', e['OneDriveCommercial']);
  // Google Drive : lecteur virtuel (G:\Mon Drive) ou dossier du profil.
  final profil = e['USERPROFILE'];
  final bases = [
    for (final l in 'DEFGHIJKLMNOPQRSTUVWXYZ'.split('')) '$l:$s',
    if (profil != null) '$profil$s',
  ];
  for (final b in bases) {
    ajouter('Google Drive', '${b}Mon Drive');
    ajouter('Google Drive', '${b}My Drive');
  }
  if (profil != null) ajouter('Google Drive', '$profil${s}Google Drive');
  return res;
}
