// Rendu 2D du plan (vue du dessus). Les tracés de chaque type de rail sont
// mis en cache dans son repère local puis placés par translation/rotation.
import 'dart:math' as math;

import '../addons/api.dart';
import '../addons/elements.dart';
import '../addons/registre.dart';
import 'package:flutter/material.dart';

import '../logic/niveaux_separes.dart';
import '../logic/topology.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import '../theme/theme.dart';
import '../services/reglages.dart';
import 'editor_controller.dart';
import 'etiquettes.dart';
import 'mesure.dart';

class _DefPaths {
  final List<Path> centres = [];
  final List<Path> rails = [];
  final List<Path> bords = [];
  final Path traverses = Path();

  /// Tronçons entre coupures (axe et deux files), calculés une seule fois.
  final Map<(int, double, double), _Troncon> troncons = {};
}

class _Troncon {
  _Troncon(this.centre, this.gauche, this.droite);
  final Path centre, gauche, droite;
}

_Troncon _troncon(TrackDef d, int pi, double t0, double t1) {
  final m = cheminsDe(d).troncons;
  final cle = (pi, t0, t1);
  final deja = m[cle];
  if (deja != null) return deja;
  if (m.length > 64) m.clear(); // coupures déplacées souvent : cache borné
  final poses = d.chemins[pi].geom.samplePoses(t0, t1);
  return m[cle] = _Troncon(
      _polyligne([for (final s in poses) s.offset]),
      _polyligne(_decale(poses, d.voie / 2)),
      _polyligne(_decale(poses, -d.voie / 2)));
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
      ..addPath(_polyligne(_decale(poses, d.voie / 2)), Offset.zero)
      ..addPath(_polyligne(_decale(poses, -d.voie / 2)), Offset.zero);
    r.rails.add(rails);
    final bords = Path()
      ..addPath(_polyligne(_decale(poses, d.ballast / 2 + 3)), Offset.zero)
      ..addPath(_polyligne(_decale(poses, -d.ballast / 2 - 3)), Offset.zero);
    r.bords.add(bords);
    final pas = d.estHoe ? 8.0 : 11.0;
    final demiTraverse = d.estHoe ? 8.0 : 13.0;
    final n = (g.length / pas).floor();
    for (var i = 0; i <= n; i++) {
      final s = g.poseAt(math.min(g.length, i * pas + 3));
      final a = s.offset + s.normaleGauche * demiTraverse;
      final b = s.offset - s.normaleGauche * demiTraverse;
      r.traverses
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    if (ch.vers < 0) {
      // butoir : barre en bout de voie
      final e = g.end;
      final a = e.offset + e.normaleGauche * (demiTraverse + 3);
      final b = e.offset - e.normaleGauche * (demiTraverse + 3);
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
  LayoutPainter(this.c, {this.lectureSeule = false, this.couche, this.cadrage})
      : super(repaint: Listenable.merge([c, selectionLignes, c.sectionsInversees]));
  final EditorController c;

  /// Vue de la simulation : pas de sélection, de poignée ni d'extrémités.
  final bool lectureSeule;

  /// V6.6 : niveaux séparés — ne dessiner que ce niveau (rampes estompées).
  final CoucheNiveau? couche;

  /// V6.7 : cadrage propre à ce dessin.
  final Cadrage? cadrage;

  bool _montre(String rail) => couche?.pleins.contains(rail) ?? true;

  Pal get p => c.pal;

  /// V7.3 : dessins de fond des extensions (routes sous le plan des trains).
  void _fonds(Canvas canvas, double px) {
    for (final a in Registre.addons) {
      final d = c.layout.addons[a.id];
      if (d is! Map<String, dynamic>) continue;
      final n = canvas.getSaveCount();
      canvas.save();
      a.dessinerFond(canvas, d,
          ContexteDessin(px: px, sombre: p.canvas.computeLuminance() < 0.5, simulation: lectureSeule));
      canvas.restoreToCount(n);
    }
  }

  /// V7.2 : éléments des extensions, dans leur repère local.
  void _elements(Canvas canvas, double px) {
    final choisi = lectureSeule ? null : c.elementSelectionne?.cle;
    for (final e in elementsPoses(c.layout.addons)) {
      final sel = e.cle == choisi;
      final n = canvas.getSaveCount();
      canvas.save();
      canvas.translate(e.x, e.y);
      canvas.rotate(e.cap * 3.141592653589793 / 180);
      e.type.dessiner(canvas,
          ContexteDessin(px: px, sombre: p.canvas.computeLuminance() < 0.5, selectionne: sel, simulation: lectureSeule));
      if (sel) {
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: e.type.longueur + 6 * px, height: e.type.largeur + 6 * px),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2 * px
              ..color = p.accent);
      }
      canvas.restoreToCount(n);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final k = cadrage;
    k == null ? _peindre(canvas, size) : c.avecCadrage(k, () => _peindre(canvas, size));
  }

  void _peindre(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = p.canvas);
    final px = 1 / c.scale; // 1 pixel écran en mm
    final vue = Rect.fromPoints(
        c.versMonde(Offset.zero), c.versMonde(Offset(size.width, size.height)));

    canvas.save();
    canvas.translate(c.pan.dx, c.pan.dy);
    canvas.scale(c.scale);

    _grille(canvas, vue, px);
    _support(canvas, px);
    if (couche == null) _fonds(canvas, px);

    final rails = List<RailInstance>.of(c.layout.rails)
      ..sort((a, b) => c.niveauDe(a.niveau).altitude.compareTo(c.niveauDe(b.niveau).altitude));
    final k = couche;
    if (k != null) {
      rails.removeWhere((r) => !k.pleins.contains(r.id) && !k.pales.contains(r.id));
      // Les rampes d'abord : les voies du niveau passent dessus.
      rails.sort((a, b) => (k.pales.contains(a.id) ? 0 : 1) - (k.pales.contains(b.id) ? 0 : 1));
    }
    final details = c.scale >= 0.6;
    final marge = kLargeurBallast + 20 * px;
    bool dansLaVue(RailInstance r) =>
        vue.inflate(c.def(r.defId).rayonEnglobant + marge).contains(Offset(r.x, r.y));
    // V6.7 : le reste des rampes est à peine visible, le rail suivant en pointillé.
    final suivants = k?.suivants ?? const <String>{};
    if (k != null) {
      canvas.saveLayer(null, Paint()..color = const Color(0x26000000));
      for (final r in rails) {
        if (k.pales.contains(r.id) && !suivants.contains(r.id) && dansLaVue(r)) _rail(canvas, r, px, false);
      }
      canvas.restore();
      for (final r in rails) {
        if (suivants.contains(r.id)) _pointille(canvas, r, px);
      }
      rails.removeWhere((r) => k.pales.contains(r.id));
    }
    for (final r in rails) {
      // Rail entièrement hors de l'écran : rien à dessiner.
      if (!dansLaVue(r)) continue;
      _rail(canvas, r, px, details);
    }
    if (couche == null) _elements(canvas, px);
    if (!lectureSeule) {
      _connecteursLibres(canvas, px);
      _raccordsForces(canvas, px);
    }
    _marqueurs(canvas, px);
    _feux(canvas, px);
    _passages(canvas, px);
    _pointsAuto(canvas, px);
    _liaisons(canvas, px);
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
      peindreMesures(canvas, c);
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

  /// « Surlignage : non » (Conception et Simulation) : ballast neutre, ni
  /// couleurs de section ni polarité.
  Color _couleurBallast(String? sectionId) =>
      !selectionLignes.value ? c.pal.ballastNeutre : c.couleurSection(sectionId);

  void _rail(Canvas canvas, RailInstance r, double px, bool details) {
    final d = c.def(r.defId);
    final dp = cheminsDe(d);
    final inactif = couche?.pales.contains(r.id) ?? !c.estActif(r);
    // V4 : segments hors de la ligne mise en avant (simulation seulement).
    final ligne = lectureSeule ? c.ligneIsolee : null;
    var dedans = 0, total = 0;
    if (ligne != null) {
      for (var pi = 0; pi < d.chemins.length; pi++) {
        for (var k = 0;; k++) {
          final ks = cleSegment(r.id, pi, k);
          if (!c.topo.segments.containsKey(ks)) break;
          total++;
          if (!c.segmentEstompe(ks)) dedans++;
        }
      }
    }
    final horsLigne = ligne != null && dedans == 0;
    final mixte = ligne != null && dedans > 0 && dedans < total;
    final dim = inactif || horsLigne;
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
        canvas.drawLine(o + n * (d.voie / 2), o - n * (d.voie / 2), amorce);
      }
    }

    if (!lectureSeule && c.selection.contains(r.id)) {
      trait
        ..strokeWidth = d.ballast + 10 * px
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
    trait.strokeWidth = d.ballast;
    final alphaBallast = dim ? 0x40 : (r.ouvrage == 'tunnel' ? 0x70 : 0xC8);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      if (!visible(pi)) continue;
      final ts = c.topo.coupuresParChemin[cleChemin(r.id, pi)];
      if (ts == null || ts.isEmpty) {
        final ks = cleSegment(r.id, pi, 0);
        final col = _couleurBallast(c.topo.sectionParSegment[ks]);
        trait.color = _avecAlpha(col, ligne != null && c.segmentEstompe(ks) ? 0x28 : alphaBallast);
        canvas.drawPath(dp.centres[pi], trait);
      } else {
        final g = d.chemins[pi].geom;
        final bornes = <double>[0, ...ts, g.length];
        for (var k = 0; k < bornes.length - 1; k++) {
          final ks = cleSegment(r.id, pi, k);
          final col = _couleurBallast(c.topo.sectionParSegment[ks]);
          trait.color = _avecAlpha(col, ligne != null && c.segmentEstompe(ks) ? 0x28 : alphaBallast);
          canvas.drawPath(_troncon(d, pi, bornes[k], bornes[k + 1]).centre, trait);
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
      final couleur = actif ? p.rail : p.railInactif;
      pRail
        ..color = _dim(couleur, dim)
        ..strokeWidth = details ? math.max(1.4, 1.1 * px) : math.max(2.6, 1.4 * px);
      if (!mixte) {
        canvas.drawPath(details ? dp.rails[pi] : dp.centres[pi], pRail);
        continue;
      }
      // Rail à cheval sur deux lignes : file par file, tronçon par tronçon.
      final ts = c.topo.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
      final bornes = <double>[0, ...ts, d.chemins[pi].geom.length];
      for (var k = 0; k < bornes.length - 1; k++) {
        pRail.color = _dim(couleur, inactif || c.segmentEstompe(cleSegment(r.id, pi, k)));
        final tr = _troncon(d, pi, bornes[k], bornes[k + 1]);
        if (details) {
          canvas
            ..drawPath(tr.gauche, pRail)
            ..drawPath(tr.droite, pRail);
        } else {
          canvas.drawPath(tr.centre, pRail);
        }
      }
    }

    if (c.afficherCourant && selectionLignes.value && !dim) _courant(canvas, r, d, px, visible);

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
        final courant = lectureSeule ? c.courantSimule : c.courant;
        final gs = courant.gauche[ks], ds = courant.droite[ks];
        if (gs == null && ds == null) continue;
        if (lectureSeule && c.segmentEstompe(ks)) continue;
        final tr = _troncon(d, pi, bornes[k], bornes[k + 1]);
        void file(Path chemin, bool plus) {
          trait.color = plus ? _kPlus : _kMoins;
          canvas.drawPath(chemin, trait);
        }

        if (gs != null) file(tr.gauche, gs);
        if (ds != null) file(tr.droite, ds);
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

  /// V6.2 : raccords qui utilisent le jeu des éclisses (cercle orange + écart).
  void _raccordsForces(Canvas canvas, double px) {
    const orange = Color(0xFFE08A1E);
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, 1.5 * px)
      ..color = orange;
    final rayon = math.max(8.0, 7 * px);
    final taille = tailleEtiquette(1 / px);
    for (final j in c.topo.jonctions) {
      if (!j.forcee) continue;
      final r = c.rail(j.a.rail);
      if (r == null || !c.estActif(r)) continue;
      final o = c.def(r.defId).connecteurs[j.a.conn].pose.toWorld(r.pose).offset;
      canvas.drawCircle(o, rayon, trait);
      if (taille == null) continue;
      final tp = TextPainter(
        text: TextSpan(
            text: '${j.ecart.toStringAsFixed(1).replaceAll('.', ',')} mm',
            style: TextStyle(color: orange, fontSize: taille * px, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, o + Offset(-tp.width / 2, rayon + 2 * px));
    }
  }

  void _marqueurs(Canvas canvas, double px) {
    for (final cp in c.layout.coupures) {
      final pose = c.poseEmplacement(cp.pos);
      if (pose == null || !_montre(cp.pos.rail)) continue;
      final n = pose.normaleGauche;
      final a = pose.offset + n * 24, b = pose.offset - n * 24;
      if (c.marqueurSelectionne == cp.id && !lectureSeule) {
        canvas.drawLine(a, b, Paint()
          ..strokeWidth = math.max(9.0, 3 * px)
          ..strokeCap = StrokeCap.round
          ..color = p.selection);
      }
      canvas.drawLine(a, b, Paint()
        ..strokeWidth = math.max(4.0, 2 * px)
        ..strokeCap = StrokeCap.round
        ..color = _dim(cp.type == 'double' ? p.coupureDouble : p.coupureSimple,
            lectureSeule && c.ligneIsolee != null && !_coupureDeLaLigne(cp)));
    }
    for (final al in c.layout.alimentations) {
      final pose = c.poseEmplacement(al.pos);
      if (pose == null || !_montre(al.pos.rail)) continue;
      final rayon = math.max(11.0, 3 * px); // taille réelle (mm) : suit le zoom
      final o = pose.offset;
      if (c.marqueurSelectionne == al.id && !lectureSeule) {
        canvas.drawCircle(o, rayon + 4, Paint()..color = p.selection);
      }
      final hors = lectureSeule && c.ligneIsolee != null && c.topo.sectionParAlim[al.id] != c.ligneIsolee;
      canvas.drawCircle(o, rayon, Paint()..color = _dim(p.alim, hors));
      final z = Path()
        ..moveTo(o.dx + rayon * 0.15, o.dy - rayon * 0.7)
        ..lineTo(o.dx - rayon * 0.35, o.dy + rayon * 0.1)
        ..lineTo(o.dx + rayon * 0.05, o.dy + rayon * 0.1)
        ..lineTo(o.dx - rayon * 0.15, o.dy + rayon * 0.7)
        ..lineTo(o.dx + rayon * 0.35, o.dy - rayon * 0.1)
        ..lineTo(o.dx - rayon * 0.05, o.dy - rayon * 0.1)
        ..close();
      canvas.drawPath(z, Paint()..color = _dim(p.alimSymbole, hors));
    }
  }

  /// V5.4 : route en travers de la voie, deux barrières et feux rouges.
  void _passages(Canvas canvas, double px) {
    for (final x in c.layout.automatismes.passages) {
      final pose = c.poseEmplacement(x.pos);
      final r = c.rail(x.pos.rail);
      if (pose == null || r == null || !_montre(r.id)) continue;
      final o = pose.offset, n = pose.normaleGauche;
      final t = Offset(n.dy, -n.dx); // le long de la voie
      final k = c.def(r.defId).ballast / kLargeurBallast;
      final ferme = lectureSeule && c.passagesFermes.contains(x.id);
      if (c.marqueurSelectionne == x.id && !lectureSeule) {
        canvas.drawCircle(o, 48 * k, Paint()..color = p.selection);
      }
      canvas.drawLine(o - n * (42 * k), o + n * (42 * k), Paint()
        ..strokeWidth = 30 * k
        ..color = const Color(0x66606468));
      for (final s in const [1.0, -1.0]) {
        final pied = o + n * (27 * k * s) - t * (18 * k * s);
        final bout = pied + t * ((ferme ? 36 : 9) * k * s);
        canvas.drawLine(pied, bout, Paint()
          ..strokeWidth = math.max(3.5 * k, 2 * px)
          ..color = const Color(0xFFF5F5F5));
        canvas.drawLine(pied + (bout - pied) * 0.35, pied + (bout - pied) * 0.65, Paint()
          ..strokeWidth = math.max(3.5 * k, 2 * px)
          ..color = const Color(0xFFD32F2F));
        canvas.drawCircle(pied, math.max(4 * k, 2 * px),
            Paint()..color = ferme ? const Color(0xFFE53935) : const Color(0xFF37474F));
      }
    }
  }

  /// V4.6 : gares (drapeau) et détecteurs posés (losange).
  void _pointsAuto(Canvas canvas, double px) {
    final a = c.layout.automatismes;
    final r = math.max(7.0, 2 * px);
    for (final g in a.gares) {
      final o = c.positionMarqueur(g);
      if (o == null || !_montre(g.pos.rail)) continue;
      if (c.marqueurSelectionne == g.id && !lectureSeule) {
        canvas.drawCircle(o, r * 1.9, Paint()..color = p.selection);
      }
      canvas.drawLine(o + Offset(0, r * 1.3), o - Offset(0, r * 1.6), Paint()
        ..strokeWidth = math.max(2.0, px)
        ..color = const Color(0xFF37474F));
      canvas.drawPath(
          Path()
            ..moveTo(o.dx, o.dy - r * 1.6)
            ..lineTo(o.dx + r * 1.7, o.dy - r * 1.0)
            ..lineTo(o.dx, o.dy - r * 0.3)
            ..close(),
          Paint()..color = const Color(0xFF1E88E5));
    }
    for (final d in a.points) {
      final o = c.positionMarqueur(d);
      if (o == null || !_montre(d.pos.rail)) continue;
      if (c.marqueurSelectionne == d.id && !lectureSeule) {
        canvas.drawCircle(o, r * 1.9, Paint()..color = p.selection);
      }
      final actif = lectureSeule && c.occupation.detecteurs.contains(d.id);
      canvas.drawPath(
          Path()
            ..moveTo(o.dx, o.dy - r)
            ..lineTo(o.dx + r, o.dy)
            ..lineTo(o.dx, o.dy + r)
            ..lineTo(o.dx - r, o.dy)
            ..close(),
          Paint()..color = actif ? const Color(0xFFE53935) : const Color(0xFF8E24AA));
    }
  }

  /// V4.6 : feux à trois couleurs (hors simulation : tous éteints).
  void _feux(Canvas canvas, double px) {
    for (final f in c.layout.automatismes.feux) {
      final o = c.positionFeu(f);
      if (o == null || !_montre(f.pos.rail)) continue;
      // V5.9 : feux 30 % plus petits (0,7 × l'ancienne taille : 6 px mini et 2 × px).
      final r = math.max(4.2, 1.4 * px);
      if (c.marqueurSelectionne == f.id && !lectureSeule) {
        canvas.drawCircle(o, r * 4, Paint()..color = p.selection);
      }
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: r * 2.6, height: r * 7), Radius.circular(r)),
          Paint()..color = const Color(0xFF1F2428));
      final actif = lectureSeule ? c.couleursFeux[f.id] : null;
      for (final (i, couleur) in const [Color(0xFFE53935), Color(0xFFFFA000), Color(0xFF43A047)].indexed) {
        canvas.drawCircle(o + Offset(0, (i - 1) * r * 2.2), r,
            Paint()..color = actif?.index == i ? couleur : couleur.withAlpha(0x30));
      }
    }
  }

  /// V6.7 : le rail qui quitte le niveau, en pointillé.
  void _pointille(Canvas canvas, RailInstance r, double px) {
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(9.0, 2.5 * px)
      ..color = p.accent;
    final plein = math.max(18.0, 6 * px), vide = math.max(12.0, 4 * px);
    canvas.save();
    canvas.translate(r.x, r.y);
    canvas.rotate(r.cap * kDegToRad);
    for (final chemin in cheminsDe(c.def(r.defId)).centres) {
      for (final m in chemin.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += plein + vide) {
          canvas.drawPath(m.extractPath(d, math.min(m.length, d + plein)), trait);
        }
      }
    }
    canvas.restore();
  }

  /// V6.7 : sur le rail en pointillé, flèche et altitude du niveau atteint.
  void _liaisons(Canvas canvas, double px) {
    final k = couche;
    if (k == null) return;
    final faits = <String>{};
    for (final l in k.liaisons) {
      final r = c.rail(l.suivant);
      if (r == null || !faits.add(r.id)) continue;
      final mesures = [for (final ch in cheminsDe(c.def(r.defId)).centres) ...ch.computeMetrics()];
      if (mesures.isEmpty) continue;
      final milieu = mesures.first.getTangentForOffset(mesures.first.length / 2);
      if (milieu == null) continue;
      final o = rotateOffset(milieu.position, r.cap) + Offset(r.x, r.y);
      final tp = TextPainter(
        text: TextSpan(
            text: ' ${l.vers > k.altitude ? '↑' : '↓'} ${l.vers.toStringAsFixed(0)} mm ',
            style: TextStyle(
                color: p.etiquetteTexte,
                fontSize: 12 * px,
                fontWeight: FontWeight.w700,
                backgroundColor: p.etiquetteFond)),
        textDirection: TextDirection.ltr,
      )..layout();
      // À côté du rail (au-dessus ou à droite), pour laisser voir le pointillé.
      final v = rotateOffset(milieu.vector, r.cap);
      var n = Offset(-v.dy, v.dx);
      if (n.dy > 0.1 || (n.dy.abs() <= 0.1 && n.dx < 0)) n = -n;
      final ecart = 20 + 4 * px + (n.dx.abs() * tp.width + n.dy.abs() * tp.height) / 2;
      tp.paint(canvas, o + n * ecart - Offset(tp.width / 2, tp.height / 2));
      tp.dispose();
    }
  }

  /// La coupure borde-t-elle la ligne mise en avant ?
  bool _coupureDeLaLigne(Coupure cp) {
    final rails = {cp.pos.rail};
    if (cp.pos.connecteur != null) {
      final autre = c.topo.partenaire[cleConn(cp.pos.rail, cp.pos.connecteur!)];
      if (autre != null) rails.add(autre.rail);
    }
    return c.section(c.ligneIsolee!)?.rails.any(rails.contains) ?? false;
  }

  void _etiquettesAlim(Canvas canvas) {
    final taille = tailleEtiquette(c.scale);
    if (taille == null) return;
    for (final al in c.layout.alimentations) {
      final pose = c.poseEmplacement(al.pos);
      if (pose == null || !_montre(al.pos.rail)) continue;
      final sid = c.topo.sectionParAlim[al.id];
      if (lectureSeule && c.ligneIsolee != null && sid != c.ligneIsolee) continue;
      final s = sid == null ? null : c.section(sid);
      final texte = '${al.id}${s != null ? ' → ${s.nom}' : ''}'
          '${al.sortie != null ? ' (sortie ${al.sortie})' : ''}';
      final tp = TextPainter(
        text: TextSpan(
          text: texte,
          style: TextStyle(
              color: p.etiquetteTexte,
              fontSize: taille,
              fontWeight: FontWeight.w500,
              backgroundColor: p.etiquetteFond),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c.versEcran(pose.offset) + const Offset(14, -22) * (taille / 11));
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
      ..strokeWidth = d.ballast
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
