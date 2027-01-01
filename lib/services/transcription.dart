// V6.7 — Lecture du texte d'une image.
//  - hors ligne (par défaut) : ML Kit sur Android, OCR de Windows sur PC ;
//  - en ligne (facultatif) : Gemini ou Claude avec la clé de l'utilisateur.
// V7.1 : réponse lue au fil de l'eau (progression visible, plus de délai global
// de 2 minutes), nouvel essai et modèle de secours quand un service est saturé,
// liste et test des modèles, image envoyée en JPEG sans ses métadonnées.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'secrets.dart';
import 'storage.dart';

/// V6.8 : services de lecture en ligne. Gemini a un palier gratuit (sans carte).
const Map<String, String> kFournisseurs = {
  'gemini': 'Google Gemini (gratuit)',
  'anthropic': 'Claude, Anthropic (payant)',
};
const Map<String, String> kModelesParDefaut = {'gemini': 'gemini-3.8-flash', 'anthropic': 'claude-sonnet-5-6'};
const Map<String, String> kPagesCle = {
  'gemini': 'https://aistudio.google.com/apikey',
  'anthropic': 'https://console.anthropic.com/settings/keys',
};

/// Modèles gratuits essayés, dans l'ordre, quand le modèle choisi est saturé.
const List<String> kModelesSecoursGemini = [
  'gemini-3.8-flash',
  'gemini-3.5-flash-lite',
  'gemini-3.6-flash',
  'gemini-3.1-flash-lite',
];

const String _consigne = 'Transcris fidèlement tout le texte de cette page de notice, dans sa langue. '
    'Pour chaque schéma, ajoute entre crochets une courte description des repères et des '
    'branchements. Réponds uniquement avec la transcription.';

class ErreurTranscription implements Exception {
  ErreurTranscription(this.message, {this.statut});
  final String message;

  /// Code HTTP ; 0 : délai dépassé ou connexion coupée ; null : refus définitif.
  final int? statut;

  /// Un autre essai (même modèle ou autre) peut réussir.
  bool get reessayable => const {0, 404, 408, 429, 500, 502, 503, 504, 529}.contains(statut);

  /// Vaut la peine de redemander au même modèle (sinon : modèle suivant).
  bool get memeModele => const {408, 500, 502, 503, 504, 529}.contains(statut);

  @override
  String toString() => message;
}

Future<String> lireHorsLigne(String chemin) async {
  if (Platform.isAndroid) {
    final r = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return (await r.processImage(InputImage.fromFilePath(chemin))).text;
    } finally {
      await r.close();
    }
  }
  if (Platform.isWindows) {
    final script = File('${(await getTemporaryDirectory()).path}\\reseaux_ocr.ps1');
    await script.writeAsString(await rootBundle.loadString('assets/ocr/ocr_windows.ps1'), flush: true);
    final r = await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script.path],
      environment: {'RESEAUX_IMAGE': chemin},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (r.exitCode != 0) {
      throw ErreurTranscription('${r.stderr}'.contains('AUCUNE_LANGUE_OCR')
          ? 'Windows n\'a aucune langue d\'OCR installée (Paramètres > Langue > options de la langue).'
          : 'L\'OCR de Windows a échoué : ${'${r.stderr}'.trim().split('\n').first}');
    }
    return '${r.stdout}'.replaceAll('\r', '').trim();
  }
  throw ErreurTranscription('Lecture hors ligne disponible sur Android et Windows seulement.');
}

// ------------------------------------------------------------ réglages

typedef ReglagesLecture = ({String fournisseur, String cle, String modele});

/// Réglages de lecture en ligne d'après les paramètres de l'application : une
/// clé et un modèle par service. Qui avait déjà une clé Anthropic la garde.
ReglagesLecture reglagesDepuis(Map<String, dynamic> p, {String? fournisseur}) {
  String lire(String k) => '${p[k] ?? ''}'.trim();
  var f = fournisseur ?? lire('ocr_fournisseur');
  if (!kFournisseurs.containsKey(f)) f = lire('ocr_cle').isNotEmpty ? 'anthropic' : 'gemini';
  final suffixe = f == 'anthropic' ? '' : '_$f';
  final m = lire('ocr_modele$suffixe');
  return (fournisseur: f, cle: lire('ocr_cle$suffixe'), modele: m.isEmpty ? kModelesParDefaut[f]! : m);
}

/// Les clés sont dans le dossier privé (voir secrets.dart), le reste dans les
/// paramètres.
Future<ReglagesLecture> reglagesEnLigne({String? fournisseur}) async =>
    reglagesDepuis({...await Storage.lireParametres(), ...await Secrets.lire()}, fournisseur: fournisseur);

Future<void> sauverReglagesEnLigne(String fournisseur, String cle, String modele) async {
  final suffixe = fournisseur == 'anthropic' ? '' : '_$fournisseur';
  final s = await Secrets.lire();
  s['ocr_cle$suffixe'] = cle.trim();
  await Secrets.sauver(s);
  final p = await Storage.lireParametres();
  p['ocr_fournisseur'] = fournisseur;
  p['ocr_modele$suffixe'] = modele.trim();
  await Storage.sauverParametres(p);
}

/// Essayer d'autres modèles quand celui choisi est saturé (oui par défaut).
Future<bool> secoursActif() async => (await Storage.lireParametres())['ocr_secours'] != false;

Future<void> reglerSecours(bool v) async {
  final p = await Storage.lireParametres();
  p['ocr_secours'] = v;
  await Storage.sauverParametres(p);
}

// ------------------------------------------------------------ suivi

/// Ce que l'écran affiche pendant une lecture ; [annuler] coupe la connexion.
class SuiviLecture extends ChangeNotifier {
  double avancement = 0;
  final List<String> journal = [];

  /// Texte déjà reçu.
  String apercu = '';

  /// Modèle qui a répondu.
  String modele = '';
  bool annule = false;
  void Function()? _couper;
  bool _ferme = false;

  void noter(String ligne, [double? a]) {
    journal.add(ligne);
    if (a != null) avancement = a;
    _signaler();
  }

  void avancer(double a) {
    if (a <= avancement) return;
    avancement = a;
    _signaler();
  }

  void recevoir(String texte) {
    apercu += texte;
    avancement = math.max(avancement, 0.55 + 0.4 * (1 - math.exp(-apercu.length / 1500)));
    _signaler();
  }

  void recommencer() {
    apercu = '';
    avancement = 0.1;
    _signaler();
  }

  void annuler() {
    annule = true;
    _couper?.call();
  }

  void _signaler() {
    if (!_ferme) notifyListeners();
  }

  @override
  void dispose() {
    _ferme = true;
    super.dispose();
  }
}

// ------------------------------------------------------------ transport

class ReponseFlux {
  ReponseFlux(this.statut, this.lignes, [this.fermer]);
  final int statut;
  final Stream<String> lignes;
  final void Function()? fermer;
}

typedef Transport = Future<ReponseFlux> Function(String methode, Uri url, Map<String, String> enTetes,
    List<int>? corps, SuiviLecture? suivi, Duration delai);

Future<ReponseFlux> transportHttp(String methode, Uri url, Map<String, String> enTetes, List<int>? corps,
    SuiviLecture? suivi, Duration delai) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  suivi?._couper = () => client.close(force: true);
  try {
    final req = await client.openUrl(methode, url).timeout(const Duration(seconds: 30));
    enTetes.forEach(req.headers.set);
    if (corps != null) {
      req.contentLength = corps.length;
      const pas = 32768;
      for (var i = 0; i < corps.length; i += pas) {
        final fin = math.min(i + pas, corps.length);
        req.add(corps.sublist(i, fin));
        await req.flush().timeout(const Duration(seconds: 60));
        suivi?.avancer(0.1 + 0.25 * fin / corps.length);
      }
    }
    final rep = await req.close().timeout(delai);
    return ReponseFlux(rep.statusCode, rep.transform(utf8.decoder).transform(const LineSplitter()),
        () => client.close(force: true));
  } catch (_) {
    client.close(force: true);
    rethrow;
  }
}

// ------------------------------------------------------------ réponses

String _parties(Map<String, dynamic> j) {
  final candidats = j['candidates'];
  if (candidats is! List || candidats.isEmpty) return '';
  final parts = ((candidats.first as Map)['content'] as Map?)?['parts'];
  if (parts is! List) return '';
  return [
    for (final x in parts)
      if (x is Map && x['text'] is String && x['thought'] != true) x['text'] as String
  ].join();
}

/// Texte d'une réponse « generateContent » de Gemini.
String texteGemini(Map<String, dynamic> j) => _parties(j).trim();

/// Message lisible pour un refus du service.
ErreurTranscription erreurService(int statut, Object? erreur) {
  final detail = erreur is Map ? '${erreur['message'] ?? ''}'.split('\n').first : '';
  final message = switch (statut) {
    429 => 'quota atteint pour ce modèle',
    500 || 502 || 503 || 529 => 'service saturé (« high demand », $statut)',
    408 || 504 => 'le service a mis trop de temps ($statut)',
    404 => 'modèle indisponible (404)',
    401 || 403 => 'clé refusée ($statut) : $detail',
    _ => 'demande refusée ($statut) : $detail',
  };
  return ErreurTranscription(message, statut: statut);
}

const Map<String, int> _statutsAnthropic = {'overloaded_error': 529, 'rate_limit_error': 429, 'api_error': 500};

/// Une demande à un modèle. [image] : JPEG, ou null (test du modèle).
Future<String> _essai(String fournisseur, String modele, String cle, String consigne, Uint8List? image,
    SuiviLecture? suivi, Transport transport, Duration delai) async {
  final gemini = fournisseur != 'anthropic';
  final donnees = image == null ? null : base64Encode(image);

  Map<String, dynamic> corpsGemini(bool reflexionCourte) => {
        'contents': [
          {
            'parts': [
              {'text': consigne},
              if (donnees != null)
                {
                  'inline_data': {'mime_type': 'image/jpeg', 'data': donnees}
                },
            ]
          }
        ],
        // Recopier un texte ne demande pas de longue réflexion.
        if (reflexionCourte)
          'generationConfig': {
            'thinkingConfig': {'thinkingLevel': 'low'}
          },
      };
  Map<String, dynamic> corpsAnthropic() => {
        'model': modele,
        'max_tokens': donnees == null ? 16 : 8000,
        'stream': true,
        'messages': [
          {
            'role': 'user',
            'content': [
              if (donnees != null)
                {
                  'type': 'image',
                  'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': donnees}
                },
              {'type': 'text', 'text': consigne},
            ]
          }
        ],
      };

  var reflexionCourte = gemini && modele.startsWith('gemini-3');
  void Function()? fermer;
  try {
    while (true) {
      final rep = await transport(
          'POST',
          Uri.parse(gemini
              ? 'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(modele)}:streamGenerateContent?alt=sse'
              : 'https://api.anthropic.com/v1/messages'),
          {
            'content-type': 'application/json',
            if (gemini) 'x-goog-api-key': cle else 'x-api-key': cle,
            if (!gemini) 'anthropic-version': '2023-06-01',
          },
          utf8.encode(jsonEncode(gemini ? corpsGemini(reflexionCourte) : corpsAnthropic())),
          suivi,
          delai);
      fermer = rep.fermer;
      if (rep.statut != 200) {
        final corps = await rep.lignes.join('\n').timeout(delai);
        Object? erreur;
        try {
          erreur = (jsonDecode(corps) as Map)['error'];
        } catch (_) {}
        // Modèle qui n'accepte pas le réglage de réflexion : sans.
        if (rep.statut == 400 && reflexionCourte && corps.toLowerCase().contains('think')) {
          reflexionCourte = false;
          rep.fermer?.call();
          continue;
        }
        throw erreurService(rep.statut, erreur);
      }
      suivi?.noter('En attente du modèle…', 0.4);
      final texte = StringBuffer();
      var fini = false;
      await for (final ligne in rep.lignes.timeout(delai)) {
        if (!ligne.startsWith('data:')) continue;
        Map<String, dynamic> j;
        try {
          j = Map<String, dynamic>.from(jsonDecode(ligne.substring(5).trim()) as Map);
        } catch (_) {
          continue;
        }
        final erreur = j['error'];
        if (erreur is Map) {
          final code = erreur['code'];
          throw erreurService(code is int ? code : _statutsAnthropic['${erreur['type']}'] ?? 500, erreur);
        }
        var morceau = '';
        if (gemini) {
          final bloque = (j['promptFeedback'] as Map?)?['blockReason'];
          if (bloque != null) throw ErreurTranscription('image refusée par le service ($bloque).');
          morceau = _parties(j);
          final c = j['candidates'];
          final raison = c is List && c.isNotEmpty ? (c.first as Map)['finishReason'] : null;
          if (raison != null) {
            if (raison != 'STOP' && raison != 'MAX_TOKENS') {
              throw ErreurTranscription(
                  'le service a refusé de recopier ce texte ($raison). Utilise « Relire » (hors ligne).');
            }
            fini = true;
          }
        } else {
          if (j['type'] == 'content_block_delta') morceau = '${(j['delta'] as Map?)?['text'] ?? ''}';
          if (j['type'] == 'message_stop') fini = true;
        }
        if (morceau.isNotEmpty) {
          if (texte.isEmpty) suivi?.noter('Réception du texte…', 0.55);
          texte.write(morceau);
          suivi?.recevoir(morceau);
        }
      }
      if (!fini) throw ErreurTranscription('réponse coupée avant la fin', statut: 0);
      final t = '$texte'.trim();
      if (t.isEmpty) throw ErreurTranscription('le service n\'a renvoyé aucun texte.');
      return t;
    }
  } on TimeoutException {
    throw ErreurTranscription('aucune réponse depuis ${delai.inSeconds} s', statut: 0);
  } on SocketException {
    throw ErreurTranscription('Pas de connexion internet.');
  } on HttpException {
    throw ErreurTranscription('connexion coupée', statut: 0);
  } on TlsException {
    throw ErreurTranscription('Connexion sécurisée impossible (date et heure de l\'appareil ?).');
  } finally {
    fermer?.call();
  }
}

// ------------------------------------------------------------ image

/// Fond blanc sous la transparence, puis JPEG (sans métadonnées).
Uint8List _encoderJpeg((Uint8List, int, int) a) {
  final (p, l, h) = a;
  for (var i = 0; i + 3 < p.length; i += 4) {
    final alpha = p[i + 3];
    if (alpha == 255) continue;
    for (var k = 0; k < 3; k++) {
      p[i + k] = (p[i + k] * alpha + 255 * (255 - alpha)) ~/ 255;
    }
    p[i + 3] = 255;
  }
  return img.encodeJpg(img.Image.fromBytes(width: l, height: h, bytes: p.buffer, numChannels: 4), quality: 85);
}

/// Image ramenée à 1600 px et réencodée : envoi léger (le PNG d'une photo pesait
/// plusieurs Mo) et sans position GPS ni autres métadonnées.
Future<Uint8List> preparerImage(Uint8List octets) async {
  final tampon = await ui.ImmutableBuffer.fromUint8List(octets);
  final d = await ui.ImageDescriptor.encoded(tampon);
  final grand = math.max(d.width, d.height) > 1600, large = d.width >= d.height;
  final codec = await d.instantiateCodec(
      targetWidth: grand && large ? 1600 : null, targetHeight: grand && !large ? 1600 : null);
  final image = (await codec.getNextFrame()).image;
  final brut = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  final pixels = Uint8List.fromList(brut!.buffer.asUint8List(brut.offsetInBytes, brut.lengthInBytes));
  return compute(_encoderJpeg, (pixels, image.width, image.height));
}

// ------------------------------------------------------------ lecture

/// Lit l'image [chemin] en ligne. Saturation : nouvel essai, puis (Gemini, si
/// [secours]) les autres modèles gratuits.
Future<String> lireEnLigne(
  String chemin, {
  required String fournisseur,
  required String cle,
  required String modele,
  bool secours = true,
  SuiviLecture? suivi,
  Transport transport = transportHttp,
  Future<Uint8List> Function(Uint8List) preparer = preparerImage,
  Future<void> Function(Duration) patienter = Future<void>.delayed,
  Duration delai = const Duration(seconds: 75),
}) async {
  if (cle.isEmpty) throw ErreurTranscription('Aucune clé API renseignée.');
  suivi?.noter('Préparation de l\'image…', 0.05);
  final image = await preparer(await File(chemin).readAsBytes());
  final modeles = [
    modele,
    if (secours && fournisseur == 'gemini')
      for (final m in kModelesSecoursGemini)
        if (m != modele) m,
  ];
  final annulee = ErreurTranscription('Lecture annulée.');
  ErreurTranscription? derniere;
  for (final m in modeles) {
    for (var essai = 1; essai <= 2; essai++) {
      if (suivi?.annule ?? false) throw annulee;
      suivi?.recommencer();
      suivi?.noter('$m : envoi de ${(image.length / 1000).round()} Ko…');
      try {
        final t = await _essai(fournisseur, m, cle, _consigne, image, suivi, transport, delai);
        suivi?.modele = m;
        suivi?.noter('Terminé.', 1);
        return t;
      } on ErreurTranscription catch (e) {
        if (suivi?.annule ?? false) throw annulee;
        if (!e.reessayable) rethrow;
        derniere = e;
        suivi?.noter('$m : ${e.message}');
        if (!e.memeModele || essai == 2) break;
        suivi?.noter('Nouvel essai dans 3 s…');
        await patienter(const Duration(seconds: 3));
      } catch (_) {
        if (suivi?.annule ?? false) throw annulee;
        rethrow;
      }
    }
  }
  throw ErreurTranscription(
      '${modeles.length > 1 ? 'Aucun des ${modeles.length} modèles essayés n\'a répondu' : 'Le modèle n\'a pas répondu'} '
      '(${derniere!.message}). Réessaie plus tard, change de modèle ou utilise « Relire » (hors ligne).',
      statut: derniere.statut);
}

// ------------------------------------------------------------ modèles

class ModeleIA {
  const ModeleIA(this.id, this.nom);
  final String id, nom;
}

/// Modèle Gemini capable de lire une image et de répondre en texte.
bool modeleUtile(String id, Iterable<Object?> methodes) =>
    id.startsWith('gemini') &&
    methodes.contains('generateContent') &&
    !const ['image', 'tts', 'live', 'embedding', 'audio', 'transcri', 'computer', 'robotics', 'research']
        .any(id.contains);

/// Modèles proposés par le service pour cette clé.
Future<List<ModeleIA>> listerModeles(String fournisseur, String cle, {Transport transport = transportHttp}) async {
  if (cle.isEmpty) throw ErreurTranscription('Aucune clé API renseignée.');
  final gemini = fournisseur != 'anthropic';
  ReponseFlux? rep;
  try {
    rep = await transport(
        'GET',
        Uri.parse(gemini
            ? 'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000'
            : 'https://api.anthropic.com/v1/models?limit=100'),
        gemini ? {'x-goog-api-key': cle} : {'x-api-key': cle, 'anthropic-version': '2023-06-01'},
        null,
        null,
        const Duration(seconds: 30));
    final corps = await rep.lignes.join('\n').timeout(const Duration(seconds: 30));
    final j = jsonDecode(corps) as Map;
    if (rep.statut != 200) throw erreurService(rep.statut, j['error']);
    if (gemini) {
      return [
        for (final m in (j['models'] as List? ?? const []).cast<Map>())
          if (modeleUtile('${m['name']}'.replaceFirst('models/', ''),
              m['supportedGenerationMethods'] as List? ?? const []))
            ModeleIA('${m['name']}'.replaceFirst('models/', ''), '${m['displayName'] ?? m['name']}')
      ];
    }
    return [
      for (final m in (j['data'] as List? ?? const []).cast<Map>())
        ModeleIA('${m['id']}', '${m['display_name'] ?? m['id']}')
    ];
  } on TimeoutException {
    throw ErreurTranscription('Le service ne répond pas.', statut: 0);
  } on SocketException {
    throw ErreurTranscription('Pas de connexion internet.');
  } finally {
    rep?.fermer?.call();
  }
}

/// Petite demande sans image : le modèle répond-il maintenant, et en combien de temps ?
Future<({bool ok, String etat})> testerModele(String fournisseur, String modele, String cle,
    {Transport transport = transportHttp}) async {
  final chrono = Stopwatch()..start();
  try {
    await _essai(fournisseur, modele, cle, 'Réponds uniquement : OK', null, null, transport,
        const Duration(seconds: 30));
    return (ok: true, etat: 'Répond en ${(chrono.elapsedMilliseconds / 1000).toStringAsFixed(1)} s');
  } on ErreurTranscription catch (e) {
    return (ok: false, etat: e.message);
  } catch (e) {
    return (ok: false, etat: '$e');
  }
}
