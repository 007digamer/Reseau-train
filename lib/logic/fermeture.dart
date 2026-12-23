// V6.3 : « fermer les boucles ». L'erreur accumulée est répartie sur tous les
// rails (moindres carrés) : chaque rail bouge et pivote un peu, pour que les
// extrémités se rejoignent réellement.
import 'dart:math' as math;
import 'dart:typed_data';

import '../model/geometry.dart';
import '../model/layout.dart';
import 'topology.dart';

/// Écart et angle maximaux de deux extrémités libres qu'on accepte de joindre.
const double kFermetureEcart = 30, kFermetureAngle = 8;

/// Bras de levier (mm) qui convertit un angle (radians) en millimètres.
const double _bras = 100;

/// Rappel vers la position actuelle (faible devant les raccords, poids 1).
const double _rappel = 1e-4;

class Fermeture {
  /// Nouvelles poses (rail -> pose) ; vide si rien à faire ou en cas d'échec.
  final Map<String, Pose> poses;
  /// Extrémités libres nouvellement jointes.
  final int ajoutes;
  /// Plus grand écart restant (mm) et plus grand déplacement d'un rail (mm).
  final double ecartMax, deplacementMax;
  final bool possible;
  const Fermeture(this.poses, this.ajoutes, this.ecartMax, this.deplacementMax, this.possible);
}

class _Bout {
  final RailInstance r;
  final int conn;
  final Pose local;
  _Bout(this.r, this.conn, this.local);
  String get cle => cleConn(r.id, conn);
  Pose get monde => local.toWorld(r.pose);
}

Fermeture fermerBoucles(Layout layout, DefResolver def) {
  const rien = Fermeture({}, 0, 0, 0, true);
  final topo = calculerTopologie(layout, def);
  final bouts = <String, _Bout>{
    for (final r in layout.rails)
      for (final c in def(r.defId).connecteurs)
        cleConn(r.id, c.id): _Bout(r, c.id, c.pose),
  };
  final liens = <(_Bout, _Bout)>[
    for (final j in topo.jonctions) (bouts[j.a.cle]!, bouts[j.b.cle]!),
  ];

  // Extrémités libres proches, les plus proches d'abord.
  final libres = [
    for (final b in bouts.values)
      if (topo.partenaire[b.cle] == null) b
  ];
  final candidats = <(double, _Bout, _Bout)>[];
  for (var i = 0; i < libres.length; i++) {
    for (var j = i + 1; j < libres.length; j++) {
      final a = libres[i], b = libres[j];
      if (a.r.id == b.r.id || a.r.niveau != b.r.niveau) continue;
      if (def(a.r.defId).ecartement != def(b.r.defId).ecartement) continue;
      final pa = a.monde, pb = b.monde;
      final e = (pa.offset - pb.offset).distance;
      if (e > kFermetureEcart) continue;
      if (diffDeg(pa.cap, pb.cap + 180).abs() > kFermetureAngle) continue;
      candidats.add((e, a, b));
    }
  }
  candidats.sort((u, v) => u.$1.compareTo(v.$1));
  final pris = <String>{};
  var ajoutes = 0;
  for (final (_, a, b) in candidats) {
    if (pris.contains(a.cle) || pris.contains(b.cle)) continue;
    pris.addAll([a.cle, b.cle]);
    liens.add((a, b));
    ajoutes++;
  }
  if (ajoutes == 0 && !topo.jonctions.any((j) => j.ecart > 0.05)) return rien;

  // Seuls les groupes de rails contenant un écart sont touchés.
  final voisins = <String, List<String>>{};
  for (final (a, b) in liens) {
    voisins.putIfAbsent(a.r.id, () => []).add(b.r.id);
    voisins.putIfAbsent(b.r.id, () => []).add(a.r.id);
  }
  final pile = [
    for (final (a, b) in liens)
      if ((a.monde.offset - b.monde.offset).distance > 0.05) a.r.id
  ];
  final actifs = <String>{...pile};
  while (pile.isNotEmpty) {
    for (final v in voisins[pile.removeLast()] ?? const <String>[]) {
      if (actifs.add(v)) pile.add(v);
    }
  }
  if (actifs.isEmpty) return rien;
  final rails = [for (final r in layout.rails) if (actifs.contains(r.id)) r];
  final rang = {for (var i = 0; i < rails.length; i++) rails[i].id: i};
  final utiles = [for (final l in liens) if (actifs.contains(l.$1.r.id)) l];

  // Inconnues par rail : x, y, cap (en radians × bras).
  final n = rails.length * 3;
  final etat = Float64List(n);
  for (var i = 0; i < rails.length; i++) {
    etat[3 * i] = rails[i].x;
    etat[3 * i + 1] = rails[i].y;
    etat[3 * i + 2] = rails[i].cap * math.pi / 180 * _bras;
  }
  final depart = Float64List.fromList(etat);
  Pose pose(int i) =>
      Pose(etat[3 * i], etat[3 * i + 1], normDeg(etat[3 * i + 2] / _bras * 180 / math.pi));

  // Gauss-Newton.
  for (var it = 0; it < 12; it++) {
    final h = List.generate(n, (_) => Float64List(n));
    final g = Float64List(n);
    for (var i = 0; i < n; i++) {
      h[i][i] = _rappel;
      g[i] = _rappel * (etat[i] - depart[i]);
    }
    for (final (a, b) in utiles) {
      final ia = rang[a.r.id]!, ib = rang[b.r.id]!;
      final pa = a.local.toWorld(pose(ia)), pb = b.local.toWorld(pose(ib));
      // Dérivées de la position d'un bout par rapport au cap du rail.
      final da = (pa.offset - pose(ia).offset) / _bras;
      final db = (pb.offset - pose(ib).offset) / _bras;
      void residu(double r, Map<int, double> jac) {
        jac.forEach((i, vi) {
          g[i] += vi * r;
          jac.forEach((k, vk) => h[i][k] += vi * vk);
        });
      }

      residu(pa.x - pb.x, {3 * ia: 1, 3 * ia + 2: -da.dy, 3 * ib: -1, 3 * ib + 2: db.dy});
      residu(pa.y - pb.y, {3 * ia + 1: 1, 3 * ia + 2: da.dx, 3 * ib + 1: -1, 3 * ib + 2: -db.dx});
      residu(diffDeg(pa.cap, pb.cap + 180) * math.pi / 180 * _bras,
          {3 * ia + 2: 1, 3 * ib + 2: -1});
    }
    final d = _cholesky(h, g);
    for (var i = 0; i < n; i++) {
      etat[i] -= d[i];
    }
  }

  var ecartMax = 0.0, angleMax = 0.0, depMax = 0.0;
  for (final (a, b) in utiles) {
    final pa = a.local.toWorld(pose(rang[a.r.id]!));
    final pb = b.local.toWorld(pose(rang[b.r.id]!));
    ecartMax = math.max(ecartMax, (pa.offset - pb.offset).distance);
    angleMax = math.max(angleMax, diffDeg(pa.cap, pb.cap + 180).abs());
  }
  for (var i = 0; i < rails.length; i++) {
    depMax = math.max(depMax, (pose(i).offset - rails[i].pose.offset).distance);
  }
  // Échec : les raccords resteraient visiblement ouverts.
  if (ecartMax > kJeuMin || angleMax > 3) {
    return Fermeture(const {}, 0, ecartMax, depMax, false);
  }
  return Fermeture({for (var i = 0; i < rails.length; i++) rails[i].id: pose(i)},
      ajoutes, ecartMax, depMax, true);
}

/// Résout h·x = g (h symétrique définie positive, modifiée sur place).
Float64List _cholesky(List<Float64List> h, Float64List g) {
  final n = g.length;
  for (var j = 0; j < n; j++) {
    final lj = h[j];
    var s = lj[j];
    for (var k = 0; k < j; k++) {
      s -= lj[k] * lj[k];
    }
    lj[j] = math.sqrt(s);
    for (var i = j + 1; i < n; i++) {
      final li = h[i];
      var t = li[j];
      for (var k = 0; k < j; k++) {
        t -= li[k] * lj[k];
      }
      li[j] = t / lj[j];
    }
  }
  final x = Float64List.fromList(g);
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < i; k++) {
      x[i] -= h[i][k] * x[k];
    }
    x[i] /= h[i][i];
  }
  for (var i = n - 1; i >= 0; i--) {
    for (var k = i + 1; k < n; k++) {
      x[i] -= h[k][i] * x[k];
    }
    x[i] /= h[i][i];
  }
  return x;
}
