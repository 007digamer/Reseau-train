// V6.6 : niveaux séparés.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/editor/vue_niveaux.dart';
import 'package:reseaux/logic/niveaux_separes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/theme/theme.dart';

/// Droit au sol, rampe de deux rails, puis plateau à 60 mm, bout à bout.
EditorController montee({bool niveauDeclare = false}) {
  final catalogue = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  final cn = catalogue.parId['jouef_droit']!.connecteurs;
  final pas = (cn[1].pose.offset - cn[0].pose.offset).distance;
  final l = Layout(id: 't', nom: 't', niveaux: [
    Niveau(0, 'Sol', 0),
    if (niveauDeclare) Niveau(1, 'Haut', 60),
  ]);
  const z = [(0.0, 0.0), (0.0, 30.0), (30.0, 60.0), (60.0, 60.0)];
  for (var i = 0; i < z.length; i++) {
    l.rails.add(RailInstance(
        id: 'R${i + 1}', defId: 'jouef_droit', x: i * pas, y: 100, altitudes: {0: z[i].$1, 1: z[i].$2}));
  }
  return EditorController(catalogue: catalogue, layout: l);
}

void main() {
  for (final declare in [true, false]) {
    test('rampe estompée sur les deux niveaux (niveau haut déclaré : $declare)', () {
      final c = montee(niveauDeclare: declare);
      final k = separerNiveaux(c.layout, c.def, c.topo);
      expect(k.map((e) => e.altitude), [0, 60]);
      expect(k[0].pleins, {'R1'});
      expect(k[1].pleins, {'R4'});
      expect(k[0].pales, {'R2', 'R3'});
      expect(k[1].pales, {'R2', 'R3'});
      expect(k[0].liaisons.single.vers, 60);
      expect(k[1].liaisons.single.vers, 0);
    });
  }

  test('plan à plat : un seul niveau', () {
    final c = montee();
    c.appliquer(() {
      for (final r in c.layout.rails) {
        r.altitudes.clear();
      }
    });
    final k = separerNiveaux(c.layout, c.def, c.topo);
    expect(k.single.pleins.length, 4);
    expect(k.single.pales, isEmpty);
  });

  testWidgets('la vue dessine les deux niveaux et se ferme', (t) async {
    final c = montee();
    var ferme = false;
    final scale = c.scale;
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(body: VueNiveaux(c: c, trains: true, onFermer: () => ferme = true))));
    await t.pumpAndSettle();
    expect(find.text('Sol (0 mm)'), findsOneWidget);
    expect(find.text('Plateau (60 mm)'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('fermer-niveaux')));
    expect(ferme, isTrue);
    await t.pumpWidget(const SizedBox());
    expect(c.scale, scale);
  });
}
