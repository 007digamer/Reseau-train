// Mathématiques de la vue 3D, sans widget (testables) : maillage, caméra
// orbitale, cadrage automatique, découpage au plan proche et tri de
// profondeur.
//
// Repère monde : x = x du plan, y = altitude, z = y du plan (mm).
// La caméra est toujours AU-DESSUS de la table : pitch = élévation (rad),
// π/2 = vue de dessus (identique au plan 2D quand yaw = 0).
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import '../model/geometry.dart';

/// Couches de dessin : la caméra étant au-dessus du plateau, tout ce qui est
/// sous le plateau est dessiné avant lui, tout ce qui est dessus après. Les
/// grands triangles de la table ne peuvent donc jamais recouvrir la voie.
const int kCoucheDessous = 0;
const int kCoucheTable = 1;
const int kCoucheDessus = 2;

/// Biais (mm) ajouté aux flancs des petits volumes (rails, lames, boîtiers).
const double kBiaisFlanc = 0.5;

/// Altitude du dessus du plateau (juste sous le ballast).
const double kHautTable = -1.5;

/// Distance du plan de découpage proche (mm).
const double kPlanProche = 15.0;

/// Maillage : triangles (x, y, z monde).
class Maillage {
  final List<double> pos = [];
  final List<int> couleur = [];
  final List<int> seg = []; // index de segment (table de couleurs) ou -1
  final List<double> biais = []; // mm ajoutés à la profondeur (tri)
  final List<double> ombre = []; // facteur de luminosité (1 = couleur telle quelle)
  final List<bool> table = []; // triangle du plateau

  /// Segment auquel appartient le triangle (pour estomper une ligne entière,
  /// flancs et rails compris), ou -1. Repris de [groupeCourant].
  final List<int> groupe = [];
  int groupeCourant = -1;

  int get nbTriangles => couleur.length;

  void tri(List<double> a, List<double> b, List<double> c, int col,
      {int s = -1, double b0 = 0, bool plateau = false, double sh = 1.0}) {
    pos
      ..addAll(a)
      ..addAll(b)
      ..addAll(c);
    couleur.add(col);
    seg.add(s);
    biais.add(b0);
    ombre.add(sh);
    table.add(plateau);
    groupe.add(groupeCourant);
  }

  /// Quadrilatère a-b / c-d (a face à c, b face à d).
  void quad(List<double> a, List<double> b, List<double> c, List<double> d, int col,
      {int s = -1, double b0 = 0, bool plateau = false, double sh = 1.0}) {
    tri(a, b, c, col, s: s, b0: b0, plateau: plateau, sh: sh);
    tri(b, d, c, col, s: s, b0: b0, plateau: plateau, sh: sh);
  }

  /// Boîte alignée sur une pose (centre sol), longueur le long du cap.
  void boite(double x, double y, double z, double capDeg, double lg, double la, double h, int col,
      {double b0 = 0}) {
    final th = capDeg * kDegToRad;
    final ux = math.cos(th), uy = math.sin(th);
    final vx = -uy, vy = ux;
    List<double> p(double a, double b, double hh) =>
        [x + ux * a + vx * b, z + hh, y + uy * a + vy * b];
    final l2 = lg / 2, w2 = la / 2;
    final q0 = p(-l2, -w2, 0), q1 = p(l2, -w2, 0), q2 = p(l2, w2, 0), q3 = p(-l2, w2, 0);
    final t0 = p(-l2, -w2, h), t1 = p(l2, -w2, h), t2 = p(l2, w2, h), t3 = p(-l2, w2, h);
    quad(t0, t1, t3, t2, col, b0: b0);
    final cote = ombrer(col, 0.75), bout = ombrer(col, 0.6);
    // Flancs un peu plus tôt que le dessus : le dessus recouvre toujours les
    // flancs arrière, sans dents de scie à faible incidence.
    quad(q0, q1, t0, t1, cote, b0: b0 + kBiaisFlanc);
    quad(q3, q2, t3, t2, cote, b0: b0 + kBiaisFlanc);
    quad(q0, q3, t0, t3, bout, b0: b0 + kBiaisFlanc);
    quad(q1, q2, t1, t2, bout, b0: b0 + kBiaisFlanc);
  }
}

int ombrer(int argb, double f) {
  final a = (argb >> 24) & 0xFF;
  int c(int v) => (v * f).round().clamp(0, 255).toInt();
  return (a << 24) | (c((argb >> 16) & 0xFF) << 16) | (c((argb >> 8) & 0xFF) << 8) | c(argb & 0xFF);
}

/// Fond [argb] vers [voile] (élément estompé), sans changer son opacité.
int voiler(int argb, int voile, [double f = 0.78]) {
  int c(int dec) {
    final a = (argb >> dec) & 0xFF, b = (voile >> dec) & 0xFF;
    return (a + (b - a) * f).round();
  }

  return (argb & 0xFF000000) | (c(16) << 16) | (c(8) << 8) | c(0);
}

class PointCamera {
  final double x, y, d; // droite, haut, profondeur
  const PointCamera(this.x, this.y, this.d);
}

class Camera3D {
  static const double pitchMin = 0.16; // ~9° au-dessus du plateau
  static const double pitchMax = math.pi / 2;
  static const double yawDefaut = 0.35;
  static const double pitchDefaut = 0.95;

  double yaw = yawDefaut;
  double pitch = pitchDefaut;
  double dist = 3000;
  double tx = 0, ty = 0, tz = 0; // cible (x, altitude, y plan)

  /// Vrai dès que l'utilisateur a déplacé la caméra : on ne recadre plus seul.
  bool manuelle = false;

  /// Taille de la vue au dernier cadrage (null : jamais cadrée).
  Size? tailleCadrage;

  double _distMax = 40000;
  Rect _limites = const Rect.fromLTRB(-100000, -100000, 100000, 100000);

  static double focale(Size s) => math.max(1.0, math.min(s.width, s.height)) * 1.3;

  PointCamera versCamera(double wx, double wy, double wz) {
    final x = wx - tx, y = wy - ty, z = wz - tz;
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final x1 = x * cy - z * sy;
    final z1 = x * sy + z * cy; // positif vers la caméra
    return PointCamera(x1, y * cp - z1 * sp, dist - (y * sp + z1 * cp));
  }

  /// Position écran d'un point du monde (null s'il est derrière le plan proche).
  Offset? projeter(double x, double y, double z, Size s) {
    final p = versCamera(x, y, z);
    if (p.d < kPlanProche) return null;
    final f = focale(s);
    return Offset(s.width / 2 + f * p.x / p.d, s.height / 2 - f * p.y / p.d);
  }

  Rect? _boite(List<List<double>> points, Size s) {
    double a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
    for (final p in points) {
      final e = projeter(p[0], p[1], p[2], s);
      if (e == null) return null;
      a = math.min(a, e.dx);
      b = math.min(b, e.dy);
      c = math.max(c, e.dx);
      d = math.max(d, e.dy);
    }
    return Rect.fromLTRB(a, b, c, d);
  }

  /// Cadre tous les [points] (x, altitude, y plan) dans une vue [taille], avec
  /// une marge relative. [reinitAngles] remet l'orientation par défaut.
  void cadrer(List<List<double>> points, Size taille,
      {double marge = 0.08, bool reinitAngles = true}) {
    if (reinitAngles) {
      yaw = yawDefaut;
      pitch = pitchDefaut;
    }
    manuelle = false;
    tailleCadrage = taille;
    if (points.isEmpty || taille.width <= 0 || taille.height <= 0) return;
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity, z1 = -double.infinity;
    for (final p in points) {
      x0 = math.min(x0, p[0]);
      y0 = math.min(y0, p[1]);
      z0 = math.min(z0, p[2]);
      x1 = math.max(x1, p[0]);
      y1 = math.max(y1, p[1]);
      z1 = math.max(z1, p[2]);
    }
    tx = (x0 + x1) / 2;
    ty = (y0 + y1) / 2;
    tz = (z0 + z1) / 2;
    final utile = Rect.fromLTRB(taille.width * marge, taille.height * marge,
        taille.width * (1 - marge), taille.height * (1 - marge));
    bool tient() {
      final r = _boite(points, taille);
      return r != null &&
          r.left >= utile.left &&
          r.top >= utile.top &&
          r.right <= utile.right &&
          r.bottom <= utile.bottom;
    }

    double chercher() {
      var bas = 50.0, haut = 400000.0;
      for (var i = 0; i < 40; i++) {
        final m = (bas + haut) / 2;
        dist = m;
        if (tient()) {
          haut = m;
        } else {
          bas = m;
        }
      }
      return haut;
    }

    // La perspective décale la silhouette : on recentre la cible puis on
    // recalcule la distance, quelques fois.
    for (var i = 0; i < 6; i++) {
      dist = chercher();
      final r = _boite(points, taille);
      if (r == null) break;
      final ecart = r.center - Offset(taille.width / 2, taille.height / 2);
      if (ecart.distance < 0.5) break;
      _translater(-ecart.dx, -ecart.dy, focale(taille));
    }
    dist = chercher();
    _distMax = math.max(dist * 5, 8000);
    final w = math.max(x1 - x0, 500.0), h = math.max(z1 - z0, 500.0);
    _limites = Rect.fromLTRB(x0 - w / 2, z0 - h / 2, x1 + w / 2, z1 + h / 2);
  }

  void orbite(double dx, double dy) {
    manuelle = true;
    yaw -= dx * 0.008;
    pitch = (pitch + dy * 0.008).clamp(pitchMin, pitchMax).toDouble();
  }

  void zoom(double f) {
    if (f <= 0) return;
    manuelle = true;
    dist = (dist / f).clamp(150.0, _distMax).toDouble();
  }

  /// Déplacement : le plan suit le doigt (dx, dy en pixels).
  void deplace(double dx, double dy, double focale) {
    manuelle = true;
    _translater(dx, dy, focale);
    tx = tx.clamp(_limites.left, _limites.right).toDouble();
    tz = tz.clamp(_limites.top, _limites.bottom).toDouble();
  }

  void _translater(double dx, double dy, double focale) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final sp = math.max(0.25, math.sin(pitch));
    final k = dist / focale;
    tx -= dx * k * cy + dy * k * sy / sp;
    tz -= -dx * k * sy + dy * k * cy / sp;
  }
}

/// Triangles prêts à dessiner, dans l'ordre arrière → avant.
class Projection {
  final Float32List xy; // 6 valeurs par triangle
  final Int32List couleurs; // 3 valeurs par triangle
  final List<int> couches;
  int get nbTriangles => couches.length;
  Projection(this.xy, this.couleurs, this.couches);
}

class _Tri {
  final int couche;
  final double cle;
  final int couleur;
  final double ax, ay, bx, by, cx, cy;
  _Tri(this.couche, this.cle, this.couleur, this.ax, this.ay, this.bx, this.by, this.cx, this.cy);
}

Projection projeterMaillages(List<Maillage> maillages, Camera3D cam, Size taille,
    [Int32List? couleursSegments, List<bool>? estompes, int voile = 0xFFCFC8B8]) {
  final f = Camera3D.focale(taille);
  final cx = taille.width / 2, cy = taille.height / 2;
  final cyw = math.cos(cam.yaw), syw = math.sin(cam.yaw);
  final cp = math.cos(cam.pitch), sp = math.sin(cam.pitch);
  final tris = <_Tri>[];
  final vx = List<double>.filled(3, 0), vy = List<double>.filled(3, 0), vd = List<double>.filled(3, 0);
  for (final m in maillages) {
    for (var ti = 0; ti < m.nbTriangles; ti++) {
      var sous = true;
      for (var v = 0; v < 3; v++) {
        final o = (ti * 3 + v) * 3;
        final x = m.pos[o] - cam.tx, y = m.pos[o + 1] - cam.ty, z = m.pos[o + 2] - cam.tz;
        if (m.pos[o + 1] > kHautTable) sous = false;
        final x1 = x * cyw - z * syw;
        final z1 = x * syw + z * cyw;
        vx[v] = x1;
        vy[v] = y * cp - z1 * sp;
        vd[v] = cam.dist - (y * sp + z1 * cp);
      }
      final couche = m.table[ti] ? kCoucheTable : (sous ? kCoucheDessous : kCoucheDessus);
      final s = m.seg[ti];
      var col = couleursSegments != null && s >= 0 && s < couleursSegments.length
          ? couleursSegments[s]
          : m.couleur[ti];
      if (m.ombre[ti] != 1.0) col = ombrer(col, m.ombre[ti]);
      final g = m.groupe[ti];
      if (estompes != null && g >= 0 && g < estompes.length && estompes[g]) col = voiler(col, voile);
      // Cas courant : triangle entièrement devant le plan proche, sans
      // allocation, et abandonné s'il est hors de l'écran.
      if (vd[0] >= kPlanProche && vd[1] >= kPlanProche && vd[2] >= kPlanProche) {
        final ax = cx + f * vx[0] / vd[0], ay = cy - f * vy[0] / vd[0];
        final bx = cx + f * vx[1] / vd[1], by = cy - f * vy[1] / vd[1];
        final ccx = cx + f * vx[2] / vd[2], ccy = cy - f * vy[2] / vd[2];
        final w = taille.width, h = taille.height;
        if ((ax < 0 && bx < 0 && ccx < 0) ||
            (ax > w && bx > w && ccx > w) ||
            (ay < 0 && by < 0 && ccy < 0) ||
            (ay > h && by > h && ccy > h)) {
          continue;
        }
        tris.add(_Tri(couche, (vd[0] + vd[1] + vd[2]) / 3 + m.biais[ti], col, ax, ay, bx, by, ccx, ccy));
        continue;
      }
      // Découpage du triangle par le plan proche (Sutherland-Hodgman).
      final poly = <List<double>>[];
      for (var v = 0; v < 3; v++) {
        final w = (v + 1) % 3;
        final dedans = vd[v] >= kPlanProche, suivant = vd[w] >= kPlanProche;
        if (dedans) poly.add([vx[v], vy[v], vd[v]]);
        if (dedans != suivant) {
          final t = (kPlanProche - vd[v]) / (vd[w] - vd[v]);
          poly.add([vx[v] + (vx[w] - vx[v]) * t, vy[v] + (vy[w] - vy[v]) * t, kPlanProche]);
        }
      }
      if (poly.length < 3) continue;
      var somme = 0.0;
      for (final q in poly) {
        somme += q[2];
      }
      final cle = somme / poly.length + m.biais[ti];
      double sx(List<double> q) => cx + f * q[0] / q[2];
      double sy(List<double> q) => cy - f * q[1] / q[2];
      for (var k = 1; k + 1 < poly.length; k++) {
        final a = poly[0], b = poly[k], c = poly[k + 1];
        tris.add(_Tri(couche, cle, col, sx(a), sy(a), sx(b), sy(b), sx(c), sy(c)));
      }
    }
  }
  tris.sort((a, b) => a.couche != b.couche ? a.couche - b.couche : b.cle.compareTo(a.cle));
  final xy = Float32List(tris.length * 6);
  final col = Int32List(tris.length * 3);
  final couches = List<int>.filled(tris.length, 0);
  for (var i = 0; i < tris.length; i++) {
    final t = tris[i];
    xy[i * 6] = t.ax;
    xy[i * 6 + 1] = t.ay;
    xy[i * 6 + 2] = t.bx;
    xy[i * 6 + 3] = t.by;
    xy[i * 6 + 4] = t.cx;
    xy[i * 6 + 5] = t.cy;
    col[i * 3] = col[i * 3 + 1] = col[i * 3 + 2] = t.couleur;
    couches[i] = t.couche;
  }
  return Projection(xy, col, couches);
}
