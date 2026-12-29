// Tracé orthogonal des fils du câblage et édition des tracés manuels
// (coudes, segments). Aucune dépendance à l'interface : testable.
import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Pas de la grille d'aimantation (mm).
const double kGrilleFil = 7;

/// Longueur de la sortie droite à la broche (mm).
const double kSortieBroche = 14;

const double _eps = 0.01;

/// Extrémité d'un fil : position et direction de sortie (null = libre).
class BoutFil {
  final Offset p;
  final Offset? dir;
  const BoutFil(this.p, [this.dir]);
}

/// Aimante un point : d'abord sur les coordonnées des [reperes] proches
/// (alignement avec les broches et les autres coudes), sinon sur la grille.
Offset aimanter(Offset p, [Iterable<Offset> reperes = const []]) => Offset(
    aimanterValeur(p.dx, reperes.map((e) => e.dx)), aimanterValeur(p.dy, reperes.map((e) => e.dy)));

double aimanterValeur(double v, [Iterable<double> reperes = const []]) {
  double? proche;
  for (final r in reperes) {
    if ((r - v).abs() <= kGrilleFil * 0.6 && (proche == null || (r - v).abs() < (proche - v).abs())) {
      proche = r;
    }
  }
  return proche ?? (v / kGrilleFil).round() * kGrilleFil;
}

bool _horizontal(Offset d) => d.dx.abs() >= d.dy.abs();
double _produit(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
bool _aligne(Offset a, Offset b) => (a.dx - b.dx).abs() < _eps || (a.dy - b.dy).abs() < _eps;

/// Polyligne orthogonale de a vers b, passant par les [points].
List<Offset> tracerFil(BoutFil a, BoutFil b, [List<Offset> points = const []]) {
  final res = points.isEmpty ? _auto(a, b) : _parPoints(a, b, points);
  return simplifier(res);
}

List<Offset> _auto(BoutFil a, BoutFil b) {
  final da = a.dir, db = b.dir;
  final sa = da == null ? a.p : a.p + da * kSortieBroche;
  final sb = db == null ? b.p : b.p + db * kSortieBroche;
  final milieu = <Offset>[];
  if (!_aligne(sa, sb)) {
    final ha = da == null ? null : _horizontal(da);
    final hb = db == null ? null : _horizontal(db);
    if (ha != null && hb != null && ha == hb) {
      // Sorties parallèles : tracé en Z (ou en U).
      double u(Offset o) => ha ? o.dx : o.dy;
      final sensA = u(da!).sign, sensB = u(db!).sign;
      double? m;
      if (sensA == sensB) {
        m = sensA > 0 ? math.max(u(sa), u(sb)) : math.min(u(sa), u(sb));
      } else if ((u(sb) - u(sa)) * sensA > 0) {
        m = aimanterValeur((u(sa) + u(sb)) / 2);
      }
      if (m != null) {
        milieu.addAll(ha ? [Offset(m, sa.dy), Offset(m, sb.dy)] : [Offset(sa.dx, m), Offset(sb.dx, m)]);
      } else {
        // Broches dos à dos : on passe entre les deux.
        double v(Offset o) => ha ? o.dy : o.dx;
        final n = aimanterValeur((v(sa) + v(sb)) / 2);
        milieu.addAll(ha ? [Offset(sa.dx, n), Offset(sb.dx, n)] : [Offset(n, sa.dy), Offset(n, sb.dy)]);
      }
    } else {
      final horizontalDabord = ha ?? (hb == null ? true : !hb);
      final h = Offset(sb.dx, sa.dy), v = Offset(sa.dx, sb.dy);
      // Le coin qui ne fait revenir sur aucune des deux sorties.
      bool bon(Offset c) =>
          (da == null || _produit(c - sa, da) >= -_eps) && (db == null || _produit(c - sb, db) >= -_eps);
      final choix = horizontalDabord ? [h, v] : [v, h];
      milieu.add(choix.firstWhere(bon, orElse: () => choix.first));
    }
  }
  return [a.p, sa, ...milieu, sb, b.p];
}

List<Offset> _parPoints(BoutFil a, BoutFil b, List<Offset> points) {
  final etapes = <Offset>[a.p];
  // Détour par une sortie droite si le premier coude est « derrière » la broche.
  bool derriere(BoutFil e, Offset q) {
    final d = e.dir;
    if (d == null) return false;
    final v = q - e.p;
    return v.dx * d.dx + v.dy * d.dy < -_eps;
  }

  if (derriere(a, points.first)) etapes.add(a.p + a.dir! * kSortieBroche);
  etapes.addAll(points);
  if (derriere(b, points.last)) etapes.add(b.p + b.dir! * kSortieBroche);
  etapes.add(b.p);

  final res = <Offset>[etapes.first];
  var horizontal = a.dir == null ? true : _horizontal(a.dir!);
  for (var i = 1; i < etapes.length; i++) {
    final p = res.last, q = etapes[i];
    if (!_aligne(p, q)) {
      final arrivee = i == etapes.length - 1 ? b.dir : null;
      var hd = arrivee == null ? horizontal : !_horizontal(arrivee); // arriver dans l'axe
      var retour = false;
      if (res.length > 1) {
        final avant = p - res[res.length - 2];
        final suite = hd ? Offset(q.dx - p.dx, 0) : Offset(0, q.dy - p.dy);
        retour = _produit(avant, suite) < -_eps;
      }
      if (retour && arrivee != null) {
        // Ne pas revenir sur ses pas : on rejoint la broche par sa sortie.
        final s = q + arrivee * kSortieBroche;
        res.addAll(_horizontal(arrivee)
            ? [Offset(s.dx, p.dy), Offset(s.dx, q.dy)]
            : [Offset(p.dx, s.dy), Offset(q.dx, s.dy)]);
      } else {
        if (retour) hd = !hd;
        res.add(hd ? Offset(q.dx, p.dy) : Offset(p.dx, q.dy));
      }
    }
    final d = q - res.last;
    if (d.distance > _eps) horizontal = _horizontal(d);
    res.add(q);
  }
  return res;
}

/// Retire les points confondus et les points au milieu d'une ligne droite.
/// [retours] : retire aussi les allers-retours (sinon ils sont conservés pour
/// que le fil passe bien par les coudes posés).
List<Offset> simplifier(List<Offset> pts, {bool retours = false}) {
  final res = <Offset>[];
  for (final p in pts) {
    if (res.isNotEmpty && (res.last - p).distance < _eps) continue;
    while (res.length >= 2) {
      final a = res[res.length - 2], b = res.last;
      final colX = (a.dx - b.dx).abs() < _eps && (b.dx - p.dx).abs() < _eps;
      final colY = (a.dy - b.dy).abs() < _eps && (b.dy - p.dy).abs() < _eps;
      if (!colX && !colY) break;
      if (!retours && _produit(b - a, p - b) < 0) break;
      res.removeLast();
    }
    if (res.isNotEmpty && (res.last - p).distance < _eps) continue;
    res.add(p);
  }
  return res;
}

double distanceSegment(Offset p, Offset a, Offset b) {
  final v = b - a;
  final l2 = v.distanceSquared;
  if (l2 < _eps) return (p - a).distance;
  final t = (((p - a).dx * v.dx + (p - a).dy * v.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + v * t.toDouble())).distance;
}

/// Segment de la polyligne le plus proche de [p] (index, distance).
(int, double) segmentProche(List<Offset> pts, Offset p) {
  var best = 0;
  var bd = double.infinity;
  for (var i = 0; i + 1 < pts.length; i++) {
    final d = distanceSegment(p, pts[i], pts[i + 1]);
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return (best, bd);
}

/// Déplace le segment [index] de la polyligne [trace] perpendiculairement à
/// lui-même, de [delta]. Les deux extrémités (broches) restent fixes.
/// Retourne les nouveaux coudes.
List<Offset> deplacerSegment(List<Offset> trace, int index, Offset delta) {
  if (index < 0 || index + 1 >= trace.length) return trace.sublist(1, trace.length - 1);
  final pts = List<Offset>.of(trace);
  var i = index;
  Offset sortie(Offset de, Offset vers) {
    final v = vers - de;
    return de + v / v.distance * math.min(kSortieBroche, v.distance / 2);
  }

  if (i == 0) {
    final s = sortie(pts[0], pts[1]);
    pts.insertAll(1, [s, s]);
    i = 2;
  }
  if (i + 1 == pts.length - 1) {
    final t = sortie(pts[i + 1], pts[i]);
    pts.insertAll(i + 1, [t, t]);
  }
  final a = pts[i], b = pts[i + 1];
  final horizontal = _horizontal(b - a);
  final v = cibleSegment(trace, index, delta);
  pts[i] = horizontal ? Offset(a.dx, v) : Offset(v, a.dy);
  pts[i + 1] = horizontal ? Offset(b.dx, v) : Offset(v, b.dy);
  return pts.sublist(1, pts.length - 1);
}

/// Coordonnée (Y si horizontal, X sinon) où arrive le segment [index] glissé
/// de [delta].
double cibleSegment(List<Offset> trace, int index, Offset delta) {
  final a = trace[index], b = trace[index + 1];
  return _horizontal(b - a)
      ? aimanterValeur(a.dy + delta.dy, [trace.first.dy, trace.last.dy])
      : aimanterValeur(a.dx + delta.dx, [trace.first.dx, trace.last.dx]);
}

/// V6.7 : index du premier segment de [trace] confondu avec le segment a–b
/// (fils d'un même tronc, dessinés l'un sur l'autre), sinon -1.
int segmentConfondu(List<Offset> trace, Offset a, Offset b) {
  final h = _horizontal(b - a);
  double fixe(Offset o) => h ? o.dy : o.dx;
  double long(Offset o) => h ? o.dx : o.dy;
  final de = math.min(long(a), long(b)), jusqua = math.max(long(a), long(b));
  for (var i = 0; i + 1 < trace.length; i++) {
    final p = trace[i], q = trace[i + 1];
    if ((fixe(p) - fixe(a)).abs() > 0.5 || (fixe(q) - fixe(a)).abs() > 0.5) continue;
    final commun = math.min(jusqua, math.max(long(p), long(q))) - math.max(de, math.min(long(p), long(q)));
    if (commun > 1) return i;
  }
  return -1;
}

/// V6.7 : [trace] suit le tronc a–b déplacé à la coordonnée [v]. Retourne ses
/// nouveaux coudes.
List<Offset> suivreTronc(List<Offset> trace, Offset a, Offset b, double v) {
  var t = List<Offset>.of(trace);
  final h = _horizontal(b - a);
  if ((v - (h ? a.dy : a.dx)).abs() > 0.01) {
    for (var n = 0; n < 4; n++) {
      final i = segmentConfondu(t, a, b);
      if (i < 0) break;
      final d = h ? Offset(0, v - t[i].dy) : Offset(v - t[i].dx, 0);
      final brut = deplacerSegment(t, i, d);
      // Même coordonnée que le fil glissé, sans nouvel aimantage.
      final ancien = h ? t[i].dy + d.dy : t[i].dx + d.dx;
      t = [
        t.first,
        for (final p in brut)
          h
              ? ((p.dy - ancien).abs() <= kGrilleFil ? Offset(p.dx, v) : p)
              : ((p.dx - ancien).abs() <= kGrilleFil ? Offset(v, p.dy) : p),
        t.last,
      ];
    }
  }
  return t.sublist(1, t.length - 1);
}

/// Nettoie les coudes après un déplacement de segment.
List<Offset> nettoyerCoudes(BoutFil a, BoutFil b, List<Offset> points) {
  final t = simplifier([a.p, ...points, b.p], retours: true);
  return t.length <= 2 ? <Offset>[] : t.sublist(1, t.length - 1);
}

/// Insère un coude en [p] à la bonne place le long du fil.
(List<Offset>, int) insererCoude(BoutFil a, BoutFil b, List<Offset> points, Offset p, [List<Offset>? affiche]) {
  final trace = affiche ?? tracerFil(a, b, points);
  double abscisse(Offset q) {
    final (i, _) = segmentProche(trace, q);
    var s = 0.0;
    for (var k = 0; k < i; k++) {
      s += (trace[k + 1] - trace[k]).distance;
    }
    return s + math.min((q - trace[i]).distance, (trace[i + 1] - trace[i]).distance);
  }

  // Sans coude existant, on fige le tracé automatique pour qu'il ne saute pas.
  final base = points.isEmpty ? trace.sublist(1, trace.length - 1) : List<Offset>.of(points);
  final s = abscisse(p);
  var k = 0;
  while (k < base.length && abscisse(base[k]) < s) {
    k++;
  }
  base.insert(k, p);
  return (base, k);
}

/// Coudes d'un fil quand la broche d'une extrémité passe de [avant] à
/// [apres] : la sortie suit la broche et les segments restent d'équerre.
/// [points] est ordonné à partir de cette extrémité.
List<Offset> suivreBroche(List<Offset> points, Offset avant, Offset apres) {
  if (points.isEmpty) return points;
  final res = List<Offset>.of(points);
  final d = apres - avant;
  final w = res.first;
  final surY = (w.dy - avant.dy).abs() < _eps, surX = (w.dx - avant.dx).abs() < _eps;
  if (!surX && !surY) return res;
  if ((w - avant).distance <= kSortieBroche * 1.5) {
    res[0] = w + d;
    if (res.length > 1) {
      final n = res[1];
      if ((n.dx - w.dx).abs() < _eps) {
        res[1] = Offset(n.dx + d.dx, n.dy);
      } else if ((n.dy - w.dy).abs() < _eps) {
        res[1] = Offset(n.dx, n.dy + d.dy);
      }
    }
  } else {
    res[0] = surY ? Offset(w.dx, w.dy + d.dy) : Offset(w.dx + d.dx, w.dy);
  }
  return res;
}
