// Vue 3D : orientation de la caméra, ordre de profondeur, découpage au plan
// proche et cadrage automatique.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/view3d/scene3d.dart';

final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 300});
TrackDef resoudre(String id) => id == 'd' ? droit : TrackDef.inconnu(id);

/// Table en C par défaut, avec des rails sur ses trois branches.
Layout plan() {
  final l = Layout.nouveau('t', 't');
  var i = 0;
  for (final s in l.support) {
    l.rails.add(RailInstance(id: 'R${++i}', defId: 'd', x: s.x + 40, y: s.y + s.hauteur / 2));
  }
  return l;
}

Scene3D scene([double exag = 1]) {
  final l = plan();
  return Scene3D.construire(l, resoudre, calculerTopologie(l, resoudre), exag: exag);
}

/// Tablette Galaxy Tab S5e en paysage, moins la colonne d'icônes.
const tablette = Size(1080, 710);

final aiguille = TrackDef.fromJson(
    {'id': 'a', 'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600, 'angle': 15, 'cote': 'gauche'});
TrackDef resoudreAig(String id) => id == 'a' ? aiguille : (id == 'd' ? droit : TrackDef.inconnu(id));

void main() {
  test('la caméra est au-dessus de la table : plus haut = plus près', () {
    final cam = Camera3D()
      ..dist = 3000
      ..yaw = 0.7;
    for (final p in [Camera3D.pitchMin, 0.6, 1.1, Camera3D.pitchMax]) {
      cam.pitch = p;
      expect(cam.versCamera(0, 100, 0).d, lessThan(cam.versCamera(0, 0, 0).d));
    }
  });

  test('vue de dessus : même orientation que le plan 2D', () {
    final cam = Camera3D()
      ..dist = 3000
      ..yaw = 0
      ..pitch = Camera3D.pitchMax;
    final o = cam.projeter(0, 0, 0, tablette)!;
    expect(cam.projeter(100, 0, 0, tablette)!.dx, greaterThan(o.dx));
    expect(cam.projeter(0, 0, 100, tablette)!.dy, greaterThan(o.dy));
  });

  test('le fond de la table est plus loin que le bord avant', () {
    final cam = Camera3D()
      ..dist = 3000
      ..yaw = 0
      ..pitch = 0.5;
    expect(cam.versCamera(0, 0, -500).d, greaterThan(cam.versCamera(0, 0, 500).d));
    expect(cam.projeter(0, 0, -500, tablette)!.dy, lessThan(cam.projeter(0, 0, 500, tablette)!.dy));
  });

  test('cadrage par défaut : toute la table visible et bien remplie', () {
    final sc = scene();
    for (final taille in [tablette, const Size(1600, 900), const Size(700, 900)]) {
      final cam = Camera3D()..cadrer(sc.reperes, taille);
      var r = Rect.fromCircle(center: cam.projeter(cam.tx, cam.ty, cam.tz, taille)!, radius: 0);
      for (final p in sc.reperes) {
        final e = cam.projeter(p[0], p[1], p[2], taille)!;
        expect((Offset.zero & taille).deflate(1).contains(e), isTrue, reason: '$taille $e');
        r = r.expandToInclude(Rect.fromCircle(center: e, radius: 0));
      }
      // Ni trop près, ni minuscule : une des deux dimensions occupe la vue.
      final part = [r.width / taille.width, r.height / taille.height];
      expect(part.any((v) => v > 0.75), isTrue, reason: '$taille $part');
    }
  });

  test('à tout angle autorisé, la voie est dessinée après la table', () {
    final sc = scene(5);
    final cam = Camera3D()..cadrer(sc.reperes, tablette);
    for (var yaw = -3.2; yaw <= 3.2; yaw += 0.8) {
      for (final pitch in [Camera3D.pitchMin, 0.5, 1.0, Camera3D.pitchMax]) {
        cam
          ..yaw = yaw
          ..pitch = pitch;
        final pr = projeterMaillages([sc.statique], cam, tablette);
        expect(pr.nbTriangles, greaterThan(0));
        for (var i = 1; i < pr.nbTriangles; i++) {
          expect(pr.couches[i], greaterThanOrEqualTo(pr.couches[i - 1]));
        }
        expect(pr.couches.contains(kCoucheTable), isTrue);
        expect(pr.couches.last, kCoucheDessus);
        expect(pr.xy.every((v) => v.isFinite), isTrue);
      }
    }
  });

  test('plan proche : un triangle qui le traverse est découpé, pas supprimé', () {
    final m = Maillage()..tri([-100, 0, -100], [100, 0, -100], [0, 0, 5000], 0xFF000000);
    final cam = Camera3D()
      ..yaw = 0
      ..pitch = Camera3D.pitchMin
      ..dist = 300;
    final pr = projeterMaillages([m], cam, tablette);
    expect(pr.nbTriangles, greaterThanOrEqualTo(1));
    expect(pr.xy.every((v) => v.isFinite), isTrue);
  });

  test('orbite et zoom bornés, recadrage après manipulation', () {
    final sc = scene();
    final cam = Camera3D()..cadrer(sc.reperes, tablette);
    final d0 = cam.dist;
    cam.orbite(0, -100000);
    expect(cam.pitch, Camera3D.pitchMin);
    cam.orbite(0, 100000);
    expect(cam.pitch, Camera3D.pitchMax);
    cam.zoom(1e9);
    expect(cam.dist, greaterThanOrEqualTo(150));
    cam.zoom(1e-9);
    expect(cam.dist, lessThan(d0 * 6 + 8000));
    cam.deplace(1e7, 1e7, Camera3D.focale(tablette));
    expect(cam.tx.abs(), lessThan(1e5));
    expect(cam.manuelle, isTrue);
    cam.cadrer(sc.reperes, tablette);
    expect(cam.manuelle, isFalse);
    expect(cam.dist, closeTo(d0, 1));
  });

  test('appui long 3D : l\'aiguillage touché est retrouvé, pas le rail voisin', () {
    final l = Layout.nouveau('t', 't');
    l.rails
      ..add(RailInstance(id: 'R1', defId: 'a', x: 200, y: 300))
      ..add(RailInstance(id: 'R2', defId: 'd', x: 800, y: 300));
    final sc = Scene3D.construire(l, resoudreAig, calculerTopologie(l, resoudreAig));
    final cam = Camera3D()..cadrer(sc.reperes, tablette);
    final milieu = aiguille.chemins.first.geom.poseAt(aiguille.chemins.first.geom.length / 2).toWorld(l.rails.first.pose);
    final e = cam.projeter(milieu.x, 0, milieu.y, tablette)!;
    expect(appareilSousEcran(l, resoudreAig, cam, tablette, e)?.id, 'R1');
    final loin = cam.projeter(800, 0, 300, tablette)!;
    expect(appareilSousEcran(l, resoudreAig, cam, tablette, loin), isNull, reason: 'rail droit : pas un appareil');
  });
}
