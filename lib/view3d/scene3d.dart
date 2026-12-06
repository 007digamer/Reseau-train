// Vue 3D : construction du maillage (table, ballast, rails, talus, ponts,
// tunnels, trains) à partir du plan, et peintre Flutter. La projection, le
// découpage et le tri sont dans projection.dart. Aucune bibliothèque externe.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import 'projection.dart';

export 'projection.dart';

/// Biais de tri (mm) : à profondeur voisine, les flancs sont dessinés avant le
/// ballast, et le ballast avant les rails.
const double _bFlanc = 26, _bBallast = 18, _bTrain = -8;
const double _epaisseurTable = 18;

class Scene3D {
  Scene3D(this.statique, this.segCles, this.emprise, this.hMax, this.reperes);
  final Maillage statique;
  final List<String> segCles; // clé de segment pour chaque index de couleur
  final Rect emprise; // plan (mm)
  final double hMax;

  /// Points (x, altitude, y plan) que le cadrage doit montrer.
  final List<List<double>> reperes;
  final Map<String, int> indexSeg = {};

  static const int kRail = 0xFF454545;
  static const int kTable = 0xFFCFC8B8;
  static const int kChant = 0xFF9C9584;
  static const int kTalus = 0xFF8D8678;
  static const int kPont = 0xFF9A9A9A;
  static const int kTunnel = 0x99777777;

  /// [exag] : exagération verticale des altitudes.
  static Scene3D construire(Layout l, DefResolver def, Topologie t, {double exag = 1}) {
    final m = Maillage();
    final segCles = t.segments.keys.toList();
    final idx = {for (var i = 0; i < segCles.length; i++) segCles[i]: i};
    double x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
    double hMax = 0;
    final reperes = <List<double>>[];

    for (final r in l.rails) {
      final d = def(r.defId);
      final pose = r.pose;
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        final g = ch.geom;
        final len = g.length;
        if (len <= 0) continue;
        final zde = altitudeConnecteur(l, r, ch.de);
        final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
        final n = math.max(2, (len / 12).ceil());
        final ts = t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
        final actif = cheminsActifs(r, d).contains(pi) || d.etats.isEmpty;
        final pont = r.ouvrage == 'pont', tunnel = r.ouvrage == 'tunnel';
        final pg = <List<double>>[], pd = <List<double>>[], rg = <List<double>>[], rd = <List<double>>[];
        final zs = <double>[];
        final ctr = <Offset>[];
        final caps = <double>[];
        for (var i = 0; i <= n; i++) {
          final s = len * i / n;
          final w = g.poseAt(s).toWorld(pose);
          final nl = w.normaleGauche;
          final z = (zde + (zvers - zde) * s / len) * exag;
          zs.add(z);
          ctr.add(w.offset);
          caps.add(w.cap);
          pg.add([w.x + nl.dx * 15, z, w.y + nl.dy * 15]);
          pd.add([w.x - nl.dx * 15, z, w.y - nl.dy * 15]);
          rg.add([w.x + nl.dx * (kEcartement / 2 + 1.2), z + 1, w.y + nl.dy * (kEcartement / 2 + 1.2)]);
          rd.add([w.x - nl.dx * (kEcartement / 2 + 1.2), z + 1, w.y - nl.dy * (kEcartement / 2 + 1.2)]);
          x0 = math.min(x0, w.x);
          y0 = math.min(y0, w.y);
          x1 = math.max(x1, w.x);
          y1 = math.max(y1, w.y);
          hMax = math.max(hMax, z);
          if (i == 0 || i == n || i == n ~/ 2) reperes.add([w.x, z, w.y]);
        }
        final nSeg = ts.length + 1;
        for (var i = 0; i < n; i++) {
          final s = len * (i + 0.5) / n;
          var k = 0;
          for (final tt in ts) {
            if (s > tt) k++;
          }
          final ks = cleSegment(r.id, pi, math.min(k, nSeg - 1));
          final si = idx[ks] ?? -1;
          // Ballast.
          m.quad(pg[i], pd[i], pg[i + 1], pd[i + 1], actif ? 0xFFB5AFA3 : 0xFFD0CBC1,
              s: actif ? si : -1, b0: _bBallast);
          // Rails (minces bandes surélevées).
          final rc = actif ? kRail : 0xFF9A958B;
          for (final f in [rg, rd]) {
            final a = f[i], b = f[i + 1];
            final nx = (b[2] - a[2]), ny = (b[0] - a[0]);
            final ln = math.sqrt(nx * nx + ny * ny);
            if (ln == 0) continue;
            final ox = -(ny / ln) * 1.1, oz = (nx / ln) * 1.1;
            m.quad([a[0] + ox, a[1], a[2] + oz], [a[0] - ox, a[1], a[2] - oz],
                [b[0] + ox, b[1], b[2] + oz], [b[0] - ox, b[1], b[2] - oz], rc);
          }
          final h = (zs[i] + zs[i + 1]) / 2;
          if (tunnel) {
            const hauteur = 52.0;
            m.quad([pg[i][0], zs[i], pg[i][2]], [pg[i + 1][0], zs[i + 1], pg[i + 1][2]],
                [pg[i][0], zs[i] + hauteur, pg[i][2]], [pg[i + 1][0], zs[i + 1] + hauteur, pg[i + 1][2]], kTunnel);
            m.quad([pd[i][0], zs[i], pd[i][2]], [pd[i + 1][0], zs[i + 1], pd[i + 1][2]],
                [pd[i][0], zs[i] + hauteur, pd[i][2]], [pd[i + 1][0], zs[i + 1] + hauteur, pd[i + 1][2]], kTunnel);
            m.quad([pg[i][0], zs[i] + hauteur, pg[i][2]], [pd[i][0], zs[i] + hauteur, pd[i][2]],
                [pg[i + 1][0], zs[i + 1] + hauteur, pg[i + 1][2]], [pd[i + 1][0], zs[i + 1] + hauteur, pd[i + 1][2]],
                kTunnel);
          } else if (pont) {
            // Tablier sous le ballast.
            m.quad([pg[i][0], zs[i] - 7, pg[i][2]], [pg[i + 1][0], zs[i + 1] - 7, pg[i + 1][2]],
                [pg[i][0], zs[i], pg[i][2]], [pg[i + 1][0], zs[i + 1], pg[i + 1][2]], kPont, b0: _bFlanc);
            m.quad([pd[i][0], zs[i] - 7, pd[i][2]], [pd[i + 1][0], zs[i + 1] - 7, pd[i + 1][2]],
                [pd[i][0], zs[i], pd[i][2]], [pd[i + 1][0], zs[i + 1], pd[i + 1][2]], ombrer(kPont, 0.8),
                b0: _bFlanc);
            if (i % 9 == 4 && h > 12) {
              final c = ctr[i];
              final nl = Offset(math.sin(caps[i] * kDegToRad), -math.cos(caps[i] * kDegToRad));
              final a = [c.dx + nl.dx * 9, 0.0, c.dy + nl.dy * 9];
              final b = [c.dx - nl.dx * 9, 0.0, c.dy - nl.dy * 9];
              final a2 = [a[0], zs[i] - 7, a[2]], b2 = [b[0], zs[i] - 7, b[2]];
              m.quad(a, b, a2, b2, ombrer(kPont, 0.7), b0: _bFlanc + 2);
            }
          } else if (h > 2) {
            // Talus : flancs jusqu'à la table.
            m.quad([pg[i][0], 0, pg[i][2]], [pg[i + 1][0], 0, pg[i + 1][2]],
                [pg[i][0], zs[i], pg[i][2]], [pg[i + 1][0], zs[i + 1], pg[i + 1][2]], kTalus, b0: _bFlanc);
            m.quad([pd[i][0], 0, pd[i][2]], [pd[i + 1][0], 0, pd[i + 1][2]],
                [pd[i][0], zs[i], pd[i][2]], [pd[i + 1][0], zs[i + 1], pd[i + 1][2]], ombrer(kTalus, 0.85),
                b0: _bFlanc);
          }
        }
      }
    }
    // Table (support) : chants puis plateau (couche « table »).
    for (final s in l.support) {
      if (s.largeur <= 0 || s.hauteur <= 0) continue;
      final xa = s.x, xb = s.x + s.largeur, ya = s.y, yb = s.y + s.hauteur;
      const h = kHautTable, bas = kHautTable - _epaisseurTable;
      final coins = [
        [xa, ya],
        [xb, ya],
        [xb, yb],
        [xa, yb]
      ];
      for (var i = 0; i < 4; i++) {
        final p = coins[i], q = coins[(i + 1) % 4];
        m.quad([p[0], bas, p[1]], [q[0], bas, q[1]], [p[0], h, p[1]], [q[0], h, q[1]],
            ombrer(kChant, i.isEven ? 1.0 : 0.85), b0: 1e7, plateau: true);
      }
      m.quad([xa, h, ya], [xb, h, ya], [xa, h, yb], [xb, h, yb], kTable, plateau: true);
      for (final p in coins) {
        reperes.add([p[0], h, p[1]]);
        reperes.add([p[0], bas, p[1]]);
      }
      x0 = math.min(x0, xa);
      y0 = math.min(y0, ya);
      x1 = math.max(x1, xb);
      y1 = math.max(y1, yb);
    }
    if (x0 > x1) {
      x0 = 0;
      y0 = 0;
      x1 = 1000;
      y1 = 600;
    }
    if (reperes.isEmpty) {
      reperes.addAll([
        [x0, 0, y0],
        [x1, 0, y1]
      ]);
    }
    final sc = Scene3D(m, segCles, Rect.fromLTRB(x0, y0, x1, y1), hMax, reperes);
    for (var i = 0; i < segCles.length; i++) {
      sc.indexSeg[segCles[i]] = i;
    }
    return sc;
  }
}

/// Trains (maillage dynamique léger) : un bloc par train positionné.
/// Aiguillage ou plaque tournante le plus proche d'un point de l'écran (appui
/// long en 3D) : on projette quelques points de chaque appareil et on retient
/// le plus proche, à moins de [rayonPx] pixels.
RailInstance? appareilSousEcran(
    Layout l, DefResolver def, Camera3D cam, Size taille, Offset ecran,
    {double exag = 1, double rayonPx = 44}) {
  RailInstance? best;
  var bestD = rayonPx;
  void essai(RailInstance r, double x, double y, double z) {
    final e = cam.projeter(x, z * exag, y, taille);
    if (e == null) return;
    final dist = (e - ecran).distance;
    if (dist < bestD) {
      bestD = dist;
      best = r;
    }
  }

  for (final r in l.rails) {
    final d = def(r.defId);
    if (!d.estAiguillage && !d.estPlaque) continue;
    final pl = d.plaque;
    if (pl != null) {
      final z = altitudeConnecteur(l, r, 0);
      final c = Pose(pl.centre.dx, pl.centre.dy, 0).toWorld(r.pose);
      essai(r, c.x, c.y, z);
      for (final f in [0.5, 1.0]) {
        for (var k = 0; k < 8; k++) {
          final a = k * math.pi / 4;
          final w = Pose(pl.centre.dx + math.cos(a) * pl.rayonFosse * f,
                  pl.centre.dy + math.sin(a) * pl.rayonFosse * f, 0)
              .toWorld(r.pose);
          essai(r, w.x, w.y, z);
        }
      }
      continue;
    }
    for (final ch in d.chemins) {
      final len = ch.geom.length;
      if (len <= 0) continue;
      final zde = altitudeConnecteur(l, r, ch.de);
      final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
      for (final f in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final w = ch.geom.poseAt(len * f).toWorld(r.pose);
        essai(r, w.x, w.y, zde + (zvers - zde) * f);
      }
    }
  }
  return best;
}

Maillage construireTrains(Layout l, DefResolver def, double exag) {
  final m = Maillage();
  for (final tr in l.trains) {
    final p = tr.position;
    if (p == null) continue;
    RailInstance? r;
    for (final x in l.rails) {
      if (x.id == p.rail) r = x;
    }
    if (r == null) continue;
    final d = def(r.defId);
    if (p.chemin < 0 || p.chemin >= d.chemins.length) continue;
    final ch = d.chemins[p.chemin];
    final len = ch.geom.length;
    final s = p.t.clamp(0, len).toDouble();
    final w = ch.geom.poseAt(s).toWorld(r.pose);
    final zde = altitudeConnecteur(l, r, ch.de);
    final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
    final z = (zde + (zvers - zde) * (len <= 0 ? 0 : s / len)) * exag;
    m.boite(w.x, w.y, z + 2, p.sens >= 0 ? w.cap : w.cap + 180, tr.longueurMm.clamp(40, 400).toDouble(),
        24, 30, tr.couleur, b0: _bTrain);
  }
  return m;
}

class Peintre3D extends CustomPainter {
  Peintre3D({
    required this.scene,
    required this.cam,
    required this.couleurSegment,
    required this.fond,
    this.trains,
  });

  final Scene3D scene;
  final Camera3D cam;
  final Color Function(String segKey) couleurSegment;
  final Color fond;
  final Maillage? trains;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fond);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final segCol = Int32List(scene.segCles.length);
    for (var i = 0; i < segCol.length; i++) {
      segCol[i] = couleurSegment(scene.segCles[i]).toARGB32();
    }
    final t = trains;
    final pr = projeterMaillages([scene.statique, if (t != null) t], cam, size, segCol);
    if (pr.nbTriangles > 0) {
      final vert = ui.Vertices.raw(ui.VertexMode.triangles, pr.xy, colors: pr.couleurs);
      canvas.drawVertices(vert, BlendMode.dst, Paint());
      vert.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant Peintre3D o) => true;
}
