// V6.1 : noms qui suivent le zoom, mètre ruban.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/editor/etiquettes.dart';
import 'package:reseaux/editor/mesure.dart';

void main() {
  test('les noms rétrécissent au dézoom puis disparaissent', () {
    expect(tailleEtiquette(1), 11);
    expect(tailleEtiquette(0.4), 11);
    expect(tailleEtiquette(0.3), closeTo(8.25, 0.001));
    expect(tailleEtiquette(0.1), isNull);
  });

  test('distances lisibles', () {
    expect(texteDistance(8), '8 mm');
    expect(texteDistance(371), '37,1 cm');
    expect(texteDistance(1250), '1,250 m');
    expect(Mesure(Offset.zero, const Offset(30, 40)).longueur, 50);
  });

  test('mètre ruban : toucher deux points, accrochage, suppression', () {
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: Layout(id: 't', nom: 't'))
      ..scale = 1
      ..pan = Offset.zero
      ..changerMode(ModeEdition.mesure);
    c.layout.support.clear();
    c.tap(const Offset(100, 100));
    c.tap(const Offset(400, 100));
    expect(c.mesures.single.longueur, closeTo(300, 0.001));
    // Glisser l'extrémité B pour l'ajuster.
    c.debutGeste(const Offset(400, 100), 1);
    expect(c.mesures.length, 1);
    c.finGeste();
    c.supprimer();
    expect(c.mesures, isEmpty);
    // Un premier point abandonné en changeant d'outil ne reste pas.
    c.tap(const Offset(10, 10));
    c.changerMode(ModeEdition.selection);
    expect(c.mesures, isEmpty);
  });
}
