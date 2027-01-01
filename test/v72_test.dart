// V7.2 — Extensions : données des plans, éléments, fichiers publiés, éditeur.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/addons/api.dart';
import 'package:reseaux/addons/bibliotheque.dart';
import 'package:reseaux/addons/elements.dart';
import 'package:reseaux/addons/registre.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/services/mise_a_jour.dart';

class _Essai extends Addon {
  const _Essai();
  @override
  String get id => 'essai';
  @override
  String get nom => 'Essai';
  @override
  String get version => '1.0.0';
  @override
  List<TypeElement> get elements => [
        TypeElement(
          id: 'droit',
          nom: 'Droit',
          longueur: 100,
          largeur: 40,
          extremites: const [Extremite(-50, 0, 180), Extremite(50, 0, 0)],
          dessiner: (canvas, d) {},
        )
      ];
}

void main() {
  late List<Addon> avant;
  setUp(() {
    avant = Registre.addons;
    Registre.addons = [const _Essai()];
  });
  tearDown(() => Registre.addons = avant);

  test('données d\'extension conservées, même sans l\'extension', () {
    final l = Layout(id: 'a', nom: 'a', addons: {
      'absente': {
        'version': '9.9.9',
        'reglage': true,
        'elements': [
          {'id': 'E1', 'type': 'x', 'x': 1, 'y': 2, 'cap': 0, 'futur': 'gardé'}
        ]
      }
    });
    final relu = Layout.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>);
    expect(jsonEncode(relu.addons), jsonEncode(l.addons));
    expect(elementsPoses(relu.addons), isEmpty);
    expect(elementsMasques(relu.addons), 1);
    expect(Layout(id: 'b', nom: 'b').toJson().containsKey('addons'), isFalse);
  });

  test('ajout, sélection au toucher, accroche des extrémités, retrait', () {
    const a = _Essai();
    final t = a.elements.first;
    final d = <String, dynamic>{};
    final un = ajouterElement(d, a, t, Offset.zero);
    final deux = ajouterElement(d, a, t, const Offset(105, 4), cap: 180);
    expect([un.id, deux.id], ['E1', 'E2']);
    expect(elementSousPoint(d, const Offset(10, 10), 0)?.cle, 'essai/E1');
    expect(elementSousPoint(d, const Offset(0, 100), 0), isNull);
    final acc = accroche(deux, elementsPoses(d), 20)!;
    deux.placer(acc.$1, acc.$2);
    expect(deux.x, closeTo(100, 1e-6));
    expect(deux.y, closeTo(0, 1e-6));
    expect(extremiteLibre(un, elementsPoses(d))!.$1.dx, closeTo(-50, 1e-6));
    supprimerElement(d, un);
    supprimerElement(d, deux);
    expect(d, isEmpty);
  });

  test('éditeur : poser, enchaîner, tourner, supprimer, annuler', () {
    final cat = Catalogue.construire(File(Catalogue.chemin).readAsStringSync(), null);
    final c = EditorController(catalogue: cat, layout: Layout(id: 'a', nom: 'a'))..definirTaille(const Size(800, 600));
    const a = _Essai();
    c.ajouterElement(a, a.elements.first);
    c.ajouterElement(a, a.elements.first);
    final poses = elementsPoses(c.layout.addons);
    expect((poses[1].position - poses[0].position).distance, closeTo(100, 1e-6));
    c.tournerSelection(90);
    expect(c.elementSelectionne!.cap, closeTo(90, 1e-6));
    c.supprimer();
    expect(elementsPoses(c.layout.addons), hasLength(1));
    c.annuler();
    expect(elementsPoses(c.layout.addons), hasLength(2));
  });

  test('éditeur : un glissé déplace l\'élément et s\'annule', () {
    final cat = Catalogue.construire(File(Catalogue.chemin).readAsStringSync(), null);
    final c = EditorController(catalogue: cat, layout: Layout(id: 'a', nom: 'a'))..definirTaille(const Size(800, 600));
    const a = _Essai();
    c.ajouterElement(a, a.elements.first);
    final depart = c.elementSelectionne!.position;
    final ecran = c.versEcran(depart);
    c.debutGeste(ecran, 1);
    c.majGeste(ScaleUpdateDetails(localFocalPoint: ecran + const Offset(60, 0), focalPoint: ecran, pointerCount: 1));
    c.finGeste();
    expect(c.elementSelectionne!.x, greaterThan(depart.dx + 50));
    c.annuler();
    expect(elementsPoses(c.layout.addons).single.x, closeTo(depart.dx, 1e-6));
  });

  test('nom des fichiers publiés et publication de même version', () {
    expect(nomVariante('Reseaux-Setup.exe', []), 'Reseaux-Setup.exe');
    expect(nomVariante('reseaux-android.apk', ['z', 'faller']), 'reseaux-android-faller-z.apk');
    final j = {
      'tag_name': 'v7.2.0',
      'assets': [
        {
          'name': 'Reseaux-Setup-faller.exe',
          'browser_download_url': 'https://github.com/$kDepot/releases/download/v7.2.0/Reseaux-Setup-faller.exe',
          'digest': 'sha256:${'a' * 64}',
        }
      ]
    };
    MiseAJour? lire(String actuelle, bool meme) =>
        lirePublication(j, actuelle: actuelle, fichier: 'Reseaux-Setup-faller.exe', memeVersion: meme);
    expect(lire('7.2.0', false), isNull);
    expect(lire('7.2.0', true), isNotNull);
    expect(lire('7.3.0', true), isNull);
  });

  test('catalogue livré : entrées valides et compatibles', () {
    final l = lireCatalogueAddons(File(kCatalogueAddons).readAsStringSync());
    expect(l, isNotEmpty);
    for (final e in l) {
      expect(e.api, kApiAddons);
    }
  });
}
