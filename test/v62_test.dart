// V6.2 : jeu des raccords.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  // Deux droits de 222 mm séparés de [ecart] mm.
  Layout plan(double ecart) => Layout(id: 't', nom: 't', rails: [
        RailInstance(id: 'R1', defId: 'jouef_droit'),
        RailInstance(id: 'R2', defId: 'jouef_droit', x: 222 + ecart),
      ]);
  Topologie topo(Layout l) => calculerTopologie(l, (id) => cat.parId[id]!);

  test('un écart de 3 mm se raccorde et est signalé', () {
    final j = topo(plan(3)).jonctions.single;
    expect(j.ecart, closeTo(3, 0.001));
    expect(j.forcee, isTrue);
  });

  test('au-delà du jeu, pas de raccord ; jeu réglable et enregistré', () {
    expect(topo(plan(6)).jonctions, isEmpty);
    final l = plan(6)..jeuJonction = 8;
    expect(topo(l).jonctions, hasLength(1));
    expect(Layout.fromJson(l.toJson()).jeuJonction, 8);
    expect(topo(plan(3)..jeuJonction = 1).jonctions, isEmpty);
  });

  test('un raccord exact n\'est pas signalé', () {
    expect(topo(plan(0)).jonctions.single.forcee, isFalse);
  });
}
