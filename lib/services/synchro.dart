// V5.8 : synchronisation PC ↔ tablette par le Wi-Fi local, sans compte ni
// nuage. Un appareil « attend » (petit serveur HTTP protégé par un code à
// 6 chiffres), l'autre se connecte, compare les réseaux et échange ceux qui
// diffèrent : le plus récemment modifié l'emporte et la version écrasée est
// d'abord sauvegardée (voir sauvegardes.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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

// ------------------------------------------------------------ découverte (V5.9)

/// Port UDP de la découverte automatique : un appareil qui « attend » répond à
/// la sonde de ceux qui cherchent, ce qui évite de saisir son adresse IP.
const int kPortDecouverte = 8766;
const String kSondeDecouverte = 'REAUX-SYNCHRO?';

class AppareilTrouve {
  final String hote, nom;
  final int port;
  const AppareilTrouve(this.hote, this.nom, this.port);
}

/// Réponse d'un appareil en attente (JSON), à envoyer à celui qui cherche.
String reponseDecouverte(String nom, int port) => jsonEncode({'app': 'reseaux', 'nom': nom, 'port': port});

/// Lit une réponse de découverte reçue de l'adresse [hote] ; null si ce n'en est pas une.
AppareilTrouve? lireReponseDecouverte(String texte, String hote) {
  try {
    final j = jsonDecode(texte);
    if (j is! Map || j['app'] != 'reseaux') return null;
    final port = (j['port'] as num?)?.toInt() ?? kPortSynchro;
    if (port < 1 || port > 65535) return null;
    final nom = '${j['nom'] ?? hote}'.trim();
    return AppareilTrouve(hote, nom.isEmpty ? hote : nom, port);
  } catch (_) {
    return null;
  }
}

/// Cherche les appareils en attente sur le Wi-Fi local (diffusion UDP).
/// [cibles] et [exclureLocaux] servent aux tests ; par défaut : diffusion
/// générale + diffusion /24 de chaque interface, sans cet appareil.
Future<List<AppareilTrouve>> chercherAppareils({
  Duration duree = const Duration(milliseconds: 2400),
  List<InternetAddress>? cibles,
  bool exclureLocaux = true,
  int portDecouverte = kPortDecouverte,
}) async {
  final trouves = <String, AppareilTrouve>{};
  RawDatagramSocket? s;
  StreamSubscription<RawSocketEvent>? abo;
  try {
    final locales = (await adressesLocales()).toSet();
    final dest = <InternetAddress>{...?cibles};
    if (cibles == null) {
      dest.add(InternetAddress('255.255.255.255'));
      for (final a in locales) {
        final p = a.split('.');
        if (p.length == 4) dest.add(InternetAddress('${p[0]}.${p[1]}.${p[2]}.255'));
      }
    }
    final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s = sock;
    sock.broadcastEnabled = true;
    abo = sock.listen((e) {
      if (e != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = sock.receive()) != null) {
        final h = d!.address.address;
        if (exclureLocaux && locales.contains(h)) continue;
        final a = lireReponseDecouverte(utf8.decode(d.data, allowMalformed: true), h);
        if (a != null) trouves[h] = a;
      }
    });
    const essais = 3;
    for (var i = 0; i < essais; i++) {
      for (final c in dest) {
        try {
          sock.send(utf8.encode(kSondeDecouverte), c, portDecouverte);
        } catch (_) {}
      }
      await Future<void>.delayed(duree ~/ essais);
    }
  } catch (_) {
    // Pas de réseau ou diffusion refusée : liste vide, la saisie manuelle reste possible.
  } finally {
    await abo?.cancel();
    s?.close();
  }
  final res = trouves.values.toList()..sort((a, b) => a.nom.compareTo(b.nom));
  return res;
}

// ------------------------------------------------------------ serveur

class ServeurSynchro {
  ServeurSynchro({this.surRecu, this.surEvenement});

  /// Un réseau vient d'être reçu (écrit sur cet appareil).
  final void Function(String id, String nom)? surRecu;
  final void Function(String texte)? surEvenement;

  HttpServer? _srv;
  RawDatagramSocket? _udp;
  String code = '';
  int port = kPortSynchro;
  int _echecs = 0;

  /// La découverte automatique (UDP) est-elle à l'écoute ? Sinon : adresse à saisir à la main.
  bool get decouvrable => _udp != null;

  bool get actif => _srv != null;

  Future<void> demarrer({int port = kPortSynchro, int portDecouverte = kPortDecouverte}) async {
    await arreter();
    code = (100000 + math.Random.secure().nextInt(900000)).toString();
    _echecs = 0;
    _srv = await HttpServer.bind(InternetAddress.anyIPv4, port);
    this.port = _srv!.port;
    _srv!.listen(_traiter, onError: (Object _) {});
    await _ecouterSondes(portDecouverte);
  }

  /// Répond aux sondes de ceux qui cherchent. Facultatif : un échec (port pris,
  /// pare-feu) laisse la synchronisation fonctionner avec l'adresse saisie.
  Future<void> _ecouterSondes(int portDecouverte) async {
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, portDecouverte, reuseAddress: true);
      _udp = s;
      s.listen((e) {
        if (e != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = s.receive()) != null) {
          if (utf8.decode(d!.data, allowMalformed: true).trim() != kSondeDecouverte) continue;
          // Pas de réponse tant que le serveur est verrouillé par trop d'essais de code.
          if (_echecs >= 10) continue;
          try {
            s.send(utf8.encode(reponseDecouverte(_nomAppareil(), port)), d.address, d.port);
          } catch (_) {}
        }
      }, onError: (Object _) {});
    } catch (_) {
      _udp = null;
    }
  }

  static String _nomAppareil() {
    try {
      final n = Platform.localHostname.trim();
      return n.isEmpty ? 'Appareil' : n;
    } catch (_) {
      return 'Appareil';
    }
  }

  Future<void> arreter() async {
    final s = _srv;
    _srv = null;
    _udp?.close();
    _udp = null;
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
          // La taille annoncée peut manquer : on compte ce qui arrive vraiment.
          final octets = BytesBuilder(copy: false);
          await for (final bloc in r) {
            octets.add(bloc);
            if (octets.length > kTailleMax) return await _fin(r.response, 413, '{"erreur":"trop gros"}');
          }
          final corps = utf8.decode(octets.takeBytes());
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
