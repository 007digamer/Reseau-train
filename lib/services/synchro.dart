// V5.8 : synchronisation PC ↔ tablette par le Wi-Fi local, sans compte ni
// nuage. Un appareil « attend » (petit serveur HTTP protégé par un code à
// 6 chiffres), l'autre se connecte, compare les réseaux et échange ceux qui
// diffèrent : le plus récemment modifié l'emporte et la version écrasée est
// d'abord sauvegardée (voir sauvegardes.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'sauvegardes.dart';
import 'storage.dart';

const int kPortSynchro = 8765;
const int kTailleMax = 40 * 1024 * 1024;

class InfoDistant {
  final String id, nom;
  final DateTime modifie;
  final int taille;
  const InfoDistant(this.id, this.nom, this.modifie, this.taille);
  Map<String, dynamic> toJson() => {'id': id, 'nom': nom, 'modifie': modifie.toIso8601String(), 'taille': taille};
  factory InfoDistant.fromJson(Map<String, dynamic> j) => InfoDistant('${j['id']}', '${j['nom'] ?? j['id']}',
      DateTime.tryParse('${j['modifie']}') ?? DateTime(2000), (j['taille'] as num?)?.toInt() ?? 0);
}

enum SensSynchro { envoyer, recevoir, identique }

class ActionSynchro {
  final String id, nom;
  final SensSynchro sens;
  final DateTime? local, distant;
  const ActionSynchro(this.id, this.nom, this.sens, {this.local, this.distant});
}

/// Identifiant de réseau sûr (nom de fichier).
bool idValide(String id) => RegExp(r'^[A-Za-z0-9_\-]{1,64}$').hasMatch(id);

/// Compare les réseaux des deux appareils : le plus récent l'emporte (écart de
/// moins de [tolerance] : identiques). [locaux] et [distants] : (id, nom, date).
List<ActionSynchro> planifierSynchro(List<(String, String, DateTime)> locaux, List<InfoDistant> distants,
    {Duration tolerance = const Duration(seconds: 2)}) {
  final res = <ActionSynchro>[];
  final vus = <String>{};
  for (final l in locaux) {
    vus.add(l.$1);
    final d = distants.where((x) => x.id == l.$1).firstOrNull;
    if (d == null) {
      res.add(ActionSynchro(l.$1, l.$2, SensSynchro.envoyer, local: l.$3));
      continue;
    }
    final ecart = l.$3.difference(d.modifie);
    final sens = ecart.abs() <= tolerance
        ? SensSynchro.identique
        : (ecart > Duration.zero ? SensSynchro.envoyer : SensSynchro.recevoir);
    res.add(ActionSynchro(l.$1, l.$2, sens, local: l.$3, distant: d.modifie));
  }
  for (final d in distants) {
    if (!vus.contains(d.id)) res.add(ActionSynchro(d.id, d.nom, SensSynchro.recevoir, distant: d.modifie));
  }
  res.sort((a, b) => a.nom.compareTo(b.nom));
  return res;
}

/// Adresses IPv4 de l'appareil sur le réseau local.
Future<List<String>> adressesLocales() async {
  final res = <String>[];
  try {
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback) res.add(a.address);
      }
    }
  } catch (_) {}
  return res;
}

// ------------------------------------------------------------ serveur

class ServeurSynchro {
  ServeurSynchro({this.surRecu, this.surEvenement});

  /// Un réseau vient d'être reçu (écrit sur cet appareil).
  final void Function(String id, String nom)? surRecu;
  final void Function(String texte)? surEvenement;

  HttpServer? _srv;
  String code = '';
  int port = kPortSynchro;
  int _echecs = 0;

  bool get actif => _srv != null;

  Future<void> demarrer({int port = kPortSynchro}) async {
    await arreter();
    code = (100000 + math.Random.secure().nextInt(900000)).toString();
    _echecs = 0;
    _srv = await HttpServer.bind(InternetAddress.anyIPv4, port);
    this.port = _srv!.port;
    _srv!.listen(_traiter, onError: (Object _) {});
  }

  Future<void> arreter() async {
    final s = _srv;
    _srv = null;
    await s?.close(force: true);
  }

  Future<void> _fin(HttpResponse r, int statut, [String corps = '']) async {
    r.statusCode = statut;
    r.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
    r.write(corps);
    await r.close();
  }

  Future<void> _traiter(HttpRequest r) async {
    try {
      // Trop d'essais de code : le serveur ne répond plus jusqu'au prochain démarrage.
      if (_echecs >= 10 || r.headers.value('x-code') != code) {
        _echecs++;
        return await _fin(r.response, 403, '{"erreur":"code"}');
      }
      final seg = r.uri.pathSegments;
      if (seg.length == 2 && seg[0] == 'api' && seg[1] == 'projets' && r.method == 'GET') {
        final liste = await Storage.listerProjets();
        final taille = <String, int>{};
        for (final p in liste) {
          taille[p.id] = (await Storage.lireProjet(p.id))?.length ?? 0;
        }
        return await _fin(r.response, 200,
            jsonEncode([for (final p in liste) InfoDistant(p.id, p.nom, p.modifie, taille[p.id] ?? 0).toJson()]));
      }
      if (seg.length == 3 && seg[0] == 'api' && seg[1] == 'projet' && idValide(seg[2])) {
        final id = seg[2];
        if (r.method == 'GET') {
          final s = await Storage.lireProjet(id);
          return await _fin(r.response, s == null ? 404 : 200, s ?? '{"erreur":"inconnu"}');
        }
        if (r.method == 'PUT') {
          if (r.contentLength > kTailleMax) return await _fin(r.response, 413, '{"erreur":"trop gros"}');
          final corps = await utf8.decoder.bind(r).join();
          final j = jsonDecode(corps);
          if (j is! Map || j['id'] != id) return await _fin(r.response, 400, '{"erreur":"fichier invalide"}');
          final ancien = await Storage.lireProjet(id);
          if (ancien != null) await Sauvegardes.sauvegarder(id, ancien, motif: 'avant-synchro');
          await Storage.sauverProjet(id, corps);
          final nom = '${j['nom'] ?? id}';
          surRecu?.call(id, nom);
          surEvenement?.call('Reçu : $nom');
          return await _fin(r.response, 200, '{"ok":true}');
        }
      }
      await _fin(r.response, 404, '{"erreur":"inconnu"}');
    } catch (e) {
      try {
        await _fin(r.response, 500, '{"erreur":"interne"}');
      } catch (_) {}
    }
  }
}

// ------------------------------------------------------------ client

class ClientSynchro {
  ClientSynchro(this.hote, this.code, {this.port = kPortSynchro});
  final String hote, code;
  final int port;

  Future<String> _requete(String methode, String chemin, {String? corps}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await http.openUrl(methode, Uri(scheme: 'http', host: hote.trim(), port: port, path: chemin));
      req.headers.set('x-code', code.trim());
      if (corps != null) {
        req.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
        req.add(utf8.encode(corps));
      }
      final rep = await req.close().timeout(const Duration(seconds: 40));
      final texte = await utf8.decoder.bind(rep).join();
      if (rep.statusCode == 403) throw 'Code refusé (ou trop d\'essais : relance l\'attente sur l\'autre appareil)';
      if (rep.statusCode != 200) throw 'Réponse ${rep.statusCode}';
      return texte;
    } on SocketException {
      throw 'Appareil introuvable : même Wi-Fi ? adresse exacte ? (le pare-feu Windows doit autoriser « Réseaux »)';
    } on TimeoutException {
      throw 'Pas de réponse de l\'autre appareil';
    } finally {
      http.close(force: true);
    }
  }

  Future<List<InfoDistant>> lister() async {
    final j = jsonDecode(await _requete('GET', '/api/projets'));
    return [for (final e in j as List) InfoDistant.fromJson(Map<String, dynamic>.from(e as Map))];
  }

  Future<String> lire(String id) => _requete('GET', '/api/projet/$id');

  Future<void> ecrire(String id, String contenu) async {
    await _requete('PUT', '/api/projet/$id', corps: contenu);
  }

  /// Exécute les actions cochées ; retourne le nombre de réseaux échangés.
  Future<int> appliquer(List<ActionSynchro> actions) async {
    var n = 0;
    for (final a in actions) {
      if (!idValide(a.id)) continue;
      if (a.sens == SensSynchro.envoyer) {
        final s = await Storage.lireProjet(a.id);
        if (s == null) continue;
        await ecrire(a.id, s);
        n++;
      } else if (a.sens == SensSynchro.recevoir) {
        final s = await lire(a.id);
        final j = jsonDecode(s);
        if (j is! Map || j['id'] != a.id) throw 'Réseau « ${a.nom} » invalide';
        final ancien = await Storage.lireProjet(a.id);
        if (ancien != null) await Sauvegardes.sauvegarder(a.id, ancien, motif: 'avant-synchro');
        await Storage.sauverProjet(a.id, s);
        n++;
      }
    }
    return n;
  }
}
