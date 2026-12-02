// Rendu 2D du plan (vue du dessus). Les tracés de chaque type de rail sont
// mis en cache dans son repère local puis placés par translation/rotation.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import '../theme/theme.dart';
import 'editor_controller.dart';

class _DefPaths {
  final List<Path> centres = [];
  final List<Path> rails = [];
  final List<Path> bords = [];
  final Path traverses = Path();
}

final Expando<_DefPaths> _cache = Expando<_DefPaths>();

Path _polyligne(List<Offset> pts) {
  final p = Path();
  if (pts.isEmpty) return p;
  p.moveTo(pts.first.dx, pts.first.dy);
  for (var i = 1; i < pts.length; i++) {
    p.lineTo(pts[i].dx, pts[i].dy);
  }
  return p;
}

List<Offset> _decale(List<Pose> poses, double d) =>
    [for (final s in poses) s.offset + s.normaleGauche * d];

_DefPaths cheminsDe(TrackDef d) {
  final c = _cache[d];
  if (c != null) return c;
  final r = _DefPaths();
  for (final ch in d.chemins) {
    final g = ch.geom;
    final poses = g.samplePoses(0, g.length);
    r.centres.add(_polyligne([for (final s in poses) s.offset]));
    final rails = Path()
      ..addPath(_polyligne(_decale(poses, kEcartement / 2)), Offset.zero)
      ..addPath(_polyligne(_decale(poses, -kEcartement / 2)), Offset.zero);
    r.rails.add(rails);
    final bords = Path()
      ..addPath(_polyligne(_decale(poses, kLargeurBallast / 2 + 3)), Offset.zero)
      ..addPath(_polyligne(_decale(poses, -kLargeurBallast / 2 - 3)), Offset.zero);
    r.bords.add(bords);
    final n = (g.length / 11).floor();
    for (var i = 0; i <= n; i++) {
      final s = g.poseAt(math.min(g.length, i * 11.0 + 3));
      final a = s.offset + s.normaleGauche * 13;
      final b = s.offset - s.normaleGauche * 13;
      r.traverses
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    if (ch.vers < 0) {
      // butoir : barre en bout de voie
      final e = g.end;
      final a = e.offset + e.normaleGauche * 16;
      final b = e.offset - e.normaleGauche * 16;
      r.traverses
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
  }
  _cache[d] = r;
  return r;
}

Color _dim(Color col, bool dim) => dim ? col.withAlpha((col.a * 255 * 0.3).round()) : col;

Color _avecAlpha(Color c, int alpha) => c.withAlpha(alpha);

const Color _kPlus = Color(0xFFD93A2B);
const Color _kMoins = Color(0xFF2B6FD9);

class LayoutPainter extends CustomPainter {
  LayoutPainter(this.c, {this.lectureSeule = false}) : super(repaint: c);
  final EditorController c;

  /// Vue de la simulation : pas de sélection, de poignée ni d'extrémités.
  final bool lectureSeule;

  Pal get p => c.pal;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = p.canvas);
    final px = 1 / c.scale; // 1 pixel écran en mm
    final vue = Rect.fromPoints(
        c.versMonde(Offset.zero), c.versMonde(Offset(size.width, size.height)));

    canvas.save();
    canvas.translate(c.pan.dx, c.pan.dy);
    canvas.scale(c.scale);

    _grille(canvas, vue, px);
    _support(canvas, px);

    final rails = List<RailInstance>.of(c.layout.rails)
      ..sort((a, b) => c.niveauDe(a.niveau).altitude.compareTo(c.niveauDe(b.niveau).altitude));
    final details = c.scale >= 0.6;
    for (final r in rails) {
      _rail(canvas, r, px, details);
    }
    if (!lectureSeule) _connecteursLibres(canvas, px);
    _marqueurs(canvas, px);
    if (c.snapIndicateur != null && !lectureSeule) {
      canvas.drawCircle(
          c.snapIndicateur!,
          12 * px,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * px
            ..color = p.snap);
    }
    canvas.restore();

    _etiquettesAlim(canvas);
    if (!lectureSeule) {
      _poignee(canvas);
      _rectangle(canvas);
    }
  }

  void _rectangle(Canvas canvas) {
    final r = c.rectSelection;
    if (r == null) return;
    canvas.drawRect(r, Paint()..color = p.accent.withAlpha(0x14));
    canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = p.accent.withAlpha(0xC0));
  }

  void _grille(Canvas canvas, Rect vue, double px) {
    void lignes(double pas, Color col) {
      final p = Paint()
        ..color = col
        ..strokeWidth = px;
      final x0 = (vue.left / pas).floor() * pas;
      final y0 = (vue.top / pas).floor() * pas;
      for (var x = x0; x <= vue.right; x += pas) {
        canvas.drawLine(Offset(x, vue.top), Offset(x, vue.bottom), p);
      }
      for (var y = y0; y <= vue.bottom; y += pas) {
        canvas.drawLine(Offset(vue.left, y), Offset(vue.right, y), p);
      }
    }

    if (10 * c.scale >= 6) lignes(10, p.grille1);
    if (50 * c.scale >= 6) {
      lignes(50, p.grille2);
    } else {
      lignes(500, p.grille2);
    }
    if (500 * c.scale >= 40) lignes(500, p.grille3);
  }

  void _support(Canvas canvas, double px) {
    final fond = Paint()..color = p.supportFond;
    final bord = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * px
      ..color = c.layout.supportAVerifier ? p.supportAVerifier : p.supportBord;
    for (final s in c.layout.support) {
      final r = Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur);
      canvas.drawRect(r, fond);
      canvas.drawRect(r, bord);
    }
  }

  void _rail(Canvas canvas, RailInstance r, double px, bool details) {
    final d = c.def(r.defId);
    final dp = cheminsDe(d);
    final dim = !c.estActif(r);
    final actifs = cheminsActifs(r, d);
    final plaque = d.plaque;
    // Plaque tournante : seul le pont aligné est dessiné.
    bool visible(int pi) => plaque == null || actifs.contains(pi);

    canvas.save();
    canvas.translate(r.x, r.y);
    canvas.rotate(r.cap * kDegToRad);

    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round;

    if (plaque != null) {
      canvas.drawCircle(plaque.centre, plaque.rayonFosse,
          Paint()..color = _dim(p.fosse, dim));
      canvas.drawCircle(
          plaque.centre,
          plaque.rayonFosse,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.5, 1.2 * px)
            ..color = _dim(p.bordureForte, dim));
      final amorce = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, 1.2 * px)
        ..color = _dim(p.railInactif, dim);
      for (final cn in d.connecteurs) {
        final n = cn.pose.normaleGauche;
        final o = cn.pose.offset;
        canvas.drawLine(o + n * (kEcartement / 2), o - n * (kEcartement / 2), amorce);
      }
    }

    if (!lectureSeule && c.selection.contains(r.id)) {
      trait
        ..strokeWidth = kLargeurBallast + 10 * px
        ..color = p.selection;
      for (var pi = 0; pi < dp.centres.length; pi++) {
        if (visible(pi)) canvas.drawPath(dp.centres[pi], trait);
      }
      if (plaque != null) {
        canvas.drawCircle(
            plaque.centre,
            plaque.rayonFosse + 4 * px,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 6 * px
              ..color = p.selection);
      }
    }

    // Ballast coloré par section.
    trait.strokeWidth = kLargeurBallast;
    final alphaBallast = dim ? 0x40 : (r.ouvrage == 'tunnel' ? 0x70 : 0xC8);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      if (!visible(pi)) continue;
      final ts = c.topo.coupuresParChemin[cleChemin(r.id, pi)];
      if (ts == null || ts.isEmpty) {
        final col = c.couleurSection(c.topo.sectionParSegment[cleSegment(r.id, pi, 0)]);
        trait.color = _avecAlpha(col, alphaBallast);
        canvas.drawPath(dp.centres[pi], trait);
      } else {
        final g = d.chemins[pi].geom;
        final bornes = <double>[0, ...ts, g.length];
        for (var k = 0; k < bornes.length - 1; k++) {
          final col = c.couleurSection(c.topo.sectionParSegment[cleSegment(r.id, pi, k)]);
          trait.color = _avecAlpha(col, alphaBallast);
          final poses = g.samplePoses(bornes[k], bornes[k + 1]);
          canvas.drawPath(_polyligne([for (final s in poses) s.offset]), trait);
        }
      }
    }

    // Pont / tunnel.
    if (r.ouvrage != 'aucun') {
      final pp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 1.6 * px)
        ..color = _dim(r.ouvrage == 'pont' ? p.pont : p.tunnel, dim);
      for (var pi = 0; pi < dp.bords.length; pi++) {
        if (visible(pi)) canvas.drawPath(dp.bords[pi], pp);
      }
    }

    if (details && plaque == null) {
      canvas.drawPath(
          dp.traverses,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = _dim(p.traverse, dim));
    }

    final pRail = Paint()..style = PaintingStyle.stroke;
    for (var pi = 0; pi < d.chemins.length; pi++) {
      if (!visible(pi)) continue;
      final actif = actifs.contains(pi);
      pRail
        ..color = _dim(actif ? p.rail : p.railInactif, dim)
        ..strokeWidth = details ? math.max(1.4, 1.1 * px) : math.max(2.6, 1.4 * px);
      canvas.drawPath(details ? dp.rails[pi] : dp.centres[pi], pRail);
    }

    if (c.afficherCourant && !dim) _courant(canvas, r, d, px, visible);

    // Rail de détection / contact : petit losange au milieu.
    if (d.capteur != null && d.chemins.isNotEmpty) {
      final g = d.chemins.first.geom;
      final m = g.poseAt(g.length / 2).offset;
      final t = math.max(5.0, 4 * px);
      final losange = Path()
        ..moveTo(m.dx, m.dy - t)
        ..lineTo(m.dx + t, m.dy)
        ..lineTo(m.dx, m.dy + t)
        ..lineTo(m.dx - t, m.dy)
        ..close();
      canvas.drawPath(losange, Paint()..color = _dim(p.accent, dim));
    }
    canvas.restore();
  }

  /// V2 : file + (rouge) et file − (bleue) des segments alimentés ; derrière
  /// une coupure simple, seule la file commune est colorée (l'autre reste
  /// neutre tant qu'aucune alimentation ne la touche).
  void _courant(Canvas canvas, RailInstance r, TrackDef d, double px, bool Function(int) visible) {
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = math.max(1.9, 1.5 * px);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      if (!visible(pi)) continue;
      final g = d.chemins[pi].geom;
      final ts = c.topo.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
      final bornes = <double>[0, ...ts, g.length];
      for (var k = 0; k < bornes.length - 1; k++) {
        final ks = cleSegment(r.id, pi, k);
        final gs = c.courant.gauche[ks], ds = c.courant.droite[ks];
        if (gs == null && ds == null) continue;
        final poses = g.samplePoses(bornes[k], bornes[k + 1]);
        void file(bool gauche, bool plus) {
          trait.color = plus ? _kPlus : _kMoins;
          canvas.drawPath(
              _polyligne(_decale(poses, gauche ? kEcartement / 2 : -kEcartement / 2)), trait);
        }

        if (gs != null) file(true, gs);
        if (ds != null) file(false, ds);
      }
    }
  }

  void _connecteursLibres(Canvas canvas, double px) {
    final pt = Paint()..color = p.extremiteLibre;
    final rayon = math.max(3.5, 4 * px);
    for (final r in c.layout.rails) {
      if (!c.estActif(r)) continue;
      final d = c.def(r.defId);
      // Plaque : les voies non raccordées sont normales, on ne les signale pas.
      if (d.estPlaque) continue;
      for (final cn in d.connecteurs) {
        if (c.topo.partenaire[cleConn(r.id, cn.id)] != null) continue;
        canvas.drawCircle(cn.pose.toWorld(r.pose).offset, rayon, pt);
      }
    }
  }

  void _marqueurs(Canvas canvas, double px) {
    for (final cp in c.layout.coupures) {
      final pose = c.poseEmplacement(cp.pos);
      if (pose == null) continue;
      final n = pose.normaleGauche;
      final a = pose.offset + n * 24, b = pose.offset - n * 24;
      if (c.marqueurSelectionne == cp.id && !lectureSeule) {
        canvas.drawLine(a, b, Paint()
          ..strokeWidth = math.max(9.0, 9 * px)
          ..strokeCap = StrokeCap.round
          ..color = p.selection);
      }
      canvas.drawLine(a, b, Paint()
        ..strokeWidth = math.max(4.0, 4 * px)
        ..strokeCap = StrokeCap.round
        ..color = cp.type == 'double' ? p.coupureDouble : p.coupureSimple);
    }
    for (final al in c.layout.alimentations) {
      final pose = c.poseEmplacement(al.pos);
      if (pose == null) continue;
      final rayon = math.max(10.0, 11 * px);
      final o = pose.offset;
      if (c.marqueurSelectionne == al.id && !lectureSeule) {
        canvas.drawCircle(o, rayon + 4 * px, Paint()..color = p.selection);
      }
      canvas.drawCircle(o, rayon, Paint()..color = p.alim);
      final z = Path()
        ..moveTo(o.dx + rayon * 0.15, o.dy - rayon * 0.7)
        ..lineTo(o.dx - rayon * 0.35, o.dy + rayon * 0.1)
        ..lineTo(o.dx + rayon * 0.05, o.dy + rayon * 0.1)
        ..lineTo(o.dx - rayon * 0.15, o.dy + rayon * 0.7)
        ..lineTo(o.dx + rayon * 0.35, o.dy - rayon * 0.1)
        ..lineTo(o.dx - rayon * 0.05, o.dy - rayon * 0.1)
        ..close();
      canvas.drawPath(z, Paint()..color = p.alimSymbole);
    }
  }

  void _etiquettesAlim(Canvas canvas) {
    for (final al in c.layout.alimentations) {
      final pose = c.poseEmplacement(al.pos);
      if (pose == null) continue;
      final sid = c.topo.sectionParAlim[al.id];
      final s = sid == null ? null : c.section(sid);
      final texte = '${al.id}${s != null ? ' → ${s.nom}' : ''}'
          '${al.sortie != null ? ' (sortie ${al.sortie})' : ''}';
      final tp = TextPainter(
        text: TextSpan(
          text: texte,
          style: TextStyle(
              color: p.etiquetteTexte,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              backgroundColor: p.etiquetteFond),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c.versEcran(pose.offset) + const Offset(14, -22));
      tp.dispose();
    }
  }

  void _poignee(Canvas canvas) {
    final h = c.positionPoignee();
    if (h == null) return;
    final centre = c.versEcran(c.centreSelection());
    canvas.drawLine(centre, h, Paint()
      ..strokeWidth = 1
      ..color = p.accent.withAlpha(0x90));
    canvas.drawCircle(centre, 3, Paint()..color = p.accent);
    canvas.drawCircle(h, 14, Paint()..color = p.fond);
    canvas.drawCircle(h, 14, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = p.accent);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = p.accent;
    canvas.drawArc(Rect.fromCircle(center: h, radius: 6.5), -2.6, 4.2, false, arc);
    final bout = h + Offset(6.5 * math.cos(1.6), 6.5 * math.sin(1.6));
    canvas.drawLine(bout, bout + const Offset(-4, -1.5), arc);
    canvas.drawLine(bout, bout + const Offset(1, -4), arc);
  }

  @override
  bool shouldRepaint(covariant LayoutPainter oldDelegate) => true;
}

/// Aperçu miniature d'un type de rail (catalogue, éditeur du catalogue).
class PiecePreview extends CustomPainter {
  PiecePreview(this.d, this.p);
  final TrackDef d;
  final Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    final b = d.bornes;
    if (b.width <= 0 || b.height <= 0) return;
    final s = math.min(size.width / b.width, size.height / b.height) * 0.9;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s);
    canvas.translate(-b.center.dx, -b.center.dy);
    final dp = cheminsDe(d);
    final pl = d.plaque;
    if (pl != null) {
      canvas.drawCircle(pl.centre, pl.rayonFosse, Paint()..color = p.fosse);
      canvas.drawCircle(
          pl.centre,
          pl.rayonFosse,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 / s
            ..color = p.bordureForte);
    }
    final ballast = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = kLargeurBallast
      ..color = p.ballastNeutre;
    final rail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, 1.0 / s)
      ..color = p.rail;
    final nb = pl == null ? dp.centres.length : math.min(1, dp.centres.length);
    for (var i = 0; i < nb; i++) {
      canvas.drawPath(dp.centres[i], ballast);
      canvas.drawPath(dp.rails[i], rail);
    }
    final pc = Paint()..color = p.extremiteLibre;
    for (final cn in d.connecteurs) {
      canvas.drawCircle(cn.pose.offset, math.max(3.0, 2.5 / s), pc);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PiecePreview oldDelegate) =>
      oldDelegate.d != d || oldDelegate.p != p;
}
