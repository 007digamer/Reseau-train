// V2 — Vue 3D légère : maillage de triangles (ballast, rails, talus, ponts,
// tunnels, table) construit à partir du plan, projeté en perspective par
// CustomPainter (tri des triangles de l'arrière vers l'avant, un seul
// drawVertices). Aucune bibliothèque externe.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import '../model/trains.dart';

/// Maillage : triangles (x, y, z monde ; z = altitude × exagération).
class Maillage {
  final List<double> pos = [];
  final List<int> couleur = [];
  final List<int> seg = []; // index de segment (table de couleurs) ou -1

  int get nbTriangles => couleur.length;

  void tri(List<double> a, List<double> b, List<double> c, int col, [int s = -1]) {
    pos
      ..addAll(a)
      ..addAll(b)
      ..addAll(c);
    couleur.add(col);
    seg.add(s);
  }

  void quad(List<double> a, List<double> b, List<double> c, List<double> d, int col, [int s = -1]) {
    tri(a, b, c, col, s);
    tri(b, d, c, col, s);
  }

  /// Boîte alignée sur une pose (centre sol), longueur le long du cap.
  void boite(double x, double y, double z, double capDeg, double lg, double la, double h, int col) {
    final th = capDeg * kDegToRad;
    final ux = math.cos(th), uy = math.sin(th);
    final vx = -uy, vy = ux;
    List<double> p(double a, double b, double hh) =>
        [x + ux * a + vx * b, z + hh, y + uy * a + vy * b];
    final l2 = lg / 2, w2 = la / 2;
    final b0 = p(-l2, -w2, 0), b1 = p(l2, -w2, 0), b2 = p(l2, w2, 0), b3 = p(-l2, w2, 0);
    final t0 = p(-l2, -w2, h), t1 = p(l2, -w2, h), t2 = p(l2, w2, h), t3 = p(-l2, w2, h);
    quad(t0, t1, t3, t2, col);
    final cote = _ombre(col, 0.75), bout = _ombre(col, 0.6);
    quad(b0, b1, t0, t1, cote);
    quad(b3, b2, t3, t2, cote);
    quad(b0, b3, t0, t3, bout);
    quad(b1, b2, t1, t2, bout);
  }
}

int _ombre(int argb, double f) {
  final a = (argb >> 24) & 0xFF;
  int c(int v) => (v * f).round().clamp(0, 255);
  return (a << 24) | (c((argb >> 16) & 0xFF) << 16) | (c((argb >> 8) & 0xFF) << 8) | c(argb & 0xFF);
}

class Scene3D {
  Scene3D(this.statique, this.segCles, this.emprise, this.hMax);
  final Maillage statique;
  final List<String> segCles; // clé de segment pour chaque index de couleur
  final Rect emprise; // plan (mm)
  final double hMax;
  final Map<String, int> indexSeg = {};

  static const int kRail = 0xFF454545;
  static const int kTable = 0xFFCFC8B8;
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
          m.quad(pg[i], pd[i], pg[i + 1], pd[i + 1], actif ? 0xFFB5AFA3 : 0xFFD0CBC1, actif ? si : -1);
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
                [pg[i][0], zs[i], pg[i][2]], [pg[i + 1][0], zs[i + 1], pg[i + 1][2]], kPont);
            m.quad([pd[i][0], zs[i] - 7, pd[i][2]], [pd[i + 1][0], zs[i + 1] - 7, pd[i + 1][2]],
                [pd[i][0], zs[i], pd[i][2]], [pd[i + 1][0], zs[i + 1], pd[i + 1][2]], _ombre(kPont, 0.8));
            if (i % 9 == 4 && h > 12) {
              final c = ctr[i];
              final nl = Offset(math.sin(caps[i] * kDegToRad), -math.cos(caps[i] * kDegToRad));
              final a = [c.dx + nl.dx * 9, 0.0, c.dy + nl.dy * 9];
              final b = [c.dx - nl.dx * 9, 0.0, c.dy - nl.dy * 9];
              final a2 = [a[0], zs[i] - 7, a[2]], b2 = [b[0], zs[i] - 7, b[2]];
              m.quad(a, b, a2, b2, _ombre(kPont, 0.7));
            }
          } else if (h > 2) {
            // Talus : flancs jusqu'à la table.
            m.quad([pg[i][0], 0, pg[i][2]], [pg[i + 1][0], 0, pg[i + 1][2]],
                [pg[i][0], zs[i], pg[i][2]], [pg[i + 1][0], zs[i + 1], pg[i + 1][2]], kTalus);
            m.quad([pd[i][0], 0, pd[i][2]], [pd[i + 1][0], 0, pd[i + 1][2]],
                [pd[i][0], zs[i], pd[i][2]], [pd[i + 1][0], zs[i + 1], pd[i + 1][2]], _ombre(kTalus, 0.85));
          }
        }
      }
    }
    // Table (support) sous le plan.
    for (final s in l.support) {
      m.quad([s.x, -1.5, s.y], [s.x + s.largeur, -1.5, s.y], [s.x, -1.5, s.y + s.hauteur],
          [s.x + s.largeur, -1.5, s.y + s.hauteur], kTable);
      x0 = math.min(x0, s.x);
      y0 = math.min(y0, s.y);
      x1 = math.max(x1, s.x + s.largeur);
      y1 = math.max(y1, s.y + s.hauteur);
    }
    if (x0 > x1) {
      x0 = 0;
      y0 = 0;
      x1 = 1000;
      y1 = 600;
    }
    final sc = Scene3D(m, segCles, Rect.fromLTRB(x0, y0, x1, y1), hMax);
    for (var i = 0; i < segCles.length; i++) {
      sc.indexSeg[segCles[i]] = i;
    }
    return sc;
  }
}

/// Trains (maillage dynamique léger) : un bloc par train positionné.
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
        24, 30, tr.couleur);
  }
  return m;
}

class Camera3D {
  double yaw = 0.7; // rad, autour de la verticale
  double pitch = 0.75; // rad, 0 = horizon, π/2 = vue de dessus
  double dist = 1400;
  double tx = 0, ty = 0, tz = 0; // cible (x, hauteur, y plan)

  void cadrer(Rect emprise, double hMax) {
    tx = emprise.center.dx;
    tz = emprise.center.dy;
    ty = hMax / 2;
    dist = math.max(emprise.width, emprise.height) * 1.25 + 200;
    yaw = 0.6;
    pitch = 0.8;
  }

  void orbite(double dx, double dy) {
    yaw -= dx * 0.008;
    pitch = (pitch + dy * 0.008).clamp(0.08, math.pi / 2).toDouble();
  }

  void zoom(double f) => dist = (dist / f).clamp(120, 40000).toDouble();

  /// Déplacement de la cible : le plan suit le doigt (dx, dy en pixels).
  void deplace(double dx, double dy, double focale) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final sp = math.max(0.15, math.sin(pitch));
    final k = dist / focale;
    tx -= dx * k * cy + dy * k * sy / sp;
    tz -= -dx * k * sy + dy * k * cy / sp;
  }
}

class Peintre3D extends CustomPainter {
  Peintre3D({
    required this.scene,
    required this.cam,
    required this.couleurSegment,
    required this.fond,
    this.trains,
    Listenable? repaint,
  }) : super(repaint: repaint);

  final Scene3D scene;
  final Camera3D cam;
  final Color Function(String segKey) couleurSegment;
  final Color fond;
  final Maillage? trains;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fond);
    final f = math.min(size.width, size.height) * 1.3;
    final cx = size.width / 2, cy = size.height / 2;
    final cyw = math.cos(cam.yaw), syw = math.sin(cam.yaw);
    final cp = math.cos(cam.pitch), sp = math.sin(cam.pitch);

    final segCol = Int32List(scene.segCles.length);
    for (var i = 0; i < segCol.length; i++) {
      segCol[i] = couleurSegment(scene.segCles[i]).toARGB32();
    }

    final meshes = [scene.statique, if (trains != null) trains!];
    var total = 0;
    for (final m in meshes) {
      total += m.nbTriangles;
    }
    final px = Float32List(total * 6);
    final col = Int32List(total * 3);
    final prof = Float64List(total);
    final ordre = <int>[];
    final sx = List<double>.filled(3, 0), sy = List<double>.filled(3, 0);
    var k = 0;
    for (final m in meshes) {
      for (var ti = 0; ti < m.nbTriangles; ti++) {
        var dsum = 0.0;
        var ok = true;
        for (var v = 0; v < 3; v++) {
          final o = (ti * 3 + v) * 3;
          final x = m.pos[o] - cam.tx, y = m.pos[o + 1] - cam.ty, z = m.pos[o + 2] - cam.tz;
          final x1 = x * cyw - z * syw;
          final z1 = x * syw + z * cyw;
          final y2 = y * cp - z1 * sp;
          final z2 = y * sp + z1 * cp;
          final dep = z2 + cam.dist;
          if (dep < 20) {
            ok = false;
            break;
          }
          sx[v] = cx + f * x1 / dep;
          sy[v] = cy - f * y2 / dep;
          dsum += dep;
        }
        if (!ok) continue;
        final c0 = m.seg[ti] >= 0 && m.seg[ti] < segCol.length ? segCol[m.seg[ti]] : m.couleur[ti];
        for (var v = 0; v < 3; v++) {
          px[(k * 3 + v) * 2] = sx[v];
          px[(k * 3 + v) * 2 + 1] = sy[v];
          col[k * 3 + v] = c0;
        }
        prof[k] = dsum;
        ordre.add(k);
        k++;
      }
    }
    ordre.sort((a, b) => prof[b].compareTo(prof[a]));
    final px2 = Float32List(k * 6);
    final col2 = Int32List(k * 3);
    for (var i = 0; i < ordre.length; i++) {
      final s = ordre[i];
      for (var v = 0; v < 3; v++) {
        px2[(i * 3 + v) * 2] = px[(s * 3 + v) * 2];
        px2[(i * 3 + v) * 2 + 1] = px[(s * 3 + v) * 2 + 1];
        col2[i * 3 + v] = col[s * 3 + v];
      }
    }
    if (k > 0) {
      final vert = ui.Vertices.raw(ui.VertexMode.triangles, px2, colors: col2);
      canvas.drawVertices(vert, BlendMode.src, Paint());
      vert.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant Peintre3D o) => true;
}
