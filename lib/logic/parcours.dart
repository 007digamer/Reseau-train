// V5 : parcours de la voie à partir d'un point, en suivant la position des
// aiguillages ; emplacement des ILS et section (canton) d'un point.
import 'dart:ui' show Offset;

import '../model/geometry.dart';
import '../model/layout.dart';
import 'topology.dart';

/// Point d'une voie : abscisse [t] (mm) sur un chemin d'un rail ;
/// [sens] = +1 vers la fin du chemin, -1 vers son début.
class PointVoie {
  final String rail;
  final int chemin;
  final double t;
  final int sens;
  const PointVoie(this.rail, this.chemin, this.t, [this.sens = 1]);

  PointVoie get demiTour => PointVoie(rail, chemin, t, -sens);
  PointVoie oriente(int s) => PointVoie(rail, chemin, t, s);
}

/// Morceau de chemin parcouru, de [de] à [a].
class Troncon {
  final String rail;
  final int chemin;
  final double de, a;
  final int sens;
  const Troncon(this.rail, this.chemin, this.de, this.a, this.sens);
  double get longueur => (a - de).abs();
}

/// ILS rencontré à [distance] mm, au point [point] (orienté à l'arrivée).
class Rencontre {
  final String ils;
  final double distance;
  final PointVoie point;
  const Rencontre(this.ils, this.distance, this.point);
}

typedef EtatDe = int Function(String rail);

class PlanVoie {
  PlanVoie(this.layout, this.def, this.topo) {
    for (final r in layout.rails) {
      _rails[r.id] = r;
    }
    for (final d in layout.automatismes.points) {
      _indexer(d.id, d.pos);
    }
    for (final r in layout.rails) {
      final d = def(r.defId);
      if (d.capteur != null && d.chemins.isNotEmpty) {
        _indexer(r.id, Emplacement.surRail(r.id, 0, d.chemins.first.geom.length / 2));
      }
    }
  }

  final Layout layout;
  final DefResolver def;
  final Topologie topo;

  /// V5.3 : écartement de la voie au rail [rail].
  String ecartement(String rail) => def(_rails[rail]?.defId ?? '').ecartement;
  final Map<String, RailInstance> _rails = {};
  final Map<String, List<(String, double)>> _ils = {}; // « rail/chemin » -> (ILS, t)
  final Map<String, PointVoie> _positions = {};

  /// Position d'un ILS (détecteur posé ou rail détecteur).
  PointVoie? pointIls(String id) => _positions[id];

  void _ajouter(String ils, String rail, int chemin, double t) {
    _ils.putIfAbsent(cleChemin(rail, chemin), () => []).add((ils, t));
    _positions.putIfAbsent(ils, () => PointVoie(rail, chemin, t));
  }

  void _indexer(String ils, Emplacement e) {
    final r = _rails[e.rail];
    if (r == null) return;
    if (!e.surJonction) {
      final d = def(r.defId);
      final ch = e.chemin ?? 0;
      if (ch < d.chemins.length) _ajouter(ils, r.id, ch, e.t ?? 0);
      return;
    }
    // Sur une jonction : visible depuis les deux rails.
    final autre = topo.partenaire[cleConn(e.rail, e.connecteur!)];
    for (final c in [ConnRef(e.rail, e.connecteur!), if (autre != null) autre]) {
      final d = def(_rails[c.rail]!.defId);
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        if (ch.de == c.conn) _ajouter(ils, c.rail, pi, 0);
        if (ch.vers == c.conn) _ajouter(ils, c.rail, pi, ch.geom.length);
      }
    }
  }

  /// Chemin emprunté en entrant par le connecteur [c] : (chemin, sens).
  (int, int)? _entree(ConnRef c, EtatDe etat) {
    final r = _rails[c.rail];
    if (r == null) return null;
    final d = def(r.defId);
    final candidats = <(int, int)>[];
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final ch = d.chemins[pi];
      if (ch.de == c.conn) candidats.add((pi, 1));
      if (ch.vers == c.conn) candidats.add((pi, -1));
    }
    if (candidats.isEmpty) return null;
    if (d.etats.isEmpty) return candidats.first;
    final actifs = d.etats[etat(c.rail).clamp(0, d.etats.length - 1).toInt()];
    for (final x in candidats) {
      if (actifs.contains(x.$1)) return x;
    }
    // Prise en talon d'un aiguillage : on passe ; plaque non alignée : arrêt.
    return d.selonEtat ? null : candidats.first;
  }

  Iterable<Troncon> troncons(PointVoie p, EtatDe etat) sync* {
    var rail = p.rail;
    var chemin = p.chemin;
    var t = p.t;
    var sens = p.sens;
    for (var i = 0; i < 400; i++) {
      final r = _rails[rail];
      if (r == null) return;
      final d = def(r.defId);
      if (chemin < 0 || chemin >= d.chemins.length) return;
      final ch = d.chemins[chemin];
      final fin = sens > 0 ? ch.geom.length : 0.0;
      yield Troncon(rail, chemin, t, fin, sens);
      final conn = sens > 0 ? ch.vers : ch.de;
      if (conn < 0) return;
      final autre = topo.partenaire[cleConn(rail, conn)];
      if (autre == null) return;
      final suite = _entree(autre, etat);
      if (suite == null) return;
      rail = autre.rail;
      chemin = suite.$1;
      sens = suite.$2;
      t = sens > 0 ? 0 : def(_rails[rail]!.defId).chemins[chemin].geom.length;
    }
  }

  /// Point atteint après [distance] mm (arrêt au bout de la voie).
  PointVoie avancer(PointVoie p, double distance, EtatDe etat) {
    if (distance <= 0) return p;
    var reste = distance;
    var res = p;
    for (final x in troncons(p, etat)) {
      if (reste <= x.longueur) return PointVoie(x.rail, x.chemin, x.de + x.sens * reste, x.sens);
      reste -= x.longueur;
      res = PointVoie(x.rail, x.chemin, x.a, x.sens);
    }
    return res;
  }

  /// Les [nombre] prochains ILS devant [p] (celui sur [p] est ignoré).
  List<Rencontre> prochains(PointVoie p, EtatDe etat, {int nombre = 1}) {
    final res = <Rencontre>[];
    final vus = <String>{};
    var cumul = 0.0;
    for (final x in troncons(p, etat)) {
      final ici = _ils[cleChemin(x.rail, x.chemin)];
      if (ici != null) {
        final devant = [
          for (final i in ici)
            if ((i.$2 - x.de) * x.sens >= -0.01 && (x.a - i.$2) * x.sens >= -0.01) i
        ]..sort((a, b) => (a.$2 * x.sens).compareTo(b.$2 * x.sens));
        for (final i in devant) {
          final dist = cumul + (i.$2 - x.de).abs();
          if (dist < 1 || !vus.add(i.$1)) continue;
          res.add(Rencontre(i.$1, dist, PointVoie(x.rail, x.chemin, i.$2, x.sens)));
          if (res.length >= nombre) return res;
        }
      }
      cumul += x.longueur;
      if (cumul > 100000) break;
    }
    return res;
  }

  /// V5.9 : points de voie (rail, chemin, t) qui représentent l'emplacement [e]
  /// (un emplacement sur une jonction est vu depuis les deux rails).
  List<(String, int, double)> ciblesDe(Emplacement e) {
    final cibles = <(String, int, double)>[];
    final r = _rails[e.rail];
    if (r == null) return cibles;
    if (!e.surJonction) {
      cibles.add((e.rail, e.chemin ?? 0, e.t ?? 0));
    } else {
      final autre = topo.partenaire[cleConn(e.rail, e.connecteur!)];
      for (final c in [ConnRef(e.rail, e.connecteur!), if (autre != null) autre]) {
        final d = def(_rails[c.rail]!.defId);
        for (var pi = 0; pi < d.chemins.length; pi++) {
          if (d.chemins[pi].de == c.conn) cibles.add((c.rail, pi, 0));
          if (d.chemins[pi].vers == c.conn) cibles.add((c.rail, pi, d.chemins[pi].geom.length));
        }
      }
    }
    return cibles;
  }

  /// V5.2 : distance (mm) devant [p] jusqu'à l'emplacement [e], ou null.
  double? distanceVers(PointVoie p, Emplacement e, EtatDe etat, {double max = 20000}) {
    final cibles = ciblesDe(e);
    if (cibles.isEmpty) return null;
    var cumul = 0.0;
    for (final x in troncons(p, etat)) {
      for (final c in cibles) {
        if (c.$1 != x.rail || c.$2 != x.chemin) continue;
        if ((c.$3 - x.de) * x.sens >= -0.01 && (x.a - c.$3) * x.sens >= -0.01) return cumul + (c.$3 - x.de).abs();
      }
      cumul += x.longueur;
      if (cumul > max) break;
    }
    return null;
  }

  /// V5.9 : sections (cantons) touchées par le morceau de chemin entre les abscisses [a] et [b].
  Set<String> sectionsDe(String rail, int chemin, double a, double b) {
    final coupes = topo.coupuresParChemin[cleChemin(rail, chemin)] ?? const <double>[];
    final lo = a < b ? a : b, hi = a < b ? b : a;
    final res = <String>{};
    for (var k = 0; k <= coupes.length; k++) {
      final t0 = k == 0 ? -1e9 : coupes[k - 1];
      final t1 = k == coupes.length ? 1e9 : coupes[k];
      if (t1 >= lo && t0 <= hi) {
        final s = topo.sectionParSegment[cleSegment(rail, chemin, k)];
        if (s != null) res.add(s);
      }
    }
    return res;
  }

  /// V5.9 : rails recouverts par la rame dont le nez est en [nez], sur [longueur] mm.
  Set<String> railsOccupes(PointVoie nez, double longueur, EtatDe etat) {
    final res = <String>{nez.rail};
    var reste = longueur;
    for (final x in troncons(nez.demiTour, etat)) {
      res.add(x.rail);
      reste -= x.longueur;
      if (reste <= 0) break;
    }
    return res;
  }

  /// Section (canton) qui porte le point.
  String? section(PointVoie p) {
    final coupes = topo.coupuresParChemin[cleChemin(p.rail, p.chemin)] ?? const <double>[];
    return topo.sectionParSegment[cleSegment(p.rail, p.chemin, coupes.where((x) => x < p.t).length)];
  }

  /// Position et cap (sens de [p]) dans le repère du plan.
  Pose? pose(PointVoie p) {
    final r = _rails[p.rail];
    if (r == null) return null;
    final d = def(r.defId);
    if (p.chemin < 0 || p.chemin >= d.chemins.length) return null;
    final g = d.chemins[p.chemin].geom;
    final w = g.poseAt(p.t.clamp(0.0, g.length).toDouble()).toWorld(r.pose);
    return p.sens > 0 ? w : Pose(w.x, w.y, w.cap + 180);
  }

  /// Ligne de la rame : de l'aimant [nez] (orienté vers l'avant de la loco)
  /// vers l'arrière, sur [longueur] mm.
  List<Offset> corps(PointVoie nez, double longueur, EtatDe etat) {
    final res = <Offset>[];
    var reste = longueur;
    for (final x in troncons(nez.demiTour, etat)) {
      final l = x.longueur < reste ? x.longueur : reste;
      final n = (l / 15).ceil().clamp(1, 60).toInt();
      for (var i = res.isEmpty ? 0 : 1; i <= n; i++) {
        final q = pose(PointVoie(x.rail, x.chemin, x.de + x.sens * l * i / n));
        if (q != null) res.add(q.offset);
      }
      reste -= l;
      if (reste <= 0) break;
    }
    return res;
  }
}
