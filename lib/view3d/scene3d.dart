// Vue 3D : construction du maillage (table, ballast, rails, talus, ponts,
// tunnels, trains) à partir du plan, et peintre Flutter. La projection, le
// découpage et le tri sont dans projection.dart. Aucune bibliothèque externe.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logic/signalisation.dart';
import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import 'modeles3d.dart';
import 'profil.dart';
import 'projection.dart';
import '../logic/parcours.dart';
import '../logic/suivi_trains.dart';
import '../model/trains.dart';

export 'modeles3d.dart';
export 'profil.dart';
export 'projection.dart';

/// Biais de tri (mm) : à profondeur voisine, les flancs sont dessinés avant le
/// ballast, et le ballast avant les rails.
const double _bFlanc = 26, _bBallast = 18, _bTrain = -8;
const double _epaisseurTable = 18;

class Scene3D {
  Scene3D(this.statique, this.detail, this.segCles, this.emprise, this.hMax, this.reperes);
  final Maillage statique;

  /// Détail dessiné seulement de près (traverses) : allège le zoom arrière.
  final Maillage detail;
  final List<String> segCles; // clé de segment pour chaque index de couleur
  final Rect emprise; // plan (mm)
  final double hMax;

  /// Points (x, altitude, y plan) que le cadrage doit montrer.
  final List<List<double>> reperes;
  final Map<String, int> indexSeg = {};

  static const int kRail = 0xFF454545;
  static const int kRailInactif = 0xFF5E5E5E;
  static const int kTable = 0xFFCFC8B8;
  static const int kChant = 0xFF9C9584;
  static const int kTalus = 0xFF8D8678;
  static const int kPont = 0xFF9A9A9A;
  static const int kTunnel = 0x99777777;

  /// [exag] : exagération verticale des altitudes.
  static Scene3D construire(Layout l, DefResolver def, Topologie t, {double exag = 1}) {
    final m = Maillage();
    final det = Maillage();
    final segCles = t.segments.keys.toList();
    final idx = {for (var i = 0; i < segCles.length; i++) segCles[i]: i};
    double x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
    double hMax = 0;
    final reperes = <List<double>>[];
    final profil = ProfilZ(l, def, t);
    final obstacles = _pointsVoie(l, def, profil, exag);

    for (final r in l.rails) {
      final d = def(r.defId);
      final demiVoie = d.voie / 2 + 1.2;
      final ech = d.ballast / kLargeurBallast; // V5.3 : HOe plus étroit
      final pose = r.pose;
      final lames = lamesParChemin(d);
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        final g = ch.geom;
        final len = g.length;
        if (len <= 0) continue;
        double alt(double s) => profil.z(r, pi, s) * exag;
        final penche = [for (var i = 0; i <= 4; i++) (alt(len * i / 4) - alt(0)).abs()].any((v) => v > 0.5);
        final ts = t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
        final actif = cheminsActifs(r, d).contains(pi) || d.etats.isEmpty;
        // Plaque tournante : seul le pont aligné est dessiné.
        if (d.selonEtat && !actif) continue;
        final pont = r.ouvrage == 'pont', tunnel = r.ouvrage == 'tunnel';
        // Lames d'aiguille : leur rail intérieur est remplacé par la lame.
        final cotesLame = lames[pi] ?? const <int>{};
        final ls = cotesLame.isEmpty ? 0.0 : longueurLame(ch);
        // Points de découpe : régulier (droit : long, courbe : fin) + coupures
        // électriques + fin des lames, pour que les couleurs coïncident.
        // Courbes : un segment tous les 4,5° (flèche < 0,4 mm à R 505) ; droites : 40 mm.
        final nU = g.kind == PathKind.droit ? math.max(1, (len / (penche ? 15 : 40)).ceil()) : math.max(2, (g.angle.abs() / 4.5).ceil());
        final brut = <double>[for (var i = 0; i <= nU; i++) len * i / nU];
        for (final tt in ts) {
          if (tt > 1 && tt < len - 1) brut.add(tt);
        }
        if (ls > 1) brut.add(ls);
        brut.sort();
        final bs = <double>[brut.first];
        for (final v in brut.skip(1)) {
          if (v - bs.last > 0.6) {
            bs.add(v);
          } else if (v == len) {
            bs[bs.length - 1] = len;
          }
        }
        final n = bs.length - 1;
        final pg = <List<double>>[], pd = <List<double>>[], bg = <List<double>>[], bd = <List<double>>[];
        final rg = <List<double>>[], rd = <List<double>>[];
        final nls = <Offset>[];
        final zs = <double>[];
        final ctr = <Offset>[];
        final caps = <double>[];
        for (var i = 0; i <= n; i++) {
          final s = bs[i];
          final w = g.poseAt(s).toWorld(pose);
          final nl = w.normaleGauche;
          final z = alt(s);
          zs.add(z);
          ctr.add(w.offset);
          caps.add(w.cap);
          nls.add(nl);
          pg.add([w.x + nl.dx * (15 * ech), z, w.y + nl.dy * (15 * ech)]);
          pd.add([w.x - nl.dx * (15 * ech), z, w.y - nl.dy * (15 * ech)]);
          // Ballast en profil : dessus plat (±11) et épaulements en pente.
          bg.add([w.x + nl.dx * (11 * ech), z + kHBallast, w.y + nl.dy * (11 * ech)]);
          bd.add([w.x - nl.dx * (11 * ech), z + kHBallast, w.y - nl.dy * (11 * ech)]);
          rg.add([w.x + nl.dx * demiVoie, z + kHBallast, w.y + nl.dy * demiVoie]);
          rd.add([w.x - nl.dx * demiVoie, z + kHBallast, w.y - nl.dy * demiVoie]);
          x0 = math.min(x0, w.x);
          y0 = math.min(y0, w.y);
          x1 = math.max(x1, w.x);
          y1 = math.max(y1, w.y);
          hMax = math.max(hMax, z);
          if (i == 0 || i == n || i == n ~/ 2) reperes.add([w.x, z, w.y]);
        }
        final nSeg = ts.length + 1;
        // Même teinte de ballast pour tous les chemins (couleur de section),
        // un peu plus sombre pour une voie non sélectionnée : jamais la
        // couleur du plateau (l'ancien beige se confondait avec lui).
        const cBallast = 0xFFB5AFA3;
        final shB = actif ? 1.0 : 0.9;
        // Là où deux voies se superposent, la voie active passe devant.
        final bB = actif ? _bBallast : _bBallast + 4;
        // Priorité de dessin des rails : chemin actif d'abord, puis par index.
        final prio = (actif ? 0 : 1000) + pi;
        List<int> prioritaires() {
          final res = <int>[];
          if (!d.estAiguillage) return res;
          final act = cheminsActifs(r, d);
          for (var q = 0; q < d.chemins.length; q++) {
            if (q != pi && ((act.contains(q) ? 0 : 1000) + q) < prio) res.add(q);
          }
          return res;
        }

        final avant = prioritaires();
        // Un rail déjà dessiné par un chemin prioritaire (rail commun au
        // départ de l'aiguillage) n'est pas redessiné : pas de doublon
        // superposé, donc pas de scintillement ni de couleurs mêlées.
        bool dejaDessine(double sMilieu, int sg) {
          if (avant.isEmpty) return false;
          final pl = g.poseAt(sMilieu);
          final pt = pl.offset + pl.normaleGauche * (sg * demiVoie);
          for (final q in avant) {
            if ((d.chemins[q].geom.nearest(pt).$1 - demiVoie).abs() < 1.0) return true;
          }
          return false;
        }

        var depuisPilier = 100.0;
        for (var i = 0; i < n; i++) {
          final s = (bs[i] + bs[i + 1]) / 2;
          var k = 0;
          for (final tt in ts) {
            if (s > tt) k++;
          }
          final ks = cleSegment(r.id, pi, math.min(k, nSeg - 1));
          final si = idx[ks] ?? -1;
          m.groupeCourant = si;
          // Ballast : dessus (couleur de section) + épaulements.
          m.quad(bg[i], bd[i], bg[i + 1], bd[i + 1], cBallast, s: si, b0: bB, sh: shB);
          m.quad(pg[i], bg[i], pg[i + 1], bg[i + 1], ombrer(cBallast, 0.82 * shB), b0: bB);
          m.quad(pd[i], bd[i], pd[i + 1], bd[i + 1], ombrer(cBallast, 0.7 * shB), b0: bB);
          // Rails en volume (dessus + flancs), sauf là où une lame les remplace.
          final rc = actif ? kRail : kRailInactif;
          final enLame = bs[i + 1] <= ls + 0.7;
          for (final (sg, f) in [(1, rg), (-1, rd)]) {
            if (enLame && cotesLame.contains(sg)) continue;
            if (dejaDessine((bs[i] + bs[i + 1]) / 2, sg)) continue;
            barre(m, [f[i], f[i + 1]], [nls[i], nls[i + 1]], kDemiRail, kHRail, rc);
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
          } else if (pont || h > 2) {
            // V5.2 : voie en hauteur = tablier mince, jamais de remblai.
            final col = pont ? kPont : kTalus;
            for (final (bord, f) in [(pg, 1.0), (pd, 0.8)]) {
              final z0 = math.max(0.0, zs[i] - 6), z1 = math.max(0.0, zs[i + 1] - 6);
              m.quad([bord[i][0], z0, bord[i][2]], [bord[i + 1][0], z1, bord[i + 1][2]],
                  [bord[i][0], zs[i], bord[i][2]], [bord[i + 1][0], zs[i + 1], bord[i + 1][2]], ombrer(col, f),
                  b0: _bFlanc);
            }
            // Pilier tous les 150 mm environ, là où aucune voie ne passe dessous.
            depuisPilier += bs[i + 1] - bs[i];
            if (depuisPilier >= 150 && zs[i] > 14 && piliersLibres(obstacles, ctr[i], zs[i])) {
              depuisPilier = 0;
              final nl = Offset(math.sin(caps[i] * kDegToRad), -math.cos(caps[i] * kDegToRad));
              m.boite(ctr[i].dx + nl.dx * 7, ctr[i].dy + nl.dy * 7, 0, caps[i], 6, 4, zs[i] - 6, ombrer(col, 0.85),
                  b0: _bFlanc + 2);
              m.boite(ctr[i].dx - nl.dx * 7, ctr[i].dy - nl.dy * 7, 0, caps[i], 6, 4, zs[i] - 6, ombrer(col, 0.85),
                  b0: _bFlanc + 2);
            }
          }
        }
        // Traverses (détail de près) ; poutres du pont de la plaque.
        m.groupeCourant = det.groupeCourant = idx[cleSegment(r.id, pi, 0)] ?? -1;
        traverses(det, ch, pose, alt, d.estAiguillage ? d.chemins.sublist(0, pi) : const []);
        if (d.selonEtat) detailPont(m, l, r, d, ch, exag);
      }
      m.groupeCourant = idx[cleSegment(r.id, d.selonEtat ? cheminsActifs(r, d).firstOrNull ?? 0 : 0, 0)] ?? -1;
      if (d.estAiguillage) detailAiguillage(m, l, r, d, exag, profil);
      if (d.plaque != null) detailPlaque(m, l, r, d, exag);
      m.groupeCourant = det.groupeCourant = -1;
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
    final sc = Scene3D(m, det, segCles, Rect.fromLTRB(x0, y0, x1, y1), hMax, reperes);
    for (var i = 0; i < segCles.length; i++) {
      sc.indexSeg[segCles[i]] = i;
    }
    return sc;
  }
}

/// Points (plan, altitude) de toutes les voies, pour placer les piliers.
List<(Offset, double)> _pointsVoie(Layout l, DefResolver def, ProfilZ profil, double exag) => [
      for (final r in l.rails)
        for (var pi = 0; pi < def(r.defId).chemins.length; pi++)
          for (var s = 0.0, len = def(r.defId).chemins[pi].geom.length; s <= len && len > 0; s += 12)
            (def(r.defId).chemins[pi].geom.poseAt(s).toWorld(r.pose).offset, profil.z(r, pi, s) * exag)
    ];

/// Vrai si aucune voie ne passe sous le point [p] situé à l'altitude [z].
bool piliersLibres(List<(Offset, double)> voies, Offset p, double z) =>
    !voies.any((v) => v.$2 < z - 12 && (v.$1 - p).distance < 27);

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

/// Ligne (section alimentée) la plus proche d'un point de l'écran, en 3D.
String? ligneSousEcran(
    Layout l, DefResolver def, Topologie t, Camera3D cam, Size taille, Offset ecran,
    {double exag = 1, double rayonPx = 30}) {
  final rails = {for (final r in l.rails) r.id: r};
  String? best;
  var bestD = rayonPx;
  for (final s in t.segments.values) {
    final sid = t.sectionParSegment[s.cle];
    final r = rails[s.rail];
    if (r == null || sid == null || !t.sectionsAlimentees.contains(sid)) continue;
    final ch = def(r.defId).chemins[s.chemin];
    final len = ch.geom.length;
    if (len <= 0) continue;
    final zde = altitudeConnecteur(l, r, ch.de);
    final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
    Offset? avant;
    for (var i = 0; i <= 8; i++) {
      final u = s.t0 + (s.t1 - s.t0) * i / 8;
      final w = ch.geom.poseAt(u).toWorld(r.pose);
      final e = cam.projeter(w.x, (zde + (zvers - zde) * u / len) * exag, w.y, taille);
      if (e != null && avant != null) {
        // Distance du point au petit segment projeté.
        final v = e - avant;
        final n = v.distanceSquared;
        final k = n == 0 ? 0.0 : (((ecran - avant).dx * v.dx + (ecran - avant).dy * v.dy) / n).clamp(0.0, 1.0);
        final dist = (ecran - (avant + v * k.toDouble())).distance;
        if (dist < bestD) {
          bestD = dist;
          best = sid;
        }
      }
      avant = e;
    }
  }
  return best;
}

/// Trains (maillage dynamique léger). Avec [voie], chaque rame suit la voie
/// derrière l'aimant (avant de la loco) : locomotive et wagons découpés en
/// petits tronçons, qui épousent les courbes et les pentes.
Maillage construireTrains(Layout l, DefResolver def, double exag,
    {List<TrainSimple>? trains,
    PlanVoie? voie,
    EtatDe? etat,
    ProfilZ? profil,
    Set<String> fermes = const {},
    Map<String, CouleurFeu> couleursFeux = const {}}) {
  final m = Maillage();
  _passages3d(m, l, def, exag, profil, fermes);
  _feux3d(m, l, def, exag, profil, couleursFeux);
  final rails = {for (final r in l.rails) r.id: r};
  for (final tr in trains ?? l.trains) {
    if (tr.position == null || voie == null || etat == null) continue;
    final pts = pointsRame(l, rails, def, voie, etat, tr, exag, profil);
    if (pts.length < 2) continue;
    _rame(m, pts, tr);
  }
  return m;
}

/// Points [x, altitude, y] de la voie occupée, de l'avant vers l'arrière.
List<List<double>> pointsRame(Layout l, Map<String, RailInstance> rails, DefResolver def, PlanVoie voie,
    EtatDe etat, TrainSimple tr, double exag, ProfilZ? profil) {
  final res = <List<double>>[];
  final nez = SuiviTrains.nez(tr);
  if (nez == null) return res;
  var reste = tr.longueurMm.clamp(40, 2000).toDouble();
  for (final x in voie.troncons(nez.demiTour, etat)) {
    final r = rails[x.rail];
    if (r == null) break;
    final ch = def(r.defId).chemins[x.chemin];
    final len = ch.geom.length;
    final lg = math.min(x.longueur, reste);
    final n = math.max(1, (lg / 10).ceil());
    for (var i = res.isEmpty ? 0 : 1; i <= n; i++) {
      final s = (x.de + x.sens * lg * i / n).clamp(0, len).toDouble();
      final w = ch.geom.poseAt(s).toWorld(r.pose);
      final zde = altitudeConnecteur(l, r, ch.de);
      final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
      final z = (profil?.z(r, x.chemin, s) ?? zde + (zvers - zde) * (len <= 0 ? 0 : s / len)) * exag;
      res.add([w.x, z, w.y]);
    }
    reste -= lg;
    if (reste <= 0.01) break;
  }
  return res;
}
/// Découpe la rame en véhicules d'environ 110 mm, séparés par un attelage.
void _rame(Maillage m, List<List<double>> pts, TrainSimple tr) {
  final cumul = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    final dx = pts[i][0] - pts[i - 1][0], dy = pts[i][2] - pts[i - 1][2];
    cumul.add(cumul.last + math.sqrt(dx * dx + dy * dy));
  }
  final total = cumul.last;
  if (total < 1) return;
  List<double> en(double d) {
    var i = 1;
    while (i < cumul.length - 1 && cumul[i] < d) {
      i++;
    }
    final l = cumul[i] - cumul[i - 1];
    final k = l <= 0 ? 0.0 : ((d - cumul[i - 1]) / l).clamp(0.0, 1.0).toDouble();
    return [for (var j = 0; j < 3; j++) pts[i - 1][j] + (pts[i][j] - pts[i - 1][j]) * k];
  }

  const jeu = 5.0;
  final nb = math.max(1, (total / 110).round());
  final long = (total - jeu * (nb - 1)) / nb;
  final demi = tr.estHoe ? 8.0 : 12.0, haut = tr.estHoe ? 22.0 : 30.0;
  for (var v = 0; v < nb; v++) {
    final debut = v * (long + jeu);
    final n = math.max(1, (long / 12).ceil());
    final axe = [for (var i = 0; i <= n; i++) en(debut + long * i / n)];
    _volume(m, axe, demi, 6, haut, v == 0 ? tr.couleur : ombrer(tr.couleur, 0.82));
    // Phare blanc à l'avant de la locomotive.
    if (v == 0) _volume(m, [en(0), en(math.min(6, long))], demi * 0.45, haut, haut + 3, 0xFFF5F5F5);
  }
}

/// Prisme le long de [axe], de la hauteur [bas] à [haut] au-dessus de la voie.
void _volume(Maillage m, List<List<double>> axe, double demi, double bas, double haut, int col) {
  List<double> cote(int i, double signe, double h) {
    final a = axe[math.max(0, i - 1)], b = axe[math.min(axe.length - 1, i + 1)];
    final dx = b[0] - a[0], dy = b[2] - a[2];
    final n = math.sqrt(dx * dx + dy * dy);
    final k = n == 0 ? 0.0 : signe * demi / n;
    return [axe[i][0] - dy * k, axe[i][1] + h, axe[i][2] + dx * k];
  }

  for (var i = 0; i + 1 < axe.length; i++) {
    m.quad(cote(i, 1, haut), cote(i + 1, 1, haut), cote(i, -1, haut), cote(i + 1, -1, haut), col, b0: _bTrain);
    for (final s in const [1.0, -1.0]) {
      m.quad(cote(i, s, bas), cote(i + 1, s, bas), cote(i, s, haut), cote(i + 1, s, haut), ombrer(col, 0.72),
          b0: _bTrain + kBiaisFlanc);
    }
  }
  for (final i in [0, axe.length - 1]) {
    m.quad(cote(i, 1, bas), cote(i, -1, bas), cote(i, 1, haut), cote(i, -1, haut), ombrer(col, 0.6),
        b0: _bTrain + kBiaisFlanc);
  }
}

/// Feux à trois lampes (rouge en haut) sur mât, à côté de la voie.
void _feux3d(Maillage m, Layout l, DefResolver def, double exag, ProfilZ? profil, Map<String, CouleurFeu> couleurs) {
  const teintes = [0xFFE53935, 0xFFFFA000, 0xFF43A047];
  for (final f in l.automatismes.feux) {
    final r = l.rails.where((r) => r.id == f.pos.rail).firstOrNull;
    if (r == null) continue;
    final d = def(r.defId);
    final i = f.pos.chemin ?? 0;
    if (i < 0 || i >= d.chemins.length) continue;
    final ch = d.chemins[i];
    final s = (f.pos.t ?? (f.pos.connecteur == ch.de ? 0.0 : ch.geom.length)).clamp(0, ch.geom.length).toDouble();
    final w = ch.geom.poseAt(s).toWorld(r.pose);
    final z = (profil?.z(r, i, s) ?? altitudeConnecteur(l, r, ch.de)) * exag;
    final ecart = f.aGauche ? 34.0 : -34.0;
    final x = w.x + w.normaleGauche.dx * ecart, y = w.y + w.normaleGauche.dy * ecart;
    m.boite(x, y, z, w.cap, 3, 3, 44, 0xFF5F6368, b0: _bTrain);
    m.boite(x, y, z + 44, w.cap, 8, 8, 30, 0xFF1F2428, b0: _bTrain);
    final actif = couleurs[f.id]?.index;
    for (var k = 0; k < 3; k++) {
      final col = actif == k ? teintes[k] : ombrer(teintes[k], 0.3);
      m.boite(x, y, z + 66 - k * 9.5, w.cap, 10, 10, 6, col, b0: _bTrain - 2);
    }
  }
}

/// V5.4 : barrières des passages à niveau (levées ou baissées).
void _passages3d(Maillage m, Layout l, DefResolver def, double exag, ProfilZ? profil, Set<String> fermes) {
  for (final x in l.automatismes.passages) {
    final r = l.rails.where((r) => r.id == x.pos.rail).firstOrNull;
    if (r == null) continue;
    final d = def(r.defId);
    final i = x.pos.chemin ?? 0;
    if (i < 0 || i >= d.chemins.length) continue;
    final ch = d.chemins[i];
    final s = (x.pos.t ?? (x.pos.connecteur == ch.de ? 0.0 : ch.geom.length)).clamp(0, ch.geom.length).toDouble();
    final w = ch.geom.poseAt(s).toWorld(r.pose);
    final z = (profil?.z(r, i, s) ?? altitudeConnecteur(l, r, ch.de)) * exag;
    final cap = w.cap * kDegToRad, k = d.ballast / kLargeurBallast;
    final tx = math.cos(cap), ty = math.sin(cap);
    final ferme = fermes.contains(x.id);
    for (final cote in const [1.0, -1.0]) {
      final bx = w.x - ty * 27 * k * cote - tx * 18 * k * cote;
      final by = w.y + tx * 27 * k * cote - ty * 18 * k * cote;
      m.boite(bx, by, z, w.cap, 4 * k, 4 * k, 20 * k, ferme ? 0xFFE53935 : 0xFF37474F, b0: _bTrain);
      if (ferme) {
        m.boite(bx + tx * 18 * k * cote, by + ty * 18 * k * cote, z + 16 * k, w.cap, 36 * k, 2.5 * k, 3 * k,
            0xFFF5F5F5, b0: _bTrain);
      } else {
        m.boite(bx, by, z + 18 * k, w.cap, 2.5 * k, 2.5 * k, 34 * k, 0xFFF5F5F5, b0: _bTrain);
      }
    }
  }
}

/// Au-delà, le détail fin est omis pendant que la caméra bouge.
const int kSeuilAllege = 6000;

/// Projection du décor mémorisée : tant que la caméra, la taille et les
/// couleurs ne changent pas (trains qui roulent), seuls les trains sont
/// recalculés.
class CacheProjection {
  Scene3D? _scene;
  List<num> _cle = const [];
  Projection? _decor;

  Projection decor(Scene3D scene, Camera3D cam, Size size, Int32List segCol, List<bool>? estompes, bool allege) {
    final cle = <num>[
      cam.yaw, cam.pitch, cam.dist, cam.tx, cam.ty, cam.tz, size.width, size.height, allege ? 1 : 0,
      ...segCol,
      if (estompes != null) for (final e in estompes) e ? 1 : 0,
    ];
    final d = _decor;
    if (d != null && identical(scene, _scene) && listEquals(cle, _cle)) return d;
    _scene = scene;
    _cle = cle;
    return _decor = projeterMaillages(
        [scene.statique, if (cam.dist < kDistDetail && !allege) scene.detail],
        cam, size, segCol, estompes, 0xFFCFC8B8, allege);
  }
}

class Peintre3D extends CustomPainter {
  Peintre3D({
    required this.scene,
    required this.cam,
    required this.couleurSegment,
    required this.fond,
    this.trains,
    this.estompe,
    this.cache,
    this.enMouvement = false,
  });

  final CacheProjection? cache;

  /// Caméra en mouvement : détail fin omis sur les grands plans.
  final bool enMouvement;

  /// Vrai pour les segments à estomper (null : aucune ligne mise en avant).
  final bool Function(String segKey)? estompe;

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
    final e = estompe;
    final allege = enMouvement && scene.statique.nbTriangles > kSeuilAllege;
    var pr = (cache ?? CacheProjection())
        .decor(scene, cam, size, segCol, e == null ? null : [for (final k in scene.segCles) e(k)], allege);
    if (t != null) pr = fusionner(pr, projeterMaillages([t], cam, size));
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
