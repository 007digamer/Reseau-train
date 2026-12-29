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
  late final int _alerte;
  // Un cadrage commun, ou un par niveau quand le déplacement n'est pas lié.
  late final Cadrage _commun;
  final Map<int, Cadrage> _propres = {};
  final Map<int, Size> _cases = {};
  Size? _caseCommune;
  Offset? _focal;
  double _zoom = 1;
  int? _dernier;

  EditorController get c => widget.c;

  @override
  void initState() {
    super.initState();
    _commun = Cadrage(c.scale, c.pan);
    _alerte = c.serieAlerte;
  }

  int _cle(CoucheNiveau k) => k.altitude.round();

  Cadrage _cadre(int cle) =>
      c.niveauxSynchro ? _commun : (_propres[cle] ??= Cadrage(_commun.echelle, _commun.pan));

  /// Disposition (colonnes) qui donne les dessins les plus grands.
  int _colonnes(int n, Size s) {
    final z = c.layout.support;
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

  /// Ajuste le cadrage [k] à une case de taille [s].
  void _ajuster(Cadrage k, Size s) {
    final avant = c.taille;
    c.taille = s;
    c.avecCadrage(k, c.ajusterVue);
    c.taille = avant;
  }

  void _cadrer(int cle, Size s) {
    // Tolérance : deux cases voisines peuvent différer d'une fraction de pixel.
    bool meme(Size? d) => d != null && (d.width - s.width).abs() < 2 && (d.height - s.height).abs() < 2;
    if (s.isEmpty || meme(c.niveauxSynchro ? _caseCommune : _cases[cle])) return;
    c.niveauxSynchro ? _caseCommune = s : _cases[cle] = s;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ajuster(_cadre(cle), s);
    });
  }

  void _lier(bool lie, List<CoucheNiveau> vues) {
    setState(() {
      if (lie) {
        final k = _propres[_dernier ?? _cle(vues.first)];
        if (k != null) {
          _commun
            ..echelle = k.echelle
            ..pan = k.pan;
        }
        _caseCommune = _cases[_cle(vues.first)];
      } else {
        _propres.clear();
        _cases.clear();
        for (final v in vues) {
          _propres[_cle(v)] = Cadrage(_commun.echelle, _commun.pan);
          if (_caseCommune != null) _cases[_cle(v)] = _caseCommune!;
        }
      }
      c.niveauxSynchro = lie;
    });
  }

  Widget _dessin(Pal p, CoucheNiveau k) {
    final cle = _cle(k);
    return LayoutBuilder(builder: (context, cons) {
      _cadrer(cle, cons.biggest);
      final cadre = _cadre(cle);
      T ici<T>(T Function() f) {
        _dernier = cle;
        return c.avecCadrage(cadre, f);
      }

      return Listener(
        key: ValueKey('niveau-dessin-$cle'),
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            ici(() => c.zoomAutour(e.localPosition, e.scrollDelta.dy > 0 ? 0.9 : 1.1));
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: () => _ajuster(cadre, cons.biggest),
          onTapUp: (d) => widget.surToucher?.call(ici(() => c.versMonde(d.localPosition)), k),
          onLongPressStart: (d) => widget.surToucherLong?.call(ici(() => c.versMonde(d.localPosition)), k),
          onScaleStart: (d) {
            _focal = d.localFocalPoint;
            _zoom = 1;
          },
          onScaleUpdate: (d) {
            final f = _focal;
            ici(() {
              if (f != null) c.deplacerVue(d.localFocalPoint - f);
              if (d.pointerCount >= 2 && d.scale > 0) {
                c.zoomAutour(d.localFocalPoint, d.scale / _zoom);
                _zoom = d.scale;
              }
            });
            _focal = d.localFocalPoint;
          },
          child: Stack(fit: StackFit.expand, children: [
            RepaintBoundary(
                child: ClipRect(
                    child: CustomPaint(painter: LayoutPainter(c, lectureSeule: true, couche: k, cadrage: cadre)))),
            if (widget.trains)
              IgnorePointer(
                  child: RepaintBoundary(
                      child: ClipRect(child: CustomPaint(painter: TrainsPainter(c, couche: k, cadrage: cadre))))),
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

  /// Retour, niveaux à montrer et déplacement lié.
  Widget _barre(Pal p, List<CoucheNiveau> couches, List<CoucheNiveau> vues) {
    return Container(
      color: p.surface,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.tonal(
              key: const ValueKey('fermer-niveaux'),
              onPressed: widget.onFermer,
              child: const Text('Réunir les niveaux'),
            ),
            for (final k in couches)
              FilterChip(
                key: ValueKey('niveau-puce-${_cle(k)}'),
                label: Text('${_cle(k)} mm'),
                selected: vues.contains(k),
                // Au moins un niveau reste affiché.
                onSelected: vues.length == 1 && vues.contains(k)
                    ? null
                    : (v) => setState(() => v ? c.niveauxCaches.remove(_cle(k)) : c.niveauxCaches.add(_cle(k))),
              ),
            FilterChip(
              key: const ValueKey('niveaux-synchro'),
              avatar: Icon(c.niveauxSynchro ? Icons.link : Icons.link_off, size: 18),
              showCheckmark: false,
              label: const Text('Déplacement lié'),
              selected: c.niveauxSynchro,
              onSelected: (v) => _lier(v, vues),
            ),
          ]),
    );
  }

  @override
  Widget build(BuildContext context) {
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
        var vues = [for (final k in couches) if (!c.niveauxCaches.contains(_cle(k))) k];
        if (vues.isEmpty) vues = couches;
        return ColoredBox(
          color: p.bordureForte,
          child: Column(children: [
            _barre(p, couches, vues),
            const SizedBox(height: 2),
            Expanded(
              child: LayoutBuilder(builder: (context, cons) {
                final col = _colonnes(vues.length, cons.biggest);
                final lignes = (vues.length / col).ceil();
                return Column(children: [
                  for (var i = 0; i < lignes; i++) ...[
                    if (i > 0) const SizedBox(height: 2),
                    Expanded(
                      child: Row(children: [
                        for (var j = 0; j < col; j++) ...[
                          if (j > 0) const SizedBox(width: 2),
                          Expanded(
                            child: i * col + j < vues.length
                                ? _dessin(p, vues[i * col + j])
                                : ColoredBox(color: p.canvas),
                          ),
                        ],
                      ]),
                    ),
                  ],
                ]);
              }),
            ),
          ]),
        );
      },
    );
  }
}
