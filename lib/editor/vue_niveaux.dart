// V6.6 : « niveaux séparés » — un dessin du plan par niveau, côte à côte, avec
// le même cadrage. Vue de consultation : glisser / pincer déplace tous les
// dessins ensemble ; rien n'est modifié.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../logic/niveaux_separes.dart';
import '../theme/theme.dart';
import 'editor_controller.dart';
import 'layout_painter.dart';
import 'trains_painter.dart';

class VueNiveaux extends StatefulWidget {
  const VueNiveaux(
      {super.key,
      required this.c,
      required this.onFermer,
      this.trains = false,
      this.surToucher,
      this.surToucherLong});
  final EditorController c;
  final VoidCallback onFermer;

  /// Simulation : les trains roulent sur les dessins.
  final bool trains;

  /// Point touché (mm) et dessin touché.
  final void Function(Offset monde, CoucheNiveau couche)? surToucher;
  final void Function(Offset monde, CoucheNiveau couche)? surToucherLong;

  @override
  State<VueNiveaux> createState() => _VueNiveauxState();
}

class _VueNiveauxState extends State<VueNiveaux> {
  late final double _echelle;
  late final Offset _pan;
  late final int _alerte;
  Size? _case;
  Offset? _focal;
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    _echelle = widget.c.scale;
    _pan = widget.c.pan;
    _alerte = widget.c.serieAlerte;
  }

  @override
  void dispose() {
    // La vue normale retrouve son cadrage.
    widget.c.scale = _echelle;
    widget.c.pan = _pan;
    super.dispose();
  }

  /// Disposition (colonnes) qui donne les dessins les plus grands.
  int _colonnes(int n, Size s) {
    final z = widget.c.layout.support;
    var l = 2.0, h = 1.0;
    if (z.isNotEmpty) {
      l = z.map((e) => e.x + e.largeur).reduce(math.max) - z.map((e) => e.x).reduce(math.min);
      h = z.map((e) => e.y + e.hauteur).reduce(math.max) - z.map((e) => e.y).reduce(math.min);
    }
    var meilleur = 1;
    var taille = 0.0;
    for (var col = 1; col <= n; col++) {
      final lignes = (n / col).ceil();
      final t = math.min(s.width / col / l, s.height / lignes / h);
      if (t > taille) {
        taille = t;
        meilleur = col;
      }
    }
    return meilleur;
  }

  void _cadrer(Size s) {
    // Tolérance : deux cases voisines peuvent différer d'une fraction de pixel.
    final d = _case;
    if (s.isEmpty || (d != null && (d.width - s.width).abs() < 2 && (d.height - s.height).abs() < 2)) return;
    _case = s;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.c.definirTaille(s);
      widget.c.ajusterVue();
    });
  }

  Widget _dessin(Pal p, CoucheNiveau k) {
    final c = widget.c;
    return LayoutBuilder(builder: (context, cons) {
      _cadrer(cons.biggest);
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) c.zoomAutour(e.localPosition, e.scrollDelta.dy > 0 ? 0.9 : 1.1);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: c.ajusterVue,
          onTapUp: (d) => widget.surToucher?.call(c.versMonde(d.localPosition), k),
          onLongPressStart: (d) => widget.surToucherLong?.call(c.versMonde(d.localPosition), k),
          onScaleStart: (d) {
            _focal = d.localFocalPoint;
            _zoom = 1;
          },
          onScaleUpdate: (d) {
            final f = _focal;
            if (f != null) c.deplacerVue(d.localFocalPoint - f);
            if (d.pointerCount >= 2 && d.scale > 0) {
              c.zoomAutour(d.localFocalPoint, d.scale / _zoom);
              _zoom = d.scale;
            }
            _focal = d.localFocalPoint;
          },
          child: Stack(fit: StackFit.expand, children: [
            RepaintBoundary(
                child: ClipRect(child: CustomPaint(painter: LayoutPainter(c, lectureSeule: true, couche: k)))),
            if (widget.trains)
              IgnorePointer(
                  child: RepaintBoundary(child: ClipRect(child: CustomPaint(painter: TrainsPainter(c, couche: k))))),
            Positioned(
              left: 70,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(kRayon),
                  border: Border.all(color: p.bordureForte),
                ),
                child: Text(k.titre, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.texte)),
              ),
            ),
          ]),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = Pal.of(context);
    c.pal = p;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        // Un avertissement à montrer se voit sur le plan réuni.
        if (c.serieAlerte != _alerte) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onFermer();
          });
        }
        final couches = separerNiveaux(c.layout, c.def, c.topo);
        if (couches.isEmpty) return const SizedBox.shrink();
        return ColoredBox(
          color: p.bordureForte,
          child: LayoutBuilder(builder: (context, cons) {
            final col = _colonnes(couches.length, cons.biggest);
            final lignes = (couches.length / col).ceil();
            return Stack(fit: StackFit.expand, children: [
              Column(children: [
                for (var i = 0; i < lignes; i++) ...[
                  if (i > 0) const SizedBox(height: 2),
                  Expanded(
                    child: Row(children: [
                      for (var j = 0; j < col; j++) ...[
                        if (j > 0) const SizedBox(width: 2),
                        Expanded(
                          child: i * col + j < couches.length
                              ? _dessin(p, couches[i * col + j])
                              : ColoredBox(color: p.canvas),
                        ),
                      ],
                    ]),
                  ),
                ],
              ]),
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: FilledButton.tonal(
                    key: const ValueKey('fermer-niveaux'),
                    onPressed: widget.onFermer,
                    child: const Text('Réunir les niveaux'),
                  ),
                ),
              ),
            ]);
          }),
        );
      },
    );
  }
}
