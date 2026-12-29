// V6.5 — Routage d'ensemble des fils : chaque fil est tracé en tenant compte
// des composants et des fils déjà tracés (voies séparées, peu de croisements).
// Aucune dépendance à l'interface : testable.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'routage.dart';

/// Écart entre deux fils parallèles (mm).
const double kVoie = 7;

/// Au-delà de cette distance (mm, en équerre), un fil peut être étiqueté.
const double kLongueurEtiquette = 1200;

/// V6.7 : seuil pour un fil qui va d'un module à un point du plan.
const double kLongueurEtiquettePlan = 300;

/// V6.5.1 : part de la longueur « offerte » quand un fil suit le tronc de son réseau.
const double kRemiseTronc = 0.6;

class FilARouter {
  final String id;
  final BoutFil a, b;
  final String cleA, cleB; // bornes
  final List<Offset> points; // coudes posés à la main
  final int couleur;
  const FilARouter(this.id, this.a, this.b, this.cleA, this.cleB, [this.points = const [], this.couleur = 0]);
}

double distanceEquerre(Offset a, Offset b) => (a.dx - b.dx).abs() + (a.dy - b.dy).abs();

/// V6.5.1 : réseaux électriques. Les fils de même couleur reliés par des bornes
/// communes forment un seul réseau, dessiné comme un tronc et des dérivations.
/// Retourne les groupes d'identifiants (un fil isolé forme son propre groupe).
List<List<String>> reseauxDeFils(List<FilARouter> fils) {
  final parent = <String, String>{};
  String racine(String x) {
    while (parent[x] != null && parent[x] != x) {
      x = parent[x]!;
    }
    return x;
  }

  String cle(FilARouter f, String borne) => '${f.couleur}|$borne';
  for (final f in fils) {
    final a = racine(cle(f, f.cleA)), b = racine(cle(f, f.cleB));
    parent[a] = a;
    parent[b] = a;
  }
  final res = <String, List<String>>{};
  for (final f in fils) {
    (res[racine(cle(f, f.cleA))] ??= []).add(f.id);
  }
  return res.values.toList();
}

/// Points de dérivation d'un réseau : au moins trois directions s'y rejoignent.
List<Offset> jonctions(List<List<Offset>> traces) {
  final res = <Offset>[];
  for (final t in traces) {
    for (final p in t) {
      if (res.any((q) => (q - p).distance < 0.5)) continue;
      final directions = <int>{};
      for (final u in traces) {
        for (var i = 0; i + 1 < u.length; i++) {
          final a = u[i], b = u[i + 1];
          if (distanceSegment(p, a, b) > 0.5) continue;
          for (final bout in [a, b]) {
            if ((bout - p).distance > 0.5) directions.add(_numeroDirection(bout - p));
          }
        }
      }
      if (directions.length >= 3) res.add(p);
    }
  }
  return res;
}

class _Seg {
  final double pos, de, a; // coordonnée fixe, puis étendue
  final String cleA, cleB;
  final int net;
  const _Seg(this.pos, this.de, this.a, this.cleA, this.cleB, this.net);
}

class _Index {
  static const double _pas = 32;
  final h = <int, List<_Seg>>{};
  final v = <int, List<_Seg>>{};

  /// Réseau de chaque fil qui en partage un avec d'autres.
  final Map<String, int> nets;
  final _xs = <int, Set<double>>{}; // colonnes déjà occupées par réseau
  final _ys = <int, Set<double>>{};
  _Index(this.nets);

  int net(FilARouter f) => nets[f.id] ?? -1;
  Set<double> colonnes(FilARouter f) => _xs[net(f)] ?? const {};
  Set<double> lignes(FilARouter f) => _ys[net(f)] ?? const {};
  bool aUnTronc(FilARouter f) => colonnes(f).isNotEmpty || lignes(f).isNotEmpty;

  void ajouter(List<Offset> t, FilARouter f) {
    final n = net(f);
    for (var i = 0; i + 1 < t.length; i++) {
      final p = t[i], q = t[i + 1];
      if ((p.dy - q.dy).abs() < 0.01) {
        if (n >= 0) (_ys[n] ??= {}).add(p.dy);
        (h[(p.dy / _pas).floor()] ??= [])
            .add(_Seg(p.dy, math.min(p.dx, q.dx), math.max(p.dx, q.dx), f.cleA, f.cleB, n));
      } else {
        if (n >= 0) (_xs[n] ??= {}).add(p.dx);
        (v[(p.dx / _pas).floor()] ??= [])
            .add(_Seg(p.dx, math.min(p.dy, q.dy), math.max(p.dy, q.dy), f.cleA, f.cleB, n));
      }
    }
  }

  /// Coût d'un segment : superposition avec les parallèles, croisements.
  /// [pas] : petit pas d'une recherche de chemin (coût proportionnel à la
  /// longueur, croisements comptés au point de départ). [gene] ne compte que la
  /// superposition.
  /// [remise] : longueur gagnée en suivant exactement un fil du même réseau.
  ({double gene, double croisements, double remise}) cout(Offset p, Offset q, FilARouter f, {bool pas = false}) {
    final n = net(f);
    final suivis = <(double, double)>[];
    final horizontal = (p.dy - q.dy).abs() < 0.01;
    final pos = horizontal ? p.dy : p.dx;
    final de = horizontal ? math.min(p.dx, q.dx) : math.min(p.dy, q.dy);
    final a = horizontal ? math.max(p.dx, q.dx) : math.max(p.dy, q.dy);
    var res = 0.0, croisements = 0.0;
    final par = horizontal ? h : v;
    final k = (pos / _pas).floor();
    for (var i = k - 1; i <= k + 1; i++) {
      for (final s in par[i] ?? const <_Seg>[]) {
        if ((s.pos - pos).abs() >= kVoie - 0.5) continue;
        final commun = math.min(a, s.a) - math.max(de, s.de);
        if (n >= 0 && s.net == n && (s.pos - pos).abs() < 0.5) {
          if (commun > 0) suivis.add((math.max(de, s.de), math.min(a, s.a)));
          continue;
        }
        if (commun <= 1) continue;
        // Deux fils d'une même borne se rejoignent forcément : coût réduit.
        final meme = s.cleA == f.cleA || s.cleA == f.cleB || s.cleB == f.cleA || s.cleB == f.cleB;
        res += (pas ? 30 * commun : 600 + 10 * commun) * (meme ? 0.15 : 1);
      }
    }
    final perp = horizontal ? v : h;
    for (var i = (de / _pas).floor(); i <= (a / _pas).floor(); i++) {
      for (final s in perp[i] ?? const <_Seg>[]) {
        if (n >= 0 && s.net == n) continue; // une dérivation n'est pas un croisement
        if ((pas ? s.pos >= de : s.pos > de) && s.pos < a && pos > s.de && pos < s.a) croisements += 45;
      }
    }
    // Union des portions suivies : jamais comptées deux fois.
    suivis.sort((x, y) => x.$1.compareTo(y.$1));
    var long = 0.0, fin = de;
    for (final (d, e) in suivis) {
      if (e > fin) {
        long += e - math.max(d, fin);
        fin = e;
      }
    }
    return (gene: res, croisements: croisements, remise: kRemiseTronc * long);
  }
}

double _coutObstacles(Offset p, Offset q, List<Rect> obstacles) {
  final x1 = math.min(p.dx, q.dx), x2 = math.max(p.dx, q.dx);
  final y1 = math.min(p.dy, q.dy), y2 = math.max(p.dy, q.dy);
  var res = 0.0;
  for (final r in obstacles) {
    if (x2 <= r.left + 0.5 || x1 >= r.right - 0.5 || y2 <= r.top + 0.5 || y1 >= r.bottom - 0.5) continue;
    final dedans =
        math.max(0.0, math.min(x2, r.right) - math.max(x1, r.left)) + math.max(0.0, math.min(y2, r.bottom) - math.max(y1, r.top));
    res += 5000 + 20 * dedans;
  }
  return res;
}

/// Coût d'un tracé, et sa part « gêne » (composants traversés, superpositions,
/// demi-tours). Abandonne dès que [limite] est atteinte.
(double, double) _cout(List<Offset> t, FilARouter f, _Index index, List<Rect> obstacles, double limite) {
  var res = 40.0 * t.length;
  var total = 0.0;
  for (var i = 0; i + 1 < t.length; i++) {
    total += distanceEquerre(t[i], t[i + 1]);
  }
  var gene = 0.0;
  final mini = res + total * (index.aUnTronc(f) ? 1 - kRemiseTronc : 1);
  if (mini >= limite) return (mini, gene); // trop long pour gagner
  for (var i = 0; i + 1 < t.length && res < limite; i++) {
    final p = t[i], q = t[i + 1];
    final x = index.cout(p, q, f);
    var g = x.gene + _coutObstacles(p, q, obstacles);
    if (i > 0) {
      final u = p - t[i - 1], w = q - p;
      if (u.dx * w.dx + u.dy * w.dy < 0) g += 3000; // demi-tour
    }
    gene += g;
    res += distanceEquerre(p, q) - x.remise + g + x.croisements;
  }
  return (res, gene);
}

List<Offset> _router(FilARouter f, _Index index, List<Rect> obstacles) {
  final a = f.a, b = f.b;
  Offset sortie(BoutFil e, double l) => e.dir == null ? e.p : e.p + e.dir! * l;
  var meilleur = tracerFil(a, b);
  var (cout, gene) = _cout(meilleur, f, index, obstacles, double.infinity);
  // Tracé simple sans gêne ni croisement : rien à chercher.
  final tronc = index.aUnTronc(f);
  if (!tronc && gene == 0 && cout <= 40.0 * meilleur.length + distanceEquerre(a.p, b.p) + 4 * kSortieBroche + 0.01) {
    return meilleur;
  }

  void essayer(List<Offset> pts) {
    final t = simplifier(pts);
    if (t.length < 2) return;
    final (c, g) = _cout(t, f, index, obstacles, cout);
    if (c < cout - 0.01) {
      cout = c;
      gene = g;
      meilleur = t;
    }
  }

  // Obstacles proches : on essaie de passer le long de leurs bords.
  final zone = Rect.fromPoints(a.p, b.p).inflate(600);
  final proches = [for (final r in obstacles) if (r.overlaps(zone)) r];
  Iterable<double> voies(double u, double w, double Function(Rect) bas, double Function(Rect) haut) => {
        for (var k = -6; k <= 6; k++) (u + w) / 2 + k * kVoie,
        for (var k = 0; k < 8; k++) ...[
          math.min(u, w) - k * kVoie,
          math.max(u, w) + k * kVoie,
          for (final r in proches) ...[bas(r) - 8 - k * kVoie, haut(r) + 8 + k * kVoie],
        ],
      };

  const sorties = [kSortieBroche, kSortieBroche + kVoie, kSortieBroche + 2 * kVoie];
  for (final la in sorties) {
    final sa = sortie(a, la), sb = sortie(b, la);
    for (final x in {...index.colonnes(f), ...voies(sa.dx, sb.dx, (r) => r.left, (r) => r.right)}) {
      essayer([a.p, sa, Offset(x, sa.dy), Offset(x, sb.dy), sb, b.p]);
    }
    for (final y in {...index.lignes(f), ...voies(sa.dy, sb.dy, (r) => r.top, (r) => r.bottom)}) {
      essayer([a.p, sa, Offset(sa.dx, y), Offset(sb.dx, y), sb, b.p]);
    }
    if (a.dir == null && b.dir == null) break;
  }

  // Encore gêné : recherche d'un chemin entre les composants.
  // Ou tronc à rejoindre.
  if (gene > 0 || tronc) {
    final t = _chemin(f, sortie(a, kSortieBroche), sortie(b, kSortieBroche), index, proches);
    if (t != null) essayer(t);
  }
  return meilleur;
}

/// Lignes d'une grille : sorties de broche, voies voisines, bords des composants.
List<double> _lignes(double u, double w, Iterable<(double, double)> bords, Iterable<double> troncs) {
  final brut = <double>[
    ...troncs,
    u,
    w,
    for (var k = 1; k < 4; k++) ...[u - k * kVoie, u + k * kVoie, w - k * kVoie, w + k * kVoie],
    for (final (bas, haut) in bords)
      for (var k = 0; k < 3; k++) ...[bas - 8 - k * kVoie, haut + 8 + k * kVoie],
  ]..sort();
  final res = <double>[];
  for (final v in brut) {
    if (res.isEmpty || v - res.last > 0.5) res.add(v);
  }
  // Les sorties elles-mêmes doivent être exactement sur la grille.
  for (final v in [u, w]) {
    var proche = 0;
    for (var i = 1; i < res.length; i++) {
      if ((res[i] - v).abs() < (res[proche] - v).abs()) proche = i;
    }
    res[proche] = v;
  }
  return res;
}

const _directions = [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)];

int _numeroDirection(Offset d) => d.dx.abs() >= d.dy.abs() ? (d.dx > 0 ? 0 : 1) : (d.dy > 0 ? 2 : 3);

/// A* sur la grille des [_lignes] ; état = (colonne, ligne, direction).
List<Offset>? _chemin(FilARouter f, Offset sa, Offset sb, _Index index, List<Rect> obstacles) {
  final xs = _lignes(sa.dx, sb.dx, [for (final r in obstacles) (r.left, r.right)], index.colonnes(f));
  final ys = _lignes(sa.dy, sb.dy, [for (final r in obstacles) (r.top, r.bottom)], index.lignes(f));
  final nx = xs.length, ny = ys.length;
  int proche(List<double> l, double v) {
    var res = 0;
    for (var i = 1; i < l.length; i++) {
      if ((l[i] - v).abs() < (l[res] - v).abs()) res = i;
    }
    return res;
  }

  // Estimation du reste : ne doit pas dépasser le coût réel le long d'un tronc.
  final facteur = index.aUnTronc(f) ? 1 - kRemiseTronc : 1.0;
  const arrivee = 5; // état final ; 4 = départ sans direction
  int etat(int x, int y, int d) => (y * nx + x) * 6 + d;
  final gx = proche(xs, sb.dx), gy = proche(ys, sb.dy);
  final d0 = f.a.dir == null ? 4 : _numeroDirection(f.a.dir!);
  final fin = f.b.dir == null ? null : _numeroDirection(-f.b.dir!);
  final couts = List<double>.filled(nx * ny * 6, double.infinity);
  final avant = List<int>.filled(nx * ny * 6, -1);
  final file = _Tas();
  final depart = etat(proche(xs, sa.dx), proche(ys, sa.dy), d0);
  couts[depart] = 0;
  file.ajouter(facteur * distanceEquerre(sa, sb), 0, depart);
  void relacher(int de, int vers, double g, double reste) {
    if (g >= couts[vers]) return;
    couts[vers] = g;
    avant[vers] = de;
    file.ajouter(g + reste, g, vers);
  }

  while (file.nonVide) {
    final (g, e) = file.retirer();
    if (g > couts[e]) continue;
    final d = e % 6, x = (e ~/ 6) % nx, y = (e ~/ 6) ~/ nx;
    if (d == arrivee) {
      final res = <Offset>[];
      for (var k = avant[e]; k >= 0; k = avant[k]) {
        res.add(Offset(xs[(k ~/ 6) % nx], ys[(k ~/ 6) ~/ nx]));
      }
      return [f.a.p, ...res.reversed, f.b.p];
    }
    final p = Offset(xs[x], ys[y]);
    if (x == gx && y == gy) {
      final virage = fin == null || d == fin ? 0.0 : (d == (fin ^ 1) ? 3000.0 : 40.0);
      relacher(e, etat(x, y, arrivee), g + virage, 0);
    }
    for (var nd = 0; nd < 4; nd++) {
      if (d < 4 && nd == (d ^ 1)) continue; // pas de demi-tour
      final x2 = x + _directions[nd].dx.toInt(), y2 = y + _directions[nd].dy.toInt();
      if (x2 < 0 || x2 >= nx || y2 < 0 || y2 >= ny) continue;
      final q = Offset(xs[x2], ys[y2]);
      final c = index.cout(p, q, f, pas: true);
      final ng = g +
          distanceEquerre(p, q) -
          c.remise +
          c.gene +
          c.croisements +
          (d < 4 && nd != d ? 40 : 0) +
          _coutObstacles(p, q, obstacles);
      relacher(e, etat(x2, y2, nd), ng, facteur * distanceEquerre(q, sb));
    }
  }
  return null;
}

/// File de priorité minimale (tas binaire).
class _Tas {
  final _e = <(double, double, int)>[]; // priorité, coût, état
  bool get nonVide => _e.isNotEmpty;

  void ajouter(double priorite, double cout, int etat) {
    var i = _e.length;
    _e.add((priorite, cout, etat));
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_e[p].$1 <= priorite) break;
      _e[i] = _e[p];
      i = p;
    }
    _e[i] = (priorite, cout, etat);
  }

  (double, int) retirer() {
    final tete = _e.first;
    final dernier = _e.removeLast();
    if (_e.isNotEmpty) {
      var i = 0;
      while (2 * i + 1 < _e.length) {
        var m = 2 * i + 1;
        if (m + 1 < _e.length && _e[m + 1].$1 < _e[m].$1) m++;
        if (_e[m].$1 >= dernier.$1) break;
        _e[i] = _e[m];
        i = m;
      }
      _e[i] = dernier;
    }
    return (tete.$2, tete.$3);
  }
}

/// Tracés de tous les fils : ceux posés à la main d'abord (inchangés), puis les
/// automatiques du plus court au plus long.
Map<String, List<Offset>> routerTout(List<FilARouter> fils, List<Rect> obstacles) {
  final res = <String, List<Offset>>{};
  final parId = {for (final f in fils) f.id: f};
  final groupes = [for (final g in reseauxDeFils(fils)) if (g.length > 1) g];
  final index = _Index({
    for (var n = 0; n < groupes.length; n++)
      for (final id in groupes[n]) id: n,
  });
  for (final f in fils) {
    if (f.points.isEmpty) continue;
    final t = tracerFil(f.a, f.b, f.points);
    res[f.id] = t;
    index.ajouter(t, f);
  }
  // Réseau par réseau, du plus court au plus long ; dans un réseau, le fil le
  // plus long d'abord : il pose le tronc que les autres rejoignent.
  double long(FilARouter f) => distanceEquerre(f.a.p, f.b.p);
  final rang = <String, (double, String)>{};
  for (final g in reseauxDeFils(fils)) {
    final court = g.map((id) => long(parId[id]!)).reduce(math.min);
    final nom = g.reduce((x, y) => x.compareTo(y) < 0 ? x : y);
    for (final id in g) {
      rang[id] = (court, nom);
    }
  }
  final autos = [for (final f in fils) if (f.points.isEmpty) f]..sort((x, y) {
      var c = rang[x.id]!.$1.compareTo(rang[y.id]!.$1);
      if (c == 0) c = rang[x.id]!.$2.compareTo(rang[y.id]!.$2);
      if (c == 0) c = long(y).compareTo(long(x));
      return c != 0 ? c : x.id.compareTo(y.id);
    });
  for (final f in autos) {
    final t = _router(f, index, obstacles);
    res[f.id] = t;
    index.ajouter(t, f);
  }
  return res;
}
