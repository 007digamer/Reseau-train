// Mesure temporaire : ancienne et nouvelle projection sur un grand plan.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/view3d/scene3d.dart';

import 'projection_v64_tmp.dart' as ancien;

void main() {
  test('mesure 3D', () {
    final l = Layout.nouveau('t', 't');
    for (var i = 0; i < 200; i++) {
      l.rails.add(RailInstance(id: 'R$i', defId: i.isEven ? 'jouef_contact' : 'jouef_aig_g', x: 100.0 + 250 * (i % 14), y: 100.0 + 110 * (i ~/ 14)));
    }
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null), layout: l);
    final sc = Scene3D.construire(c.layout, c.def, c.topo);
    final cam = Camera3D()..cadrer(sc.reperes, const Size(1200, 700));
    final old = ancien.Camera3D()..cadrer(sc.reperes, const Size(1200, 700));
    double mesure(void Function() f) {
      for (var i = 0; i < 20; i++) {
        f();
      }
      final t = Stopwatch()..start();
      for (var i = 0; i < 60; i++) {
        f();
      }
      return t.elapsedMicroseconds / 60000;
    }

    const s = Size(1200, 700);
    final a = mesure(() => ancien.projeterMaillages([sc.statique], old, s));
    final b = mesure(() => projeterMaillages([sc.statique], cam, s));
    final m = mesure(() => projeterMaillages([sc.statique], cam, s, null, null, 0xFFCFC8B8, true));
    final cache = CacheProjection();
    final vide = Maillage();
    final col = projeterMaillages([vide], cam, s);
    final segCol = Int32List(sc.segCles.length);
    final d = mesure(() => fusionner(cache.decor(sc, cam, s, segCol, null, false), col));
    // ignore: avoid_print
    print('PERF3D triangles=${sc.statique.nbTriangles} avant=$a ms apres=$b ms mouvement=$m ms immobile=$d ms');
  });
}
