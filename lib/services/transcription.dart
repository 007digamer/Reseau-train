// V6.7 — Lecture du texte d'une image.
//  - hors ligne (par défaut) : ML Kit sur Android, OCR de Windows sur PC ;
//  - en ligne (facultatif) : API Claude avec la clé de l'utilisateur.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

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

const String _consigne = 'Transcris fidèlement tout le texte de cette page de notice, dans sa langue. '
    'Pour chaque schéma, ajoute entre crochets une courte description des repères et des '
    'branchements. Réponds uniquement avec la transcription.';

class ErreurTranscription implements Exception {
  ErreurTranscription(this.message);
  final String message;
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

/// Réglages de lecture en ligne d'après les paramètres de l'application : une
/// clé et un modèle par service. Qui avait déjà une clé Anthropic la garde.
({String fournisseur, String cle, String modele}) reglagesDepuis(Map<String, dynamic> p, {String? fournisseur}) {
  String lire(String k) => '${p[k] ?? ''}'.trim();
  var f = fournisseur ?? lire('ocr_fournisseur');
  if (!kFournisseurs.containsKey(f)) f = lire('ocr_cle').isNotEmpty ? 'anthropic' : 'gemini';
  final suffixe = f == 'anthropic' ? '' : '_$f';
  final m = lire('ocr_modele$suffixe');
  return (fournisseur: f, cle: lire('ocr_cle$suffixe'), modele: m.isEmpty ? kModelesParDefaut[f]! : m);
}

Future<({String fournisseur, String cle, String modele})> reglagesEnLigne({String? fournisseur}) async =>
    reglagesDepuis(await Storage.lireParametres(), fournisseur: fournisseur);

Future<void> sauverReglagesEnLigne(String fournisseur, String cle, String modele) async {
  final p = await Storage.lireParametres();
  final suffixe = fournisseur == 'anthropic' ? '' : '_$fournisseur';
  p['ocr_fournisseur'] = fournisseur;
  p['ocr_cle$suffixe'] = cle.trim();
  p['ocr_modele$suffixe'] = modele.trim();
  await Storage.sauverParametres(p);
}

/// Texte d'une réponse « generateContent » de Gemini.
String texteGemini(Map<String, dynamic> j) {
  final candidats = j['candidates'];
  if (candidats is! List || candidats.isEmpty) return '';
  final parts = ((candidats.first as Map)['content'] as Map?)?['parts'];
  if (parts is! List) return '';
  return [
    for (final x in parts)
      if (x is Map && x['text'] is String && x['thought'] != true) x['text'] as String
  ].join().trim();
}

String typeImage(List<int> o) {
  if (o.length > 3 && o[0] == 0x89 && o[1] == 0x50) return 'image/png';
  if (o.length > 3 && o[0] == 0x47 && o[1] == 0x49) return 'image/gif';
  if (o.length > 11 && o[0] == 0x52 && o[1] == 0x49 && o[8] == 0x57) return 'image/webp';
  return 'image/jpeg';
}

/// Image réduite à 1600 px : l'envoi coûte moins et reste lisible.
Future<Uint8List> _reduire(Uint8List octets) async {
  final tampon = await ui.ImmutableBuffer.fromUint8List(octets);
  final d = await ui.ImageDescriptor.encoded(tampon);
  if (math.max(d.width, d.height) <= 1600 && octets.length < 3500000) return octets;
  final large = d.width >= d.height;
  final codec = await d.instantiateCodec(targetWidth: large ? 1600 : null, targetHeight: large ? null : 1600);
  final image = (await codec.getNextFrame()).image;
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

Future<String> lireEnLigne(String chemin,
    {required String fournisseur, required String cle, required String modele}) async {
  if (cle.isEmpty) throw ErreurTranscription('Aucune clé API renseignée.');
  final gemini = fournisseur != 'anthropic';
  final octets = await _reduire(await File(chemin).readAsBytes());
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.postUrl(Uri.parse(gemini
        ? 'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(modele)}:generateContent'
        : 'https://api.anthropic.com/v1/messages'));
    req.headers.set('content-type', 'application/json');
    if (gemini) {
      req.headers.set('x-goog-api-key', cle);
    } else {
      req.headers
        ..set('x-api-key', cle)
        ..set('anthropic-version', '2023-06-01');
    }
    final image = base64Encode(octets), type = typeImage(octets);
    req.add(utf8.encode(jsonEncode(gemini
        ? {
            'contents': [
              {
                'parts': [
                  {'text': _consigne},
                  {
                    'inline_data': {'mime_type': type, 'data': image}
                  },
                ]
              }
            ]
          }
        : {
            'model': modele,
            'max_tokens': 4000,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {
                    'type': 'image',
                    'source': {'type': 'base64', 'media_type': type, 'data': image}
                  },
                  {'type': 'text', 'text': _consigne},
                ]
              }
            ],
          })));
    final rep = await req.close().timeout(const Duration(seconds: 120));
    final corps = await rep.transform(utf8.decoder).join().timeout(const Duration(seconds: 120));
    final j = jsonDecode(corps) as Map<String, dynamic>;
    if (rep.statusCode == 429 && gemini) {
      throw ErreurTranscription('Quota gratuit atteint : réessayez dans une minute, ou demain.');
    }
    if (rep.statusCode != 200) {
      throw ErreurTranscription('Lecture en ligne refusée (${rep.statusCode}) : ${(j['error'] as Map?)?['message']}');
    }
    if (gemini) {
      final t = texteGemini(j);
      if (t.isEmpty) throw ErreurTranscription('Le service n\'a renvoyé aucun texte.');
      return t;
    }
    return [
      for (final b in j['content'] as List)
        if ((b as Map)['type'] == 'text') '${b['text']}'
    ].join('\n').trim();
  } on SocketException {
    throw ErreurTranscription('Pas de connexion internet.');
  } finally {
    client.close(force: true);
  }
}
