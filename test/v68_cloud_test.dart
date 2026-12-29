// V6.8 — Sauvegarde cloud (dossier, Google Drive et OneDrive simulés) et clé
// API gratuite.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/services/cloud/comptes.dart';
import 'package:reseaux/services/cloud/depot.dart';
import 'package:reseaux/services/cloud/sauvegarde_totale.dart';
import 'package:reseaux/services/transcription.dart';

Uint8List o(String s) => Uint8List.fromList(utf8.encode(s));

Reponse rep(Object j, [int code = 200, Map<String, String> h = const {}]) => Reponse(code, o(jsonEncode(j)), h);

/// Google Drive et OneDrive en mémoire.
class FauxNuage {
  final Map<String, Uint8List> fichiers = {};
  final Map<String, String> enCours = {};
  final List<String> jetonsVus = [];

  Future<Reponse> requete(String m, Uri u, {Map<String, String> enTetes = const {}, List<int>? corps}) async {
    final url = u.toString();
    if (url.endsWith('/token')) return rep({'access_token': 'acces', 'refresh_token': 'nouveau'});
    if (u.host == 'ailleurs') {
      expect(enTetes.containsKey('authorization'), isFalse);
      return Reponse(200, fichiers[u.pathSegments.last]!);
    }
    jetonsVus.add(enTetes['authorization'] ?? '');
    if (u.host == 'graph.microsoft.com') {
      if (url.contains('/children')) {
        return rep({
          'value': [for (final n in fichiers.keys) {'name': n}]
        });
      }
      final nom = url.split('approot:/').last.split(':').first;
      if (m == 'PUT') {
        fichiers[nom] = Uint8List.fromList(corps!);
        return rep({}, 201);
      }
      if (m == 'DELETE') {
        fichiers.remove(nom);
        return rep({}, 204);
      }
      return Reponse(302, Uint8List(0), {'location': 'https://ailleurs/$nom'});
    }
    // Google Drive : identifiant = nom.
    if (u.path.startsWith('/upload/')) {
      if (m == 'POST') {
        enCours['envoi'] = '${(jsonDecode(utf8.decode(corps!)) as Map)['name']}';
        return rep({}, 200, {'location': 'https://www.googleapis.com/upload/drive/v3/files?session=1'});
      }
      fichiers[enCours['envoi']!] = Uint8List.fromList(corps!);
      return rep({'id': enCours['envoi']});
    }
    if (u.queryParameters.containsKey('q')) {
      final q = u.queryParameters['q']!;
      return rep({
        'files': q.contains('folder')
            ? [{'id': 'dossier'}]
            : [for (final n in fichiers.keys) {'id': n, 'name': n}]
      });
    }
    final nom = u.pathSegments.last;
    if (m == 'DELETE') {
      fichiers.remove(nom);
      return rep({}, 204);
    }
    return Reponse(200, fichiers[nom]!);
  }
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('v68'));
  tearDown(() => tmp.delete(recursive: true));

  Future<Directory> donnees(String nom) async {
    final r = Directory('${tmp.path}/$nom');
    Future<void> ecrire(String c, String s) async {
      final f = File('${r.path}/$c');
      await f.parent.create(recursive: true);
      await f.writeAsString(s);
    }

    await ecrire('projets/p1.json', '{"id":"p1"}');
    await ecrire('documents/index.json', '{"documents":[{"id":"D1","titre":"a"}]}');
    await ecrire('documents/D1_1.jpg', 'image');
    await ecrire('parametres.json', '{"theme":"sombre","ocr_cle_gemini":"SECRET","ocr_cle":"SECRET","liaison":"usb"}');
    await ecrire('cloud.json', '{"google":{"jeton":"SECRET"}}');
    await ecrire('sauvegardes/p1/x.json', '{}');
    return r;
  }

  test('ni clés ni connexions dans la sauvegarde', () async {
    final f = await collecter(await donnees('a'), kParties.keys.toSet());
    expect(f.keys.toSet(), {'projets/p1.json', 'documents/index.json', 'documents/D1_1.jpg', 'parametres.json'});
    expect(utf8.decode(f['parametres.json']!), '{"theme":"sombre"}');
    final r = await collecter(await donnees('b'), {'reseaux'});
    expect(r.keys, ['projets/p1.json']);
  });

  test('dossier : envoi des seuls changements, restauration, purge', () async {
    final depot = DepotDossier(Directory('${tmp.path}/nuage'));
    final source = await donnees('a');
    var jour = DateTime(2026, 1, 1);
    Future<int?> sauver() async => sauvegarderVers(depot, await collecter(source, kParties.keys.toSet()),
        idAppareil: 'abc', appareil: 'PC', maintenant: jour = jour.add(const Duration(days: 1)));

    expect(await sauver(), 4);
    expect(await sauver(), isNull);
    for (var i = 0; i < kManifestesGardes + 3; i++) {
      await File('${source.path}/projets/p1.json').writeAsString('{"id":"p1","n":$i}');
      expect(await sauver(), 1);
    }
    final noms = await depot.lister();
    expect(manifestesTries(noms).length, kManifestesGardes);
    expect(noms.where((n) => n.startsWith('b_')).length, kManifestesGardes + 3);

    final dernier = (await listerSauvegardes(depot)).first;
    expect(dernier.appareil, 'PC');
    expect(dernier.reseaux, 1);
    final cible = Directory('${tmp.path}/cible');
    await File('${cible.path}/parametres.json').create(recursive: true);
    await File('${cible.path}/parametres.json').writeAsString('{"ocr_cle_gemini":"LOCALE"}');
    await File('${cible.path}/documents/index.json').create(recursive: true);
    await File('${cible.path}/documents/index.json').writeAsString('{"documents":[{"id":"D2"}]}');
    await restaurerDans(cible, await telecharger(depot, dernier), kParties.keys.toSet());
    expect(await File('${cible.path}/projets/p1.json').readAsString(), '{"id":"p1","n":${kManifestesGardes + 2}}');
    final p = jsonDecode(await File('${cible.path}/parametres.json').readAsString()) as Map;
    expect(p['ocr_cle_gemini'], 'LOCALE');
    expect(p['theme'], 'sombre');
    final docs = jsonDecode(await File('${cible.path}/documents/index.json').readAsString()) as Map;
    expect([for (final d in docs['documents'] as List) (d as Map)['id']], ['D1', 'D2']);
  });

  test('fichier unique, chemins hostiles refusés', () async {
    final f = {'projets/p1.json': o('{}'), 'projets/../../mal': o('x')};
    final relu = decoderFichier(encoderFichier(f));
    expect(relu.keys, f.keys);
    expect(await restaurerDans(Directory('${tmp.path}/c'), relu, {'reseaux'}), 1);
    expect(await File('${tmp.path}/mal').exists(), isFalse);
    expect(() => decoderFichier(o('autre chose')), throwsA(isA<ErreurCloud>()));
  });

  for (final service in Service.values) {
    test('${service.name} : sauvegarde et relecture', () async {
      final nuage = FauxNuage();
      final compte = Compte(service, client: 'id', secret: 's', jeton: 'ancien');
      DepotCloud depot() => service == Service.google
          ? DepotDrive(compte, requete: nuage.requete)
          : DepotOneDrive(compte, requete: nuage.requete);
      final f = {'projets/p1.json': o('{"id":"p1"}')};
      expect(await sauvegarderVers(depot(), f, idAppareil: 'abc', appareil: 'PC'), 1);
      expect(await sauvegarderVers(depot(), f, idAppareil: 'abc', appareil: 'PC'), isNull);
      final d = depot();
      final lu = await telecharger(d, (await listerSauvegardes(d)).single);
      expect(utf8.decode(lu['projets/p1.json']!), '{"id":"p1"}');
      expect(compte.jeton, 'nouveau');
      expect(nuage.jetonsVus.toSet(), {'Bearer acces'});
    });
  }

  test('connexion par code : attente puis jeton', () async {
    final reponses = [
      rep({'user_code': 'ABCD', 'verification_url': 'https://x', 'device_code': 'd', 'interval': 1, 'expires_in': 30}),
      rep({'error': 'authorization_pending'}, 428),
      rep({'refresh_token': 'R'}),
    ];
    Future<Reponse> requete(String m, Uri u, {Map<String, String> enTetes = const {}, List<int>? corps}) async =>
        reponses.removeAt(0);
    final c = Compte(Service.google, client: 'id', secret: 's');
    final code = await demanderCode(c, requete: requete);
    expect(code.code, 'ABCD');
    await attendreValidation(c, code, requete: requete, patienter: (_) async {});
    expect(c.jeton, 'R');
  });

  test('lecture en ligne : Gemini gratuit par défaut, clé Claude existante conservée', () {
    expect(reglagesDepuis({}).fournisseur, 'gemini');
    expect(reglagesDepuis({'ocr_cle': 'sk'}).fournisseur, 'anthropic');
    expect(reglagesDepuis({'ocr_cle': 'sk', 'ocr_fournisseur': 'gemini', 'ocr_cle_gemini': 'g'}).cle, 'g');
    expect(
        texteGemini({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Notice'}
                ]
              }
            }
          ]
        }),
        'Notice');
    expect(texteGemini({}), '');
  });
}
