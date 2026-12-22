import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/layout.dart';
import '../model/track_def.dart';
import '../theme/theme.dart';
import 'editor_controller.dart';
import 'layout_painter.dart';
import 'trains_painter.dart';

/// Zone de dessin.
/// Tactile : 1 doigt (sélection / déplacement / rectangle), 2 doigts (zoom,
/// ou rotation sur la sélection), appui long (multi-sélection).
/// Souris : molette = zoom, clic droit ou milieu glissé = déplacer la vue,
/// Maj/Ctrl + clic = ajouter/retirer de la sélection.
/// Clavier : Ctrl+Z / Ctrl+Y, Suppr, R / Maj+R (±15°), [ ] (±1°),
/// flèches (±1 mm, Maj ±10 mm), Ctrl+A, Ctrl+D, Échap, Alt maintenu =
/// aimantation suspendue.
class EditorCanvas extends StatefulWidget {
  const EditorCanvas(
      {super.key,
      required this.c,
      this.lectureSeule = false,
      this.surAppareilLong,
      this.surToucher,
      this.surToucherLong});
  final EditorController c;

  /// Simulation : vue seule (déplacer / zoomer), aucune modification.
  final bool lectureSeule;

  /// Simulation : appui long sur un aiguillage ou une plaque tournante.
  final ValueChanged<RailInstance>? surAppareilLong;

  /// Simulation : toucher / appui long interceptés (feux). Vrai = traité.
  final bool Function(Offset monde)? surToucher;
  final bool Function(Offset monde)? surToucherLong;

  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> {
  final GlobalKey _cle = GlobalKey();
  final FocusNode _focus = FocusNode(debugLabel: 'canvas');
  bool _panSouris = false; // clic droit / milieu en cours
  Offset? _dernierFocal;
  double _derniereEchelle = 1;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  bool get _ajout {
    final hk = HardwareKeyboard.instance;
    return hk.isShiftPressed || hk.isControlPressed || hk.isMetaPressed;
  }

  KeyEventResult _clavier(FocusNode n, KeyEvent e) {
    final c = widget.c;
    final k = e.logicalKey;
    final alt = k == LogicalKeyboardKey.altLeft || k == LogicalKeyboardKey.altRight;
    if (alt) {
      if (!widget.lectureSeule) c.suspendreAimantation(e is! KeyUpEvent);
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (widget.lectureSeule) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;
    final ctrl = hk.isControlPressed || hk.isMetaPressed;
    final maj = hk.isShiftPressed;
    final pas = maj ? 10.0 : 1.0;
    if (ctrl && k == LogicalKeyboardKey.keyZ) {
      maj ? c.retablir() : c.annuler();
    } else if (ctrl && k == LogicalKeyboardKey.keyY) {
      c.retablir();
    } else if (ctrl && k == LogicalKeyboardKey.keyA) {
      c.selectionnerTout();
    } else if (ctrl && k == LogicalKeyboardKey.keyD) {
      c.dupliquerSelection();
    } else if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      c.supprimer();
    } else if (k == LogicalKeyboardKey.keyR) {
      c.tournerSelection(maj ? -15.0 : 15.0);
    } else if (k == LogicalKeyboardKey.bracketLeft) {
      c.tournerSelection(-1);
    } else if (k == LogicalKeyboardKey.bracketRight) {
      c.tournerSelection(1);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      c.decalerSelection(-pas, 0);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      c.decalerSelection(pas, 0);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      c.decalerSelection(0, -pas);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      c.decalerSelection(0, pas);
    } else if (k == LogicalKeyboardKey.escape) {
      if (c.multiSelection) {
        c.quitterMultiSelection();
      } else {
        c.toutDeselectionner();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // --- Lecture seule : déplacer / zoomer uniquement ---
  void _vueDebut(ScaleStartDetails d) {
    _dernierFocal = d.localFocalPoint;
    _derniereEchelle = 1;
  }

  void _vueMaj(ScaleUpdateDetails d) {
    final c = widget.c;
    final f = _dernierFocal;
    if (f != null) c.deplacerVue(d.localFocalPoint - f);
    if (d.pointerCount >= 2 && d.scale > 0) {
      c.zoomAutour(d.localFocalPoint, d.scale / _derniereEchelle);
      _derniereEchelle = d.scale;
    }
    _dernierFocal = d.localFocalPoint;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    c.pal = Pal.of(context);
    final lecture = widget.lectureSeule;
    return LayoutBuilder(builder: (context, cons) {
      c.definirTaille(cons.biggest);
      // ClipRect : le plan ne déborde jamais sur les barres voisines.
      final dessin = ClipRect(
        child: CustomPaint(
          painter: LayoutPainter(c, lectureSeule: lecture),
          size: Size.infinite,
        ),
      );
      // V5 : les trains roulent sur leur propre couche.
      final avecTrains = Stack(fit: StackFit.expand, children: [
        RepaintBoundary(child: dessin),
        if (lecture)
          IgnorePointer(
              child: RepaintBoundary(child: ClipRect(child: CustomPaint(painter: TrainsPainter(c), size: Size.infinite)))),
      ]);
      final gestes = lecture
          ? GestureDetector(
              key: _cle,
              behavior: HitTestBehavior.opaque,
              onDoubleTap: c.ajusterVue,
              // V4 : toucher une voie met sa ligne en avant ; à côté = tout voir.
              onTapUp: (d) {
                final m = c.versMonde(d.localPosition);
                if (widget.surToucher?.call(m) ?? false) return;
                c.isolerLigne(c.ligneSous(m));
              },
              onLongPressStart: widget.surAppareilLong == null
                  ? null
                  : (d) {
                      final m = c.versMonde(d.localPosition);
                      if (widget.surToucherLong?.call(m) ?? false) return;
                      final r = c.appareilSous(m);
                      if (r != null) widget.surAppareilLong!(r);
                    },
              onScaleStart: (d) {
                if (!_panSouris) _vueDebut(d);
              },
              onScaleUpdate: (d) {
                if (!_panSouris) _vueMaj(d);
              },
              child: avecTrains,
            )
          : DragTarget<TrackDef>(
              onAcceptWithDetails: (details) {
                final box = _cle.currentContext?.findRenderObject() as RenderBox?;
                if (box == null) return;
                final local = box.globalToLocal(details.offset);
                c.ajouterPiece(details.data, monde: c.versMonde(local));
              },
              builder: (context, candidats, rejetes) => GestureDetector(
                key: _cle,
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  _focus.requestFocus();
                  c.tap(d.localPosition, ajout: _ajout);
                },
                onLongPressStart: (d) => c.appuiLong(d.localPosition),
                onScaleStart: (d) {
                  _focus.requestFocus();
                  if (_panSouris) return;
                  c.debutGeste(d.localFocalPoint, d.pointerCount, ajout: _ajout);
                },
                onScaleUpdate: (d) {
                  if (!_panSouris) c.majGeste(d);
                },
                onScaleEnd: (_) {
                  if (!_panSouris) c.finGeste();
                },
                child: dessin,
              ),
            );
      return Focus(
        focusNode: _focus,
        autofocus: !lecture,
        onKeyEvent: _clavier,
        onFocusChange: (f) {
          if (!f) c.suspendreAimantation(false);
        },
        child: Listener(
          onPointerDown: (e) {
            _panSouris = e.kind == PointerDeviceKind.mouse &&
                (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0;
            if (!_panSouris && !lecture) {
              c.posAppui = e.localPosition;
              c.pointeurBas();
            }
          },
          onPointerMove: (e) {
            if (_panSouris) c.deplacerVue(e.delta);
          },
          onPointerUp: (_) {
            if (!_panSouris && !lecture) c.pointeurHaut();
            _panSouris = false;
          },
          onPointerCancel: (_) {
            if (!_panSouris && !lecture) c.pointeurHaut();
            _panSouris = false;
          },
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              c.zoomAutour(e.localPosition, e.scrollDelta.dy > 0 ? 0.9 : 1.1);
            }
          },
          child: gestes,
        ),
      );
    });
  }
}
