// V7 — Mises à jour depuis les publications GitHub du projet (dépôt public,
// aucun compte ni jeton). Windows : l'installeur est téléchargé, son empreinte
// SHA-256 vérifiée, puis lancé ; il remplace l'application sans la désinstaller.
// Android : l'APK est ouvert dans le navigateur, le système l'installe par-dessus.
// Les plans (dossier Documents/Reseaux) ne sont jamais touchés.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../version.dart';

const String kDepot = '007digamer/Reseau-train';
const String kFichierWindows = 'Reseaux-Setup.exe';
const String kFichierAndroid = 'reseaux-android.apk';

class MiseAJour {
  const MiseAJour(this.version, this.url, this.empreinte);
  final String version;
  final Uri url;

  /// SHA-256 (hexadécimal) annoncé par GitHub pour ce fichier.
  final String empreinte;
}

/// Publication plus récente que [actuelle] contenant [fichier] ; null sinon.
/// Tout ce qui ne vient pas du dépôt officiel en HTTPS est refusé.
MiseAJour? lirePublication(Object? j, {required String actuelle, required String fichier}) {
  if (j is! Map || j['draft'] == true || j['prerelease'] == true) return null;
  final etiquette = '${j['tag_name']}';
  if (!RegExp(r'^v\d+(\.\d+){0,2}$').hasMatch(etiquette)) return null;
  final version = etiquette.substring(1);
  if (comparerVersions(version, actuelle) <= 0) return null;
  for (final a in (j['assets'] as List? ?? const [])) {
    if (a is! Map || a['name'] != fichier) continue;
    final url = Uri.tryParse('${a['browser_download_url']}');
    final m = RegExp(r'^sha256:([0-9a-f]{64})$').firstMatch('${a['digest']}');
    if (url == null || m == null) return null;
    if (url.scheme != 'https' || url.host != 'github.com' || !url.path.startsWith('/$kDepot/releases/download/')) {
      return null;
    }
    return MiseAJour(version, url, m.group(1)!);
  }
  return null;
}

/// Cherche une mise à jour. Null : à jour, hors ligne ou plateforme non gérée.
Future<MiseAJour?> chercherMiseAJour() async {
  final fichier = Platform.isWindows ? kFichierWindows : (Platform.isAndroid ? kFichierAndroid : null);
  if (fichier == null) return null;
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await http.getUrl(Uri.https('api.github.com', '/repos/$kDepot/releases/latest'));
    req.headers
      ..set(HttpHeaders.userAgentHeader, 'Reseaux')
      ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final rep = await req.close().timeout(const Duration(seconds: 15));
    if (rep.statusCode != 200) return null;
    final j = jsonDecode(await utf8.decoder.bind(rep).join().timeout(const Duration(seconds: 15)));
    return lirePublication(j, actuelle: kVersionNumero, fichier: fichier);
  } catch (_) {
    return null;
  } finally {
    http.close(force: true);
  }
}

/// Installe [m]. Sous Windows l'application se ferme et l'installeur la relance.
/// Lève un message lisible en cas d'échec.
Future<void> installerMiseAJour(MiseAJour m) async {
  if (Platform.isAndroid) {
    if (!await launchUrl(m.url, mode: LaunchMode.externalApplication)) throw 'Impossible d\'ouvrir le navigateur.';
    return;
  }
  final dossier = await (await getTemporaryDirectory()).createTemp('reseaux_maj_');
  final f = File('${dossier.path}${Platform.pathSeparator}$kFichierWindows');
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await http.getUrl(m.url);
    req.headers.set(HttpHeaders.userAgentHeader, 'Reseaux');
    final rep = await req.close().timeout(const Duration(seconds: 30));
    if (rep.statusCode != 200) throw 'Téléchargement refusé (${rep.statusCode}).';
    await rep.timeout(const Duration(seconds: 60)).pipe(f.openWrite());
  } on SocketException {
    throw 'Pas de connexion internet.';
  } finally {
    http.close(force: true);
  }
  final lu = await sha256.bind(f.openRead()).first;
  if ('$lu' != m.empreinte) {
    await f.delete();
    throw 'Fichier téléchargé abîmé : mise à jour annulée.';
  }
  await Process.start(f.path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
      mode: ProcessStartMode.detached);
  exit(0);
}
