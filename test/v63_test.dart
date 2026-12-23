// V6.3 : fermer les boucles.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/fermeture.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  Topologie topo(Layout l) => calculerTopologie(l, (id) => cat.parId[id]!);
  RailInstance droit(int i, double x, [double y = 0]) =>
      RailInstance(id: 'R$i', defId: 'jouef_droit', x: x, y: y);
  Fermeture fermer(Layout l) {
    final f = fermerBoucles(l, (id) => cat.parId[id]!);
    for (final r in l.rails) {
      final p = f.poses[r.id];
      if (p == null) continue;
      r
        ..x = p.x
        ..y = p.y
        ..cap = p.cap;
    }
    return f;
  }

  test('un écart au-delà du jeu est réparti sur toute la voie', () {
    final l = Layout(id: 't', nom: 't', rails: [
      for (var i = 0; i < 6; i++) droit(i, 222.0 * i),
      droit(6, 222.0 * 6 + 3.5, 5.5),
    ]);
    expect(topo(l).jonctions, hasLength(5));
    final f = fermer(l);
    expect(f.possible, isTrue);
    expect(f.ajoutes, 1);
    final j = topo(l).jonctions;
    expect(j, hasLength(6));
    expect(j.every((e) => e.ecart < 0.1), isTrue);
  });

  test('des extrémités trop éloignées ne bougent pas', () {
    final l = Layout(id: 't', nom: 't', rails: [droit(1, 0), droit(2, 272)]);
    final f = fermer(l);
    expect(f.poses, isEmpty);
    expect(l.rails[1].x, 272);
  });
}
