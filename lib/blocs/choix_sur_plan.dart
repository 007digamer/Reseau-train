// V6.5.3 — Choix d'un élément dans les blocs (aiguillage, détecteur, plaque,
// section, position) avec, à la demande, son repérage sur le plan.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/programme.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';

/// Un choix repéré sur le plan (coordonnées en mm).
class ElementPlan {
  const ElementPlan(this.nom, this.traits, this.ancre);
  final String nom;
  final List<List<Offset>> traits;
  final Offset ancre;
}

/// Le plan simplifié et un élément par option, dans le même ordre.
class PlanReperes {
  const PlanReperes(this.fond, this.support, this.elements, [this.cadrage]);
  final List<List<Offset>> fond;
  final List<Rect> support;
  final List<ElementPlan> elements;

  /// Zone montrée à l'ouverture (null = tout le réseau).
  final Rect? cadrage;

  Rect get bornes {
    Rect? r;
    for (final s in support) {
      r = r == null ? s : r.expandToInclude(s);
    }
    for (final t in fond) {
      for (final o in t) {
        final p = Rect.fromCircle(center: o, radius: 20);
        r = r == null ? p : r.expandToInclude(p);
      }
    }
    return r ?? const Rect.fromLTWH(0, 0, 1000, 1000);
  }
}

List<Offset> _points(EditorController c, RailInstance r, int chemin, [double? t0, double? t1]) {
  final g = c.def(r.defId).chemins[chemin].geom;
  return [for (final s in g.samplePoses(t0 ?? 0, t1 ?? g.length)) s.toWorld(r.pose).offset];
}

Offset _surChemin(EditorController c, RailInstance r, int chemin, double fraction) {
  final g = c.def(r.defId).chemins[chemin].geom;
  return g.poseAt(g.length * fraction).toWorld(r.pose).offset;
}

/// Repères des [options] d'un paramètre de bloc ; null si ce paramètre ne
/// désigne rien qui soit visible sur le plan.
PlanReperes? reperesPlan(EditorController c, GenreParam genre, Bloc b, List<(dynamic, String)> options) {
  final elements = <ElementPlan>[];
  Rect? cadrage;
  switch (genre) {
    case GenreParam.aiguillage:
    case GenreParam.plaque:
    case GenreParam.detecteur:
      for (final o in options) {
        final r = c.rail('${o.$1}');
        if (r == null) return null;
        final n = c.def(r.defId).chemins.length;
        elements.add(ElementPlan(r.id, [for (var i = 0; i < n; i++) _points(c, r, i)], _surChemin(c, r, 0, 0.5)));
      }
    case GenreParam.section:
      for (final o in options) {
        final traits = <List<Offset>>[];
        List<Offset>? long;
        var max = -1.0;
        for (final s in c.topo.segments.values) {
          if (c.topo.sectionParSegment[s.cle] != o.$1) continue;
          final r = c.rail(s.rail);
          if (r == null) continue;
          final pts = _points(c, r, s.chemin, s.t0, s.t1);
          traits.add(pts);
          if (s.t1 - s.t0 > max) {
            max = s.t1 - s.t0;
            long = pts;
          }
        }
        if (long == null) return null;
        final m = long.length == 2 ? Offset.lerp(long[0], long[1], 0.5)! : long[long.length ~/ 2];
        elements.add(ElementPlan(o.$2, traits, m));
      }
    case GenreParam.etatAiguillage:
    case GenreParam.voiePlaque:
      final r = c.rail('${b.p[genre == GenreParam.etatAiguillage ? 'aig' : 'plaque'] ?? ''}');
      if (r == null) return null;
      final d = c.def(r.defId);
      for (var i = 0; i < options.length; i++) {
        if (i >= d.etats.length || d.etats[i].isEmpty) return null;
        elements.add(ElementPlan(
            options[i].$2, [for (final pi in d.etats[i]) _points(c, r, pi)], _surChemin(c, r, d.etats[i].first, 0.85)));
      }
      Rect? z;
      for (var pi = 0; pi < d.chemins.length; pi++) {
        for (final o in _points(c, r, pi)) {
          final p = Rect.fromCircle(center: o, radius: 1);
          z = z == null ? p : z.expandToInclude(p);
        }
      }
      cadrage = z?.inflate(80);
    default:
      return null;
  }
  if (elements.isEmpty) return null;
  return PlanReperes(
    [
      for (final r in c.layout.rails)
        for (var pi = 0; pi < c.def(r.defId).chemins.length; pi++) _points(c, r, pi)
    ],
    [for (final s in c.layout.support) Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur)],
    elements,
    cadrage,
  );
}

/// Boîte de choix ; renvoie l'index retenu. La liste seule choisit au toucher ;
/// avec le plan affiché, toucher (liste ou plan) montre, « Choisir » valide.
Future<int?> choisirSurPlan(
  BuildContext context, {
  required String titre,
  required List<String> libelles,
  required PlanReperes plan,
  required Color couleur,
  int? initial,
}) {
  var carte = false;
  var sel = initial;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, maj) {
      final ecran = MediaQuery.sizeOf(ctx);
      final etroit = ecran.width < 600;
      final largeur = math.min(carte ? 940.0 : 380.0, ecran.width - 80);
      final hauteur = math.max(160.0, math.min(carte ? 560.0 : libelles.length * 52.0, ecran.height - 200));
      final liste = ListView.builder(
        itemCount: libelles.length,
        itemBuilder: (_, i) => ListTile(
          dense: true,
          selected: i == sel,
          selectedTileColor: couleur.withAlpha(0x26),
          title: Text(libelles[i]),
          trailing: carte
              ? null
              : IconButton(
                  tooltip: 'Situer ${plan.elements[i].nom}',
                  icon: const IconeFine(Ic.cible),
                  onPressed: () => maj(() {
                    sel = i;
                    carte = true;
                  }),
                ),
          onTap: () => carte ? maj(() => sel = i) : Navigator.pop(ctx, i),
        ),
      );
      final vue = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: VuePlanReperes(plan: plan, couleur: couleur, selection: sel, onToucher: (i) => maj(() => sel = i)),
      );
      return AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(titre),
        content: SizedBox(
          width: largeur,
          height: hauteur,
          child: !carte
              ? liste
              : etroit
                  ? Column(children: [Expanded(flex: 3, child: vue), Expanded(flex: 2, child: liste)])
                  : Row(children: [SizedBox(width: 250, child: liste), const SizedBox(width: 10), Expanded(child: vue)]),
        ),
        actions: [
          TextButton.icon(
            key: const ValueKey('choix-plan'),
            onPressed: () => maj(() => carte = !carte),
            icon: const IconeFine(Ic.plan2d),
            label: Text(carte ? 'Masquer le plan' : 'Voir sur le plan'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          if (carte)
            FilledButton(onPressed: sel == null ? null : () => Navigator.pop(ctx, sel), child: const Text('Choisir')),
        ],
      );
    }),
  );
}

/// Plan en lecture seule : glisser, pincer ou molette pour naviguer, toucher un
/// élément pour le désigner.
class VuePlanReperes extends StatefulWidget {
  const VuePlanReperes(
      {super.key, required this.plan, required this.couleur, required this.selection, required this.onToucher});
  final PlanReperes plan;
  final Color couleur;
  final int? selection;
  final ValueChanged<int> onToucher;

  @override
  State<VuePlanReperes> createState() => _VuePlanReperesState();
}

class _VuePlanReperesState extends State<VuePlanReperes> {
  double? _echelle;
  Offset _pan = Offset.zero;
  double _echelle0 = 1;
  Offset _monde0 = Offset.zero;
  Size _taille = Size.zero;

  void _cadrer(Rect r) {
    final e = math.min(_taille.width / (r.width + 40), _taille.height / (r.height + 40));
    _echelle = e;
    _pan = _taille.center(Offset.zero) - r.center * e;
  }

  /// Ramène l'élément choisi au centre s'il est hors de la vue.
  void _suivre() {
    final i = widget.selection, e = _echelle;
    if (i == null || e == null) return;
    final a = widget.plan.elements[i].ancre;
    if (!(Offset.zero & _taille).deflate(30).contains(a * e + _pan)) _pan = _taille.center(Offset.zero) - a * e;
  }

  @override
  void didUpdateWidget(VuePlanReperes old) {
    super.didUpdateWidget(old);
    if (old.selection != widget.selection) _suivre();
  }

  void _zoomer(Offset centre, double facteur) {
    final e = _echelle!;
    final n = (e * facteur).clamp(0.05, 8.0).toDouble();
    setState(() {
      _pan = centre - (centre - _pan) / e * n;
      _echelle = n;
    });
  }

  void _toucher(Offset ecran) {
    final e = _echelle!;
    int? meilleur;
    var dMin = 26.0; // px écran
    for (var i = 0; i < widget.plan.elements.length; i++) {
      final el = widget.plan.elements[i];
      var d = (el.ancre * e + _pan - ecran).distance;
      for (final t in el.traits) {
        for (var k = 0; k + 1 < t.length; k++) {
          d = math.min(d, _distance(ecran, t[k] * e + _pan, t[k + 1] * e + _pan));
        }
      }
      if (d < dMin) {
        dMin = d;
        meilleur = i;
      }
    }
    if (meilleur != null) widget.onToucher(meilleur);
  }

  static double _distance(Offset p, Offset a, Offset b) {
    final ab = b - a, l2 = ab.distanceSquared;
    final u = l2 == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0).toDouble();
    return (p - (a + ab * u)).distance;
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return LayoutBuilder(builder: (context, contraintes) {
      final taille = contraintes.biggest;
      if (_echelle == null || taille != _taille) {
        _taille = taille;
        _cadrer(widget.plan.cadrage ?? widget.plan.bornes);
        _suivre();
      }
      return Stack(children: [
        Positioned.fill(
          child: Listener(
            onPointerSignal: (s) {
              if (s is PointerScrollEvent) _zoomer(s.localPosition, s.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _toucher(d.localPosition),
              onScaleStart: (d) {
                _echelle0 = _echelle!;
                _monde0 = (d.localFocalPoint - _pan) / _echelle!;
              },
              onScaleUpdate: (d) => setState(() {
                _echelle = (_echelle0 * d.scale).clamp(0.05, 8.0).toDouble();
                _pan = d.localFocalPoint - _monde0 * _echelle!;
              }),
              child: CustomPaint(
                painter: _PeintreReperes(widget.plan, widget.selection, widget.couleur, pal, _echelle!, _pan),
              ),
            ),
          ),
        ),
        Positioned(
          right: 4,
          top: 4,
          child: IconButton(
            tooltip: 'Tout le réseau',
            icon: const IconeFine(Ic.ajuster),
            onPressed: () => setState(() => _cadrer(widget.plan.bornes)),
          ),
        ),
      ]);
    });
  }
}

class _PeintreReperes extends CustomPainter {
  _PeintreReperes(this.plan, this.selection, this.couleur, this.pal, this.echelle, this.pan);
  final PlanReperes plan;
  final int? selection;
  final Color couleur;
  final Pal pal;
  final double echelle;
  final Offset pan;

  Offset _e(Offset m) => m * echelle + pan;

  void _trait(Canvas canvas, List<Offset> pts, Paint p) {
    if (pts.length < 2) return;
    final debut = _e(pts.first);
    final chemin = Path()..moveTo(debut.dx, debut.dy);
    for (final o in pts.skip(1)) {
      final q = _e(o);
      chemin.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(chemin, p);
  }

  Paint _pinceau(Color col, double largeur) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = largeur
    ..color = col;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = pal.canvas);
    for (final s in plan.support) {
      canvas.drawRect(Rect.fromPoints(_e(s.topLeft), _e(s.bottomRight)), Paint()..color = pal.supportFond);
    }
    for (final t in plan.fond) {
      _trait(canvas, t, _pinceau(pal.rail.withAlpha(0x80), 2));
    }
    final sel = selection;
    for (var i = 0; i < plan.elements.length; i++) {
      if (i == sel) continue;
      for (final t in plan.elements[i].traits) {
        _trait(canvas, t, _pinceau(couleur.withAlpha(0x66), 6));
      }
    }
    if (sel != null) {
      for (final t in plan.elements[sel].traits) {
        _trait(canvas, t, _pinceau(couleur, 11));
        _trait(canvas, t, _pinceau(Colors.white, 2.5));
      }
    }
    // Noms : le choix d'abord, les autres seulement s'ils ne le recouvrent pas.
    final poses = <Rect>[];
    final ordre = [
      if (sel != null) sel,
      for (var i = 0; i < plan.elements.length; i++)
        if (i != sel) i
    ];
    final etiquettes = <(TextPainter, Rect, bool)>[];
    for (final i in ordre) {
      final actif = i == sel;
      final tp = TextPainter(
        text: TextSpan(
            text: plan.elements[i].nom,
            style: TextStyle(
                color: actif ? Colors.white : Colors.black87,
                fontSize: actif ? 15 : 11.5,
                fontWeight: actif ? FontWeight.w700 : FontWeight.w500)),
        textDirection: TextDirection.ltr,
      )..layout();
      final r = Rect.fromCenter(
          center: _e(plan.elements[i].ancre), width: tp.width + (actif ? 16 : 10), height: tp.height + 6);
      if (!actif && poses.any(r.overlaps)) continue;
      poses.add(r);
      etiquettes.add((tp, r, actif));
    }
    for (final (tp, r, actif) in etiquettes.reversed) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(8));
      canvas.drawRRect(rr, Paint()..color = actif ? couleur : Colors.white);
      canvas.drawRRect(rr, _pinceau(actif ? Colors.white : couleur, 1.5));
      tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_PeintreReperes o) =>
      o.selection != selection || o.echelle != echelle || o.pan != pan || o.plan != plan;
}
