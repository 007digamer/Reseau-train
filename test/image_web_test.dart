// V3.2 : image par adresse web — diagnostic précis des échecs.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/services/image_web.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

void main() {
  late HttpServer serveur;
  late Uri base;
  final agents = <String>[];

  setUpAll(() async {
    // flutter_test remplace HttpClient par un faux (réponses 400) : on rétablit le vrai.
    HttpOverrides.global = null;
    serveur = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${serveur.port}');
    serveur.listen((req) async {
      agents.add(req.headers.value(HttpHeaders.userAgentHeader) ?? '');
      final r = req.response;
      switch (req.uri.path) {
        case '/ok.png':
          r.headers.contentType = ContentType('image', 'png');
          r.add(_png);
        case '/redir':
          r.statusCode = 302;
          r.headers.set(HttpHeaders.locationHeader, '/ok.png');
        case '/boucle':
          r.statusCode = 302;
          r.headers.set(HttpHeaders.locationHeader, '/boucle');
        case '/403':
          r.statusCode = 403;
        case '/404':
          r.statusCode = 404;
        case '/page':
          r.headers.contentType = ContentType.html;
          r.write('<!DOCTYPE html><html><head></head><body>Bonjour</body></html>');
        case '/svg':
          r.write('<svg xmlns="http://www.w3.org/2000/svg"></svg>');
        case '/vide':
          break;
        case '/lent':
          await Future<void>.delayed(const Duration(seconds: 3));
          r.add(_png);
        default:
          r.statusCode = 500;
      }
      await r.close();
    });
  });

  tearDownAll(() => serveur.close(force: true));
  setUp(viderCacheImagesWeb);

  Future<String> echec(String chemin, {Duration? delai}) async {
    try {
      await chargerImageWeb(base.resolve(chemin), delai: delai ?? const Duration(seconds: 5));
    } on ErreurImageWeb catch (e) {
      return e.message;
    }
    return 'AUCUNE ERREUR';
  }

  test('image directe : octets PNG reconnus, agent navigateur envoyé (pas « Dart/ »)', () async {
    final o = await chargerImageWeb(base.resolve('/ok.png'));
    expect(reconnaitreImage(o), FormatImage.png);
    expect(agents.last, startsWith('Mozilla/5.0'));
    expect(agents.last, isNot(contains('Dart')));
  });

  test('redirection suivie ; boucle de redirections refusée', () async {
    expect(reconnaitreImage(await chargerImageWeb(base.resolve('/redir'))), FormatImage.png);
    expect(await echec('/boucle'), contains('redirections'));
  });

  test('messages explicites : 403, 404, page web, SVG, réponse vide, délai', () async {
    expect(await echec('/403'), contains('refuse l\'accès'));
    expect(await echec('/404'), contains('introuvable'));
    expect(await echec('/page'), contains('page web'));
    expect(await echec('/svg'), contains('SVG'));
    expect(await echec('/vide'), contains('sans contenu'));
    expect(await echec('/lent', delai: const Duration(milliseconds: 600)), contains('délai'));
    expect(await echec('/inconnu'), contains('en panne'));
  });

  test('hors ligne / port fermé : message de connexion', () async {
    final m = await (() async {
      try {
        await chargerImageWeb(Uri.parse('http://127.0.0.1:1/x.png'), delai: const Duration(seconds: 3));
      } on ErreurImageWeb catch (e) {
        return e.message;
      }
      return 'AUCUNE ERREUR';
    })();
    expect(m, anyOf(contains('inaccessible'), contains('délai')));
  });

  test('schéma refusé et reconnaissance des formats', () async {
    expect(
        () => chargerImageWeb(Uri.parse('ftp://exemple.fr/a.png')), throwsA(isA<ErreurImageWeb>()));
    expect(reconnaitreImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])), FormatImage.jpeg);
    expect(reconnaitreImage(Uint8List.fromList(utf8.encode('GIF89a......'))), FormatImage.gif);
    expect(() => reconnaitreImage(Uint8List.fromList(utf8.encode('quelque chose'))), throwsA(isA<ErreurImageWeb>()));
  });
}
