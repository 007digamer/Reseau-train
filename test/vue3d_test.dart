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

  group('modèles 3D V3.1', () {
    final plaque = TrackDef.fromJson(
        {'id': 'p', 'gabarit': 'plaque_tournante', 'diametre': 230, 'diametre_fosse': 250, 'pas': 30, 'sorties': [0, 1, 2, 6]});
    TrackDef res(String id) =>
        id == 'a' ? aiguille : (id == 'd' ? droit : (id == 'p' ? plaque : TrackDef.inconnu(id)));
    Scene3D sceneEtat(String def, int etat) {
      final l = Layout.nouveau('t', 't');
      l.rails.add(RailInstance(id: 'R1', defId: def, x: 400, y: 300)..etat = etat);
      return Scene3D.construire(l, res, calculerTopologie(l, res));
    }

    int compte(Maillage m, int couleur) => m.couleur.where((c) => c == couleur).length;

    test('aiguillage : une lame de chaque côté, de sens opposes', () {
      final lames = lamesParChemin(aiguille);
      expect(lames.keys.toSet(), {0, 1});
      expect(lames[0]!.length, 1);
      expect(lames[1]!.length, 1);
      expect(lames[0]!.first, -lames[1]!.first);
      expect(lamesParChemin(droit), isEmpty);
    });

    test('aiguillage : deux états = deux modèles (lames, voyant, tringle)', () {
      final a = sceneEtat('a', 0), b = sceneEtat('a', 1);
      for (final sc in [a, b]) {
        expect(compte(sc.statique, kAcierClair), greaterThan(0), reason: 'lame fermée');
        expect(compte(sc.statique, kAcierSombre), greaterThan(0), reason: 'lame ouverte');
        expect(compte(sc.statique, kCoeurIsolant), greaterThan(0), reason: 'cœur');
      }
      expect(compte(a.statique, kCouleursEtat[0]), greaterThan(0));
      expect(compte(a.statique, kCouleursEtat[1]), 0);
      expect(compte(b.statique, kCouleursEtat[1]), greaterThan(0));
      expect(compte(b.statique, kCouleursEtat[0]), 0);
      expect(a.statique.pos, isNot(equals(b.statique.pos)));
    });

    test('plaque tournante : fosse, moyeu, pont orienté selon la voie', () {
      final a = sceneEtat('p', 0), b = sceneEtat('p', 2);
      for (final sc in [a, b]) {
        expect(compte(sc.statique, kFosse), greaterThan(0));
        expect(compte(sc.statique, kMoyeu), greaterThan(0));
        expect(compte(sc.statique, kPontPlaque), greaterThan(0));
      }
      expect(a.statique.pos, isNot(equals(b.statique.pos)));
    });

    test('traverses : détail seulement de près, sans changer la couche', () {
      final sc = sceneEtat('d', 0);
      expect(sc.detail.nbTriangles, greaterThan(0));
      expect(sc.detail.nbTriangles, greaterThan(sc.statique.nbTriangles ~/ 20));
      final cam = Camera3D()..cadrer(sc.reperes, tablette);
      final sans = projeterMaillages([sc.statique], cam, tablette).nbTriangles;
      final avec = projeterMaillages([sc.statique, sc.detail], cam, tablette).nbTriangles;
      expect(avec, greaterThan(sans));
    });

    test('hors écran : les triangles invisibles ne sont pas projetés', () {
      final m = Maillage()
        ..tri([5000, 0, 0], [5100, 0, 0], [5000, 0, 100], 0xFF000000)
        ..tri([0, 0, 0], [50, 0, 0], [0, 0, 50], 0xFF000000);
      final cam = Camera3D()
        ..yaw = 0
        ..pitch = Camera3D.pitchMax
        ..dist = 1000;
      expect(projeterMaillages([m], cam, tablette).nbTriangles, 1);
    });
  });

  group('3D V3.2 : aiguillages (couleurs, doublons)', () {
    final defs = <String, TrackDef>{
      'a': aiguille,
      'ac': TrackDef.fromJson({
        'id': 'ac',
        'gabarit': 'aiguillage_courbe',
        'rayon': 438,
        'angle': 22.5,
        'rayon2': 852,
        'angle2': 22.5,
        'cote': 'gauche'
      }),
      't': TrackDef.fromJson(
          {'id': 't', 'gabarit': 'aiguillage_triple', 'longueur': 222, 'rayon': 600, 'angle': 15}),
    };
    TrackDef res(String id) => defs[id] ?? TrackDef.inconnu(id);
    Scene3D sc(String def, int etat) {
      final l = Layout.nouveau('t', 't');
      l.rails.add(RailInstance(id: 'R1', defId: def, x: 400, y: 300)..etat = etat);
      return Scene3D.construire(l, res, calculerTopologie(l, res));
    }

    test('plus de ballast beige proche du plateau, voie inactive plus sombre', () {
      for (final def in ['a', 'ac', 't']) {
        for (var e = 0; e < defs[def]!.etats.length; e++) {
          final m = sc(def, e).statique;
          expect(m.couleur.contains(0xFFD0CBC1), isFalse, reason: '$def état $e');
          expect(m.ombre.where((v) => v < 1.0 && v > 0.85).length, greaterThan(0), reason: '$def état $e : voie inactive');
        }
      }
    });

    test('aucun rail dessiné deux fois au même endroit', () {
      for (final def in ['a', 'ac', 't']) {
        for (var e = 0; e < defs[def]!.etats.length; e++) {
          final m = sc(def, e).statique;
          final cs = <List<double>>[];
          for (var t = 0; t < m.nbTriangles; t++) {
            if (m.couleur[t] != Scene3D.kRail && m.couleur[t] != Scene3D.kRailInactif) continue;
            final o = t * 9;
            final y = (m.pos[o + 1] + m.pos[o + 4] + m.pos[o + 7]) / 3;
            if (y < 4.5) continue; // dessus seulement (les flancs sont plus bas)
            cs.add([(m.pos[o] + m.pos[o + 3] + m.pos[o + 6]) / 3, (m.pos[o + 2] + m.pos[o + 5] + m.pos[o + 8]) / 3]);
          }
          final doublons = <String>[];
          for (var i = 0; i < cs.length; i++) {
            for (var j = i + 1; j < cs.length; j++) {
              if ((cs[i][0] - cs[j][0]).abs() < 0.25 && (cs[i][1] - cs[j][1]).abs() < 0.25) {
                doublons.add('(${cs[i][0].toStringAsFixed(2)}, ${cs[i][1].toStringAsFixed(2)}) ~ (${cs[j][0].toStringAsFixed(2)}, ${cs[j][1].toStringAsFixed(2)})');
              }
            }
          }
          // Les rails intérieurs se croisent au cœur (1 à 2 points proches) ;
          // un rail dessiné deux fois donnerait des dizaines de points.
          expect(doublons.length, lessThanOrEqualTo(2), reason: '$def état $e : $doublons');
        }
      }
    });
  });
}
