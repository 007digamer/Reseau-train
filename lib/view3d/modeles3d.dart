// Vue 3D : modèles des appareils de voie (aiguillages à deux ou trois états,
// plaque tournante), profil des rails et traverses. Maths pures (pas de
// widget) : testables et rendables hors de Flutter.
import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'profil.dart';
import 'projection.dart';

const int kAcierClair = 0xFFD2D6DB; // lame fermée (appuyée contre le rail)
const int kAcierSombre = 0xFF6F747B; // lame ouverte (écartée)
const int kCoeurIsolant = 0xFF26282B;
const int kCoeurMetal = 0xFFA9AFB6;
const int kBoitier = 0xFF4A4F57;
const int kTraverse = 0xFF6E5B47;
const int kFosse = 0xFF383B40;
const int kBordFosse = 0xFF8C9096;
const int kPontPlaque = 0xFF8A929C;
const int kMoyeu = 0xFF2F3236;
const List<int> kCouleursEtat = [0xFF3DAE5C, 0xFFE0A030, 0xFF4C8DD9, 0xFFC25AA8];

/// Dessus du ballast, hauteur du champignon des rails, demi-largeur (mm).
const double kHBallast = 2.0;
const double kHRail = 3.0;
const double kDemiRail = 1.1;

/// Distance de la caméra sous laquelle on dessine les traverses (détail).
const double kDistDetail = 1700;

/// Longueur d'une lame d'aiguille (mm) : du talon au bout, sur le chemin.
double longueurLame(PathDef ch) => math.min(58.0, ch.geom.length * 0.4);

/// Pour chaque chemin d'un aiguillage : côtés (+1 gauche, −1 droite) où un
/// autre chemin issu du même départ s'écarte. Sur chaque côté, le rail
/// intérieur du chemin commence par une lame mobile.
Map<int, Set<int>> lamesParChemin(TrackDef d) {
  final res = <int, Set<int>>{};
  if (!d.estAiguillage) return res;
  for (var i = 0; i < d.chemins.length; i++) {
    final p = d.chemins[i].geom;
    final ls = longueurLame(d.chemins[i]);
    final p0 = p.poseAt(0), pl = p.poseAt(ls);
    for (var j = 0; j < d.chemins.length; j++) {
      if (i == j) continue;
      final q = d.chemins[j].geom;
      final q0 = q.poseAt(0);
      if ((q0.offset - p0.offset).distance > 1) continue; // pas le même départ
      if (q.length < ls) continue;
      final qs = q.poseAt(ls);
      final nl = pl.normaleGauche;
      final lat = (qs.offset - pl.offset).dx * nl.dx + (qs.offset - pl.offset).dy * nl.dy;
      if (lat > 2.5) {
        (res[i] ??= <int>{}).add(1);
      } else if (lat < -2.5) {
        (res[i] ??= <int>{}).add(-1);
      }
    }
  }
  return res;
}

/// Barre à section rectangulaire le long d'une ligne [c] (x, z, y) dont la
/// normale en plan est [n] : dessus + deux flancs.
void barre(Maillage m, List<List<double>> c, List<Offset> n, double demi, double h, int col,
    {double b0 = 0}) {
  for (var i = 0; i + 1 < c.length; i++) {
    List<double> g(int k, double hh) => [c[k][0] + n[k].dx * demi, c[k][1] + hh, c[k][2] + n[k].dy * demi];
    List<double> d(int k, double hh) => [c[k][0] - n[k].dx * demi, c[k][1] + hh, c[k][2] - n[k].dy * demi];
    m.quad(g(i, h), d(i, h), g(i + 1, h), d(i + 1, h), col, b0: b0);
    m.quad(g(i, 0), g(i + 1, 0), g(i, h), g(i + 1, h), ombrer(col, 0.8), b0: b0 + kBiaisFlanc, detail: true);
    m.quad(d(i, 0), d(i + 1, 0), d(i, h), d(i + 1, h), ombrer(col, 0.62), b0: b0 + kBiaisFlanc, detail: true);
  }
}

/// Boîte (dessus + 4 flancs) centrée en (x, y), orientée de [capDeg].
void bloc(Maillage m, double x, double y, double z, double capDeg, double lg, double la, double h, int col,
    {double b0 = 0}) =>
    m.boite(x, y, z, capDeg, lg, la, h, col, b0: b0);

/// Traverses d'un chemin (maillage de détail, dessiné de près seulement).
void traverses(Maillage m, PathDef ch, Pose pose, double Function(double s) alt,
    [List<PathDef> autres = const []]) {
  final len = ch.geom.length;
  if (len <= 0) return;
  const pas = 9.0, lg = 3.4, la = 24.0, h = 1.3;
  for (var s = pas / 2; s < len - 1; s += pas) {
    // Aiguillage : là où la voie se superpose à une autre, une seule rangée.
    final loc = ch.geom.poseAt(s).offset;
    if (autres.any((a) => a.geom.nearest(loc).$1 < 14)) continue;
    final w = ch.geom.poseAt(s).toWorld(pose);
    final z = alt(s) + kHBallast - 0.3;
    final th = w.cap * kDegToRad;
    final ux = math.cos(th), uy = math.sin(th), vx = -uy, vy = ux;
    List<double> p(double a, double b, double hh) => [w.x + ux * a + vx * b, z + hh, w.y + uy * a + vy * b];
    final l2 = lg / 2, w2 = la / 2;
    m.quad(p(-l2, -w2, h), p(l2, -w2, h), p(-l2, w2, h), p(l2, w2, h), kTraverse, b0: 9);
    m.quad(p(-l2, -w2, 0), p(l2, -w2, 0), p(-l2, -w2, h), p(l2, -w2, h), ombrer(kTraverse, 0.7), b0: 9);
    m.quad(p(-l2, w2, 0), p(l2, w2, 0), p(-l2, w2, h), p(l2, w2, h), ombrer(kTraverse, 0.7), b0: 9);
  }
}

double _zChemin(Layout l, RailInstance r, PathDef ch, double s, double exag, [ProfilZ? profil]) {
  if (profil != null) {
    final i = profil.def(r.defId).chemins.indexOf(ch);
    if (i >= 0) return profil.z(r, i, s) * exag;
  }
  final len = ch.geom.length;
  final zde = altitudeConnecteur(l, r, ch.de);
  final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
  return (zde + (zvers - zde) * (len <= 0 ? 0 : s / len)) * exag;
}

/// Aiguillage : deux lames par chemin (fermées si le chemin est actif, sinon
/// écartées), cœur, boîtier de manœuvre avec tringle et voyant d'état. Les
/// deux états ont donc deux modèles visiblement différents.
void detailAiguillage(Maillage m, Layout l, RailInstance r, TrackDef d, double exag, [ProfilZ? profil]) {
  final actifs = cheminsActifs(r, d);
  final lames = lamesParChemin(d);
  if (lames.isEmpty) return;
  const ecart = 2.4; // ouverture des lames (mm)
  final demiVoie = d.voie / 2 + 1.2;

  // Lames.
  for (final e in lames.entries) {
    final ch = d.chemins[e.key];
    final ls = longueurLame(ch);
    final ferme = actifs.contains(e.key);
    for (final sg in e.value) {
      const n = 8;
      final c = <List<double>>[];
      final nn = <Offset>[];
      for (var k = 0; k <= n; k++) {
        final s = ls * k / n;
        final w = ch.geom.poseAt(s).toWorld(r.pose);
        final nl = w.normaleGauche;
        final dep = ferme ? 0.0 : -sg * ecart * (1 - s / ls);
        final lat = sg * demiVoie + dep;
        c.add([w.x + nl.dx * lat, _zChemin(l, r, ch, s, exag, profil) + kHBallast, w.y + nl.dy * lat]);
        nn.add(nl);
      }
      barre(m, c, nn, kDemiRail, kHRail + 0.7, ferme ? kAcierClair : kAcierSombre, b0: -2);
    }
  }

  // Cœur : là où le rail intérieur d'un chemin croise celui d'un autre.
  final coeur = coeurEffectif(r, d) == 'isolant' ? kCoeurIsolant : kCoeurMetal;
  for (final e in lames.entries) {
    for (final sg in e.value) {
      final p = d.chemins[e.key];
      for (final f in lames.entries) {
        if (f.key <= e.key || !f.value.contains(-sg)) continue;
        final q = d.chemins[f.key];
        // Rail intérieur de p (côté sg) contre celui de q (côté −sg).
        var meilleur = double.infinity;
        Pose? wp;
        final lp = p.geom.length, lq = q.geom.length;
        for (var sp = longueurLame(p); sp <= lp; sp += 2) {
          final a = p.geom.poseAt(sp);
          final pa = a.offset + a.normaleGauche * (sg * demiVoie);
          for (var sq = longueurLame(q); sq <= lq; sq += 2) {
            final b = q.geom.poseAt(sq);
            final pb = b.offset + b.normaleGauche * (-sg * demiVoie);
            final dist = (pa - pb).distance;
            if (dist < meilleur) {
              meilleur = dist;
              wp = Pose((pa.dx + pb.dx) / 2, (pa.dy + pb.dy) / 2, a.cap);
            }
          }
        }
        if (wp == null || meilleur > 4) continue;
        final w = wp.toWorld(r.pose);
        final z = _zChemin(l, r, p, 0, exag, profil) + kHBallast;
        bloc(m, w.x, w.y, z, w.cap, 15, 4.6, kHRail + 0.5, coeur, b0: -2);
      }
    }
  }

  // Boîtier de manœuvre du côté opposé aux autres voies, tringle et voyant.
  var cote = 0;
  for (final v in lames.values) {
    for (final s in v) {
      cote += s;
    }
  }
  final sb = cote > 0 ? -1.0 : 1.0;
  final base = d.chemins[0];
  final sBoitier = math.min(30.0, base.geom.length * 0.2);
  final w = base.geom.poseAt(sBoitier).toWorld(r.pose);
  final nl = w.normaleGauche;
  final z0 = _zChemin(l, r, base, sBoitier, exag, profil) + kHBallast - 0.5;
  final e = etatEffectif(r, d);
  final decal = (e - (d.etats.length - 1) / 2) * 4.0; // la tringle coulisse
  final th = w.cap * kDegToRad;
  final ux = math.cos(th), uy = math.sin(th);
  final dist = d.estHoe ? 20.0 : 27.0; // axe du boîtier au centre de la voie
  final bx = w.x + nl.dx * sb * dist + ux * decal, by = w.y + nl.dy * sb * dist + uy * decal;
  bloc(m, w.x + nl.dx * sb * dist, w.y + nl.dy * sb * dist, z0, w.cap, 17, 11, 6.5, kBoitier, b0: -4);
  // Tringle : du boîtier à la voie, décalée selon l'état.
  final mx = w.x + nl.dx * sb * (dist - 11), my = w.y + nl.dy * sb * (dist - 11);
  final tx = (mx + (w.x + nl.dx * sb * (demiVoie + 2))) / 2 + ux * decal;
  final ty = (my + (w.y + nl.dy * sb * (demiVoie + 2))) / 2 + uy * decal;
  final lgTringle = (dist - 11 - demiVoie - 2).abs();
  bloc(m, tx, ty, z0 + 2, w.cap + 90, lgTringle, 2.2, 1.6, kAcierSombre, b0: -5);
  // Voyant d'état sur le dessus du boîtier.
  bloc(m, bx - ux * decal, by - uy * decal, z0 + 6.5, w.cap, 6, 6, 0.8, kCouleursEtat[e % kCouleursEtat.length],
      b0: -6);
}

/// Plaque tournante : fosse, bord, moyeu ; le pont (chemin actif) est tracé
/// avec ses poutres par la scène. [m] reçoit le décor statique.
void detailPlaque(Maillage m, Layout l, RailInstance r, TrackDef d, double exag) {
  final pl = d.plaque;
  if (pl == null) return;
  final z = altitudeConnecteur(l, r, 0) * exag;
  final c = Pose(pl.centre.dx, pl.centre.dy, 0).toWorld(r.pose);
  const n = 40;
  final rf = pl.rayonFosse;
  final rb = math.max(rf - 7, rf * 0.8);
  List<double> pt(double rayon, int k, double h) {
    final a = 2 * math.pi * k / n;
    return [c.x + rayon * math.cos(a), z + h, c.y + rayon * math.sin(a)];
  }

  for (var k = 0; k < n; k++) {
    final k2 = (k + 1) % n;
    // Fond de fosse (en triangles autour du centre).
    m.tri([c.x, z + 0.25, c.y], pt(rb, k, 0.25), pt(rb, k2, 0.25), kFosse, b0: 120);
    // Bord : dessus, paroi extérieure, paroi intérieure.
    final cl = k.isEven ? 1.0 : 0.94;
    m.quad(pt(rb, k, 3.2), pt(rf, k, 3.2), pt(rb, k2, 3.2), pt(rf, k2, 3.2), ombrer(kBordFosse, cl), b0: 40);
    m.quad(pt(rf, k, 0), pt(rf, k2, 0), pt(rf, k, 3.2), pt(rf, k2, 3.2), ombrer(kBordFosse, 0.75 * cl), b0: 40);
    m.quad(pt(rb, k, 0.25), pt(rb, k2, 0.25), pt(rb, k, 3.2), pt(rb, k2, 3.2), ombrer(kBordFosse, 0.55 * cl), b0: 40);
  }
  // Moyeu (octogone surélevé).
  const nm = 12;
  final rm = math.min(9.0, rf * 0.2);
  for (var k = 0; k < nm; k++) {
    final a1 = 2 * math.pi * k / nm, a2 = 2 * math.pi * (k + 1) / nm;
    List<double> p(double a, double h) => [c.x + rm * math.cos(a), z + h, c.y + rm * math.sin(a)];
    m.tri([c.x, z + 7.2, c.y], p(a1, 7.2), p(a2, 7.2), kMoyeu, b0: -8);
    m.quad(p(a1, 0.25), p(a2, 0.25), p(a1, 7.2), p(a2, 7.2), ombrer(kMoyeu, 0.7), b0: -8);
  }
}

/// Poutres du pont de la plaque, le long du chemin actif.
void detailPont(Maillage m, Layout l, RailInstance r, TrackDef d, PathDef ch, double exag) {
  final len = ch.geom.length;
  if (len <= 0) return;
  final z = _zChemin(l, r, ch, 0, exag);
  const n = 4;
  for (final sg in [1.0, -1.0]) {
    final c = <List<double>>[];
    final nn = <Offset>[];
    for (var k = 0; k <= n; k++) {
      final w = ch.geom.poseAt(len * k / n).toWorld(r.pose);
      final nl = w.normaleGauche;
      c.add([w.x + nl.dx * sg * 10.5, z + 0.3, w.y + nl.dy * sg * 10.5]);
      nn.add(nl);
    }
    barre(m, c, nn, 1.6, 5.2, kPontPlaque, b0: 10);
  }
  // Traverses d'extrémité du pont.
  for (final s in [0.0, len]) {
    final w = ch.geom.poseAt(s).toWorld(r.pose);
    bloc(m, w.x, w.y, z + 0.3, w.cap, 3, 24, 5.2, kPontPlaque, b0: 10);
  }
}
