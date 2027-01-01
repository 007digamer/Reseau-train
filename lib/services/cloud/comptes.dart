// V6.8 — Google Drive et OneDrive en ligne. Connexion par « code d'appareil » :
// l'appli affiche un code, saisi sur la page du service (aucun mot de passe
// dans l'appli). Droits limités : Google, les seuls fichiers créés par
// l'appli ; Microsoft, son seul dossier d'application.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'depot.dart';

class Reponse {
  Reponse(this.code, this.octets, [this.enTetes = const {}]);
  final int code;
  final Uint8List octets;
  final Map<String, String> enTetes;
  bool get ok => code >= 200 && code < 300;
  Map<String, dynamic> get json {
    try {
      final j = jsonDecode(utf8.decode(octets));
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }
}

typedef Requete = Future<Reponse> Function(String methode, Uri url, {Map<String, String> enTetes, List<int>? corps});

Future<Reponse> requeteHttp(String methode, Uri url, {Map<String, String> enTetes = const {}, List<int>? corps}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.openUrl(methode, url);
    req.followRedirects = false;
    enTetes.forEach(req.headers.set);
    if (corps != null) {
      req.contentLength = corps.length;
      req.add(corps);
    }
    final rep = await req.close().timeout(const Duration(minutes: 3));
    final b = BytesBuilder(copy: false);
    await for (final m in rep.timeout(const Duration(minutes: 3))) {
      b.add(m);
    }
    final h = <String, String>{};
    rep.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
    return Reponse(rep.statusCode, b.takeBytes(), h);
  } on SocketException {
    throw ErreurCloud('Pas de connexion internet.');
  } finally {
    client.close();
  }
}

enum Service { google, microsoft }

// V7.1 : identifiants fournis à la construction (secrets GitHub, voir
// docs/PUBLIER.md) : l'utilisateur n'a plus qu'à saisir le code.
const Map<Service, String> kClientIntegre = {
  Service.google: String.fromEnvironment('GOOGLE_CLIENT_ID'),
  Service.microsoft: String.fromEnvironment('MICROSOFT_CLIENT_ID'),
};
const String kSecretGoogleIntegre = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

/// Identifiants lus dans le fichier JSON téléchargé de la console Google ; null
/// si ce n'en est pas un.
({String client, String secret})? lireJsonGoogle(String contenu) {
  try {
    var j = jsonDecode(contenu) as Map;
    final bloc = j['installed'] ?? j['web'];
    if (bloc is Map) j = bloc;
    final client = '${j['client_id'] ?? ''}', secret = '${j['client_secret'] ?? ''}';
    return client.isEmpty ? null : (client: client, secret: secret);
  } catch (_) {
    return null;
  }
}

/// Identifiants d'application (créés une fois, voir les étapes dans l'écran Cloud).
class Compte {
  Compte(this.service, {this.client = '', this.secret = '', this.jeton = ''});
  final Service service;
  String client, secret;

  /// Jeton de rafraîchissement ; vide : non connecté.
  String jeton;
  bool get connecte => jeton.isNotEmpty;

  /// Identifiant saisi par l'utilisateur, sinon celui de la construction.
  String get idClient => client.isNotEmpty ? client : kClientIntegre[service]!;
  String get codeSecret => client.isNotEmpty ? secret : kSecretGoogleIntegre;

  Map<String, dynamic> toJson() => {'client': client, 'secret': secret, 'jeton': jeton};
  factory Compte.fromJson(Service s, dynamic j) => j is Map
      ? Compte(s, client: '${j['client'] ?? ''}', secret: '${j['secret'] ?? ''}', jeton: '${j['jeton'] ?? ''}')
      : Compte(s);
}

class CodeAppareil {
  CodeAppareil(this.code, this.adresse, this.appareil, this.intervalle, this.expire);
  final String code, adresse, appareil;
  final int intervalle, expire;
}

const _msBase = 'https://login.microsoftonline.com/common/oauth2/v2.0';
const _msDroits = 'Files.ReadWrite.AppFolder offline_access';
const _gDroits = 'https://www.googleapis.com/auth/drive.file';

Future<Reponse> _formulaire(Requete r, String url, Map<String, String> champs) => r('POST', Uri.parse(url),
    enTetes: {'content-type': 'application/x-www-form-urlencoded'},
    corps: utf8.encode(Uri(queryParameters: champs).query));

String _refus(Reponse r) {
  final j = r.json;
  final e = j['error'];
  return '${j['error_description'] ?? (e is Map ? e['message'] : e) ?? r.code}'.split('\r').first.split('\n').first;
}

Future<CodeAppareil> demanderCode(Compte c, {Requete requete = requeteHttp}) async {
  if (c.idClient.isEmpty) throw ErreurCloud('Identifiant client manquant.');
  final g = c.service == Service.google;
  final r = await _formulaire(requete, g ? 'https://oauth2.googleapis.com/device/code' : '$_msBase/devicecode',
      {'client_id': c.idClient, 'scope': g ? _gDroits : _msDroits});
  if (!r.ok) throw ErreurCloud('Connexion refusée : ${_refus(r)}');
  final j = r.json;
  return CodeAppareil('${j['user_code']}', '${j['verification_url'] ?? j['verification_uri']}', '${j['device_code']}',
      (j['interval'] as num?)?.toInt() ?? 5, (j['expires_in'] as num?)?.toInt() ?? 900);
}

/// Attend que le code soit validé ; enregistre le jeton dans [c].
Future<void> attendreValidation(Compte c, CodeAppareil code,
    {Requete requete = requeteHttp,
    bool Function()? annule,
    Future<void> Function(Duration) patienter = Future<void>.delayed}) async {
  var intervalle = code.intervalle;
  var ecoule = 0;
  final g = c.service == Service.google;
  while (ecoule < code.expire) {
    await patienter(Duration(seconds: intervalle));
    ecoule += intervalle;
    if (annule?.call() ?? false) return;
    final r = await _formulaire(requete, g ? 'https://oauth2.googleapis.com/token' : '$_msBase/token', {
      'client_id': c.idClient,
      if (g) 'client_secret': c.codeSecret,
      'device_code': code.appareil,
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
    });
    if (r.ok) {
      final j = '${r.json['refresh_token'] ?? ''}';
      if (j.isEmpty) throw ErreurCloud('Le service n\'a pas donné d\'accès durable.');
      c.jeton = j;
      return;
    }
    final e = '${r.json['error']}';
    if (e == 'slow_down') {
      intervalle += 5;
    } else if (e != 'authorization_pending') {
      throw ErreurCloud('Connexion refusée : ${_refus(r)}');
    }
  }
  throw ErreurCloud('Code expiré : recommencez.');
}

/// Base commune : jeton d'accès renouvelé au besoin.
abstract class _DepotEnLigne extends DepotCloud {
  _DepotEnLigne(this.compte, this.requete, this.surJeton);
  final Compte compte;
  final Requete requete;

  /// Le jeton de rafraîchissement a changé : à enregistrer.
  final Future<void> Function()? surJeton;
  String? _acces;

  Future<String> _jeton() async {
    if (_acces != null) return _acces!;
    final g = compte.service == Service.google;
    final r = await _formulaire(requete, g ? 'https://oauth2.googleapis.com/token' : '$_msBase/token', {
      'client_id': compte.idClient,
      if (g && compte.codeSecret.isNotEmpty) 'client_secret': compte.codeSecret,
      if (!g) 'scope': _msDroits,
      'refresh_token': compte.jeton,
      'grant_type': 'refresh_token',
    });
    if (!r.ok) throw ErreurCloud('$nom : reconnectez le compte (${_refus(r)}).');
    final nouveau = '${r.json['refresh_token'] ?? ''}';
    if (nouveau.isNotEmpty && nouveau != compte.jeton) {
      compte.jeton = nouveau;
      await surJeton?.call();
    }
    return _acces = '${r.json['access_token']}';
  }

  Future<Reponse> _appel(String methode, String url,
      {Map<String, String> enTetes = const {}, List<int>? corps, bool absentAccepte = false}) async {
    var r = await requete(methode, Uri.parse(url),
        enTetes: {'authorization': 'Bearer ${await _jeton()}', ...enTetes}, corps: corps);
    if (r.code == 401) {
      _acces = null;
      r = await requete(methode, Uri.parse(url),
          enTetes: {'authorization': 'Bearer ${await _jeton()}', ...enTetes}, corps: corps);
    }
    // Redirection de téléchargement : adresse déjà signée, sans le jeton.
    final ailleurs = r.enTetes['location'];
    if (r.code >= 301 && r.code <= 307 && ailleurs != null) r = await requete('GET', Uri.parse(ailleurs));
    if (!r.ok && !(absentAccepte && r.code == 404)) throw ErreurCloud('$nom : ${_refus(r)} (${r.code})');
    return r;
  }
}

/// Google Drive : dossier « Reseaux-sauvegarde », visible dans ton Drive.
class DepotDrive extends _DepotEnLigne {
  DepotDrive(Compte c, {Requete requete = requeteHttp, Future<void> Function()? surJeton}) : super(c, requete, surJeton);

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _nomDossier = 'Reseaux-sauvegarde';
  String? _dossier;
  final Map<String, String> _ids = {};

  @override
  String get nom => 'Google Drive';

  Future<String> _idDossier() async {
    if (_dossier != null) return _dossier!;
    final q = Uri.encodeQueryComponent(
        "name='$_nomDossier' and mimeType='application/vnd.google-apps.folder' and trashed=false");
    final r = await _appel('GET', '$_api?q=$q&fields=files(id)');
    final f = r.json['files'] as List? ?? const [];
    if (f.isNotEmpty) return _dossier = '${(f.first as Map)['id']}';
    final c = await _appel('POST', _api,
        enTetes: {'content-type': 'application/json'},
        corps: utf8.encode(jsonEncode({'name': _nomDossier, 'mimeType': 'application/vnd.google-apps.folder'})));
    return _dossier = '${c.json['id']}';
  }

  @override
  Future<Set<String>> lister() async {
    final q = Uri.encodeQueryComponent("'${await _idDossier()}' in parents and trashed=false");
    _ids.clear();
    String? page;
    do {
      final r = await _appel('GET',
          '$_api?q=$q&pageSize=1000&fields=nextPageToken,files(id,name)${page == null ? '' : '&pageToken=$page'}');
      for (final f in r.json['files'] as List? ?? const []) {
        _ids['${(f as Map)['name']}'] = '${f['id']}';
      }
      page = r.json['nextPageToken'] as String?;
    } while (page != null);
    return _ids.keys.toSet();
  }

  Future<String> _id(String fichier) async {
    if (!_ids.containsKey(fichier)) await lister();
    return _ids[fichier] ?? (throw ErreurCloud('$nom : fichier absent ($fichier).'));
  }

  @override
  Future<Uint8List> lire(String fichier) async => (await _appel('GET', '$_api/${await _id(fichier)}?alt=media')).octets;

  @override
  Future<void> ecrire(String fichier, Uint8List octets) async {
    final debut = await _appel('POST', 'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id',
        enTetes: {'content-type': 'application/json; charset=UTF-8'},
        corps: utf8.encode(jsonEncode({
          'name': fichier,
          'parents': [await _idDossier()]
        })));
    final adresse = debut.enTetes['location'];
    if (adresse == null) throw ErreurCloud('$nom : envoi refusé.');
    final r = await _appel('PUT', adresse, enTetes: {'content-type': 'application/octet-stream'}, corps: octets);
    _ids[fichier] = '${r.json['id']}';
  }

  @override
  Future<void> supprimer(String fichier) async {
    await _appel('DELETE', '$_api/${await _id(fichier)}', absentAccepte: true);
    _ids.remove(fichier);
  }
}

/// OneDrive : dossier d'application (Applications/<nom de l'appli Entra>).
class DepotOneDrive extends _DepotEnLigne {
  DepotOneDrive(Compte c, {Requete requete = requeteHttp, Future<void> Function()? surJeton})
      : super(c, requete, surJeton);

  static const _racine = 'https://graph.microsoft.com/v1.0/me/drive/special/approot';

  @override
  String get nom => 'OneDrive';

  @override
  Future<Set<String>> lister() async {
    final res = <String>{};
    String? url = '$_racine/children?\$select=name&\$top=200';
    while (url != null) {
      final r = await _appel('GET', url);
      for (final f in r.json['value'] as List? ?? const []) {
        res.add('${(f as Map)['name']}');
      }
      url = r.json['@odata.nextLink'] as String?;
    }
    return res;
  }

  @override
  Future<Uint8List> lire(String fichier) async => (await _appel('GET', '$_racine:/$fichier:/content')).octets;

  @override
  Future<void> ecrire(String fichier, Uint8List octets) async {
    await _appel('PUT', '$_racine:/$fichier:/content',
        enTetes: {'content-type': 'application/octet-stream'}, corps: octets);
  }

  @override
  Future<void> supprimer(String fichier) async {
    await _appel('DELETE', '$_racine:/$fichier:', absentAccepte: true);
  }
}
