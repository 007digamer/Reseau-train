// V7.1 — Sauvegardes .zip, dossiers synchronisés, clés hors de Documents,
// lecture en ligne (secours, annulation) et modèles.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/model/options_croquis.dart';
import 'package:reseaux/screens/modeles_screen.dart';
import 'package:reseaux/screens/suivi_lecture.dart';
import 'package:reseaux/services/cloud/comptes.dart';
import 'package:reseaux/services/cloud/depot.dart';
import 'package:reseaux/services/cloud/sauvegarde_totale.dart';
import 'package:reseaux/services/donnees.dart';
import 'package:reseaux/services/secrets.dart';
import 'package:reseaux/services/transcription.dart';
import 'package:reseaux/theme/theme.dart';

Uint8List o(String s) => Uint8List.fromList(utf8.encode(s));

/// Service d'IA simulé : [reponses] par modèle.
Transport faux(Map<String, List<(int, String)>> reponses, List<String> appels) =>
    (methode, url, enTetes, corps, suivi, delai) async {
      final m = url.pathSegments.last.split(':').first;
      appels.add(m);
      final liste = reponses[m] ?? [(404, '{}')];
      final r = liste.length > 1 ? liste.removeAt(0) : liste.first;
      return ReponseFlux(r.$1, Stream.fromIterable(const LineSplitter().convert(r.$2)));
    };

String sse(List<String> morceaux, {String fin = 'STOP'}) => [
      for (final (i, t) in morceaux.indexed)
        'data: ${jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': t}
                    ]
                  },
                  if (i == morceaux.length - 1) 'finishReason': fin
                }
              ]
            })}\n'
    ].join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('v71'));
  tearDown(() async {
    Secrets.dossierTest = null;
    await tmp.delete(recursive: true);
  });

  Future<String> image() async => (await File('${tmp.path}/p.jpg').writeAsString('x')).path;

  Future<String> lire(Map<String, List<(int, String)>> reponses, List<String> appels,
          {SuiviLecture? suivi, bool secours = true}) async =>
      lireEnLigne(await image(),
          fournisseur: 'gemini',
          cle: 'k',
          modele: 'gemini-3.8-flash',
          secours: secours,
          suivi: suivi,
          transport: faux(reponses, appels),
          preparer: (b) async => b,
          patienter: (_) async {});

  test('saturation : nouvel essai puis modèle de secours', () async {
    final appels = <String>[];
    final suivi = SuiviLecture();
    final t = await lire({
      'gemini-3.8-flash': [(503, '{"error":{"message":"high demand"}}')],
      'gemini-3.5-flash-lite': [(200, sse(['Bon', 'jour']))],
    }, appels, suivi: suivi);
    expect(t, 'Bonjour');
    expect(appels, ['gemini-3.8-flash', 'gemini-3.8-flash', 'gemini-3.5-flash-lite']);
    expect(suivi.modele, 'gemini-3.5-flash-lite');
    expect(suivi.avancement, 1);
    expect(suivi.journal.join(), contains('saturé'));
  });

  test('quota : modèle suivant sans insister ; clé refusée : arrêt', () async {
    var appels = <String>[];
    await lire({
      'gemini-3.8-flash': [(429, '{}')],
      'gemini-3.5-flash-lite': [(200, sse(['ok']))],
    }, appels);
    expect(appels, ['gemini-3.8-flash', 'gemini-3.5-flash-lite']);

    appels = <String>[];
    await expectLater(
        lire({
          'gemini-3.8-flash': [(403, '{"error":{"message":"non"}}')]
        }, appels),
        throwsA(isA<ErreurTranscription>()));
    expect(appels.length, 1);
  });

  test('tous saturés ou réponse coupée : message clair', () async {
    await expectLater(
        lire({
          'gemini-3.8-flash': [(200, 'data: {"candidates":[{"content":{"parts":[{"text":"a"}]}}]}')]
        }, [], secours: false),
        throwsA(predicate((e) => '$e'.contains('coupée'))));
  });

  test('annulation : aucun autre essai', () async {
    final appels = <String>[];
    final suivi = SuiviLecture()..annuler();
    await expectLater(lire({}, appels, suivi: suivi), throwsA(predicate((e) => '$e'.contains('annulée'))));
    expect(appels, isEmpty);
  });

  test('modèles : filtre, liste et test', () async {
    expect(modeleUtile('gemini-3.8-flash', ['generateContent']), isTrue);
    expect(modeleUtile('gemini-3.1-flash-image', ['generateContent']), isFalse);
    expect(modeleUtile('gemini-embedding-2', ['embedContent']), isFalse);
    final r = await testerModele('gemini', 'gemini-3.8-flash', 'k',
        transport: faux({
          'gemini-3.8-flash': [(503, '{}')]
        }, []));
    expect(r.ok, isFalse);
    expect(r.etat, contains('saturé'));
  });

  test('image envoyée : JPEG de 1600 px au plus', () async {
    final r = ui.PictureRecorder();
    ui.Canvas(r).drawRect(const ui.Rect.fromLTWH(0, 0, 10, 10), ui.Paint());
    final img = await r.endRecording().toImage(2000, 1000);
    final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final jpeg = await preparerImage(png);
    expect(jpeg.sublist(0, 2), [0xFF, 0xD8]);
    final d = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(jpeg));
    expect((d.width, d.height), (1600, 800));
  });

  test('zip : relu tel quel, copies seulement si changement, dix gardées', () async {
    final f = {'projets/p1.json': o('{"nom":"Salon"}'), 'parametres.json': o('{}')};
    final z = encoderZip(f);
    expect(decoderSauvegarde(z).keys.toSet(), f.keys.toSet());
    expect(decoderSauvegarde(encoderFichier(f)).keys.toSet(), f.keys.toSet());
    expect(() => decoderSauvegarde(o('PK pas un zip')), throwsA(isA<ErreurCloud>()));

    final d = Directory('${tmp.path}/nuage');
    var jour = DateTime(2027);
    Future<bool> sauver(Map<String, Uint8List> x) => sauverZip(d, x,
        idAppareil: 'abc', appareil: 'PC', maintenant: jour = jour.add(const Duration(days: 1)));
    expect(await sauver({'parametres.json': o('{}')}), isFalse);
    expect(await sauver(f), isTrue);
    expect(await sauver(f), isFalse);
    for (var i = 0; i < kZipGardes + 3; i++) {
      expect(await sauver({'projets/p1.json': o('{"n":$i}')}), isTrue);
    }
    final zips = await listerZips(d);
    expect(zips.length, kZipGardes);
    expect(utf8.decode(decoderZip(await zips.first.readAsBytes())['projets/p1.json']!), '{"n":${kZipGardes + 2}}');
  });

  test('dossiers OneDrive et Google Drive détectés', () {
    const presents = {r'C:\Users\a\OneDrive', r'G:\Mon Drive'};
    final d = dossiersSynchronises(
        env: {'OneDrive': r'C:\Users\a\OneDrive', 'OneDriveConsumer': r'C:\Users\a\OneDrive'},
        existe: presents.contains,
        windows: true,
        sep: r'\');
    expect([for (final x in d) x.nom], ['OneDrive', 'Google Drive']);
    expect(d.last.chemin, r'G:\Mon Drive\Reseaux-sauvegarde');
    expect(dossiersSynchronises(windows: false), isEmpty);
  });

  test('identifiants : fichier JSON de Google', () {
    expect(lireJsonGoogle('{"installed":{"client_id":"i","client_secret":"s"}}'), (client: 'i', secret: 's'));
    expect(lireJsonGoogle('{"a":1}'), isNull);
    expect(lireJsonGoogle('pas du json'), isNull);
  });

  test('clés et connexions sorties de Documents', () async {
    final racine = await Directory('${tmp.path}/docs').create();
    Secrets.dossierTest = Directory('${tmp.path}/prive');
    await File('${racine.path}/cloud.json').writeAsString('{"appareil":"x"}');
    await File('${racine.path}/parametres.json').writeAsString('{"theme":"clair","ocr_cle_gemini":"K"}');
    await Secrets.migrer(racine: racine);
    await Secrets.migrer(racine: racine);
    expect(await File('${racine.path}/cloud.json').exists(), isFalse);
    expect(await File('${tmp.path}/prive/cloud.json').readAsString(), '{"appareil":"x"}');
    expect((await Secrets.lire())['ocr_cle_gemini'], 'K');
    expect(jsonDecode(await File('${racine.path}/parametres.json').readAsString()), {'theme': 'clair'});

    final lieux = await inventaire(racine: racine, prive: Secrets.dossierTest);
    expect(lieux.firstWhere((l) => l.chemin.endsWith('secrets.json')).fichiers, 1);
    expect(lieux.firstWhere((l) => l.titre == 'Réseaux').resume, 'vide');
  });

  test('export sans mot de passe Wi-Fi', () {
    final r = sansMotDePasseWifi('{"electrique":{"croquis":{"cle":"secret123","ssid":"a"}}}');
    expect(r, isNot(contains('secret123')));
    expect(r, contains('ssid'));
  });

  testWidgets('progression affichée et annulable', (tester) async {
    final suivi = SuiviLecture();
    await tester.pumpWidget(
        MaterialApp(theme: construireTheme(Brightness.light), home: Scaffold(body: PanneauSuivi(suivi))));
    suivi.noter('En attente du modèle…', 0.4);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('En attente du modèle…'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    expect(suivi.annule, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('choix du modèle : liste du service et test', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: ModelesScreen(
            fournisseur: 'gemini',
            cle: 'k',
            actuel: 'gemini-3.8-flash',
            transport: (methode, url, enTetes, corps, suivi, delai) async => methode == 'GET'
                ? ReponseFlux(
                    200,
                    Stream.value(jsonEncode({
                      'models': [
                        {
                          'name': 'models/gemini-3.8-flash',
                          'displayName': 'Gemini 3.8 Flash',
                          'supportedGenerationMethods': ['generateContent']
                        }
                      ]
                    })))
                : ReponseFlux(503, Stream.value('{}')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tester'));
    await tester.pumpAndSettle();
    expect(find.textContaining('service saturé'), findsOneWidget);
  });
}
