import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/sim_session.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'scene3d.dart';

/// Vue 3D de la simulation : orbite (1 doigt / souris), déplacement et zoom
/// (2 doigts, molette), exagération verticale pour voir les pentes.
class Vue3D extends StatefulWidget {
  const Vue3D({super.key, required this.c, required this.session});
  final EditorController c;
  final SimSession session;

  @override
  State<Vue3D> createState() => _Vue3DState();
}

class _Vue3DState extends State<Vue3D> {
  final Camera3D cam = Camera3D();
  Scene3D? _scene;
  double _exag = 1;
  bool _modeDeplacer = false;
  bool _cadre = false;
  double _echellePrec = 1;
  double _focale = 800;

  @override
  void initState() {
    super.initState();
    widget.c.addListener(_planModifie);
  }

  @override
  void dispose() {
    widget.c.removeListener(_planModifie);
    super.dispose();
  }

  void _planModifie() {
    _scene = null;
  }

  Scene3D _obtenir() {
    var s = _scene;
    if (s == null) {
      final c = widget.c;
      s = Scene3D.construire(c.layout, c.def, c.topo, exag: _exag);
      _scene = s;
      if (!_cadre) {
        cam.cadrer(s.emprise, s.hMax);
        _cadre = true;
      }
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final c = widget.c;
    final scene = _obtenir();
    return Stack(children: [
      Positioned.fill(
        child: LayoutBuilder(builder: (context, box) {
          _focale = math.min(box.maxWidth, box.maxHeight) * 1.3;
          return Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                setState(() => cam.zoom(e.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12));
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) => _echellePrec = 1,
              onScaleUpdate: (d) {
                setState(() {
                  if (d.pointerCount >= 2) {
                    if (_echellePrec > 0) cam.zoom(d.scale / _echellePrec);
                    _echellePrec = d.scale;
                    cam.deplace(d.focalPointDelta.dx, d.focalPointDelta.dy, _focale);
                  } else if (_modeDeplacer) {
                    cam.deplace(d.focalPointDelta.dx, d.focalPointDelta.dy, _focale);
                  } else {
                    cam.orbite(d.focalPointDelta.dx, d.focalPointDelta.dy);
                  }
                });
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.session, c]),
                builder: (context, _) => CustomPaint(
                  size: Size.infinite,
                  painter: Peintre3D(
                    scene: _obtenir(),
                    cam: cam,
                    couleurSegment: widget.session.couleurSegment,
                    fond: p.canvas,
                    trains: construireTrains(c.layout, c.def, _exag),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
      Positioned(
        right: 12,
        top: 12,
        child: Column(children: [
          _Bouton(Ic.plus, 'Zoom +', () => setState(() => cam.zoom(1.25))),
          _Bouton(Ic.moins, 'Zoom −', () => setState(() => cam.zoom(0.8))),
          _Bouton(_modeDeplacer ? Ic.deplacer : Ic.retourner,
              _modeDeplacer ? 'Un doigt : déplacer (toucher pour orbiter)' : 'Un doigt : orbiter (toucher pour déplacer)',
              () => setState(() => _modeDeplacer = !_modeDeplacer),
              actif: _modeDeplacer),
          _Bouton(Ic.ajuster, 'Recentrer', () => setState(() => cam.cadrer(scene.emprise, scene.hMax))),
          Tooltip(
            message: 'Exagération verticale des altitudes',
            child: InkWell(
              onTap: () => setState(() {
                _exag = _exag >= 5 ? 1 : (_exag >= 3 ? 5 : (_exag >= 2 ? 3 : 2));
                _scene = null;
              }),
              child: Container(
                width: 36,
                height: 30,
                margin: const EdgeInsets.only(top: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.surface.withAlpha(0xC0),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _exag > 1 ? p.accent : p.bordure),
                ),
                child: Text('×${_exag.toStringAsFixed(0)}',
                    style: TextStyle(fontSize: 12, color: p.texteDoux)),
              ),
            ),
          ),
        ]),
      ),
      Positioned(
        left: 14,
        bottom: 10,
        child: IgnorePointer(
          child: Text('3D — glisser : orbite · deux doigts : zoom / déplacement',
              style: TextStyle(fontSize: 11, color: p.texteFaible)),
        ),
      ),
    ]);
  }
}

class _Bouton extends StatelessWidget {
  const _Bouton(this.icone, this.aide, this.onTap, {this.actif = false});
  final Ic icone;
  final String aide;
  final VoidCallback onTap;
  final bool actif;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Tooltip(
      message: aide,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 36,
          height: 36,
          margin: const EdgeInsets.only(bottom: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.surface.withAlpha(0xC0),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: actif ? p.accent : p.bordure),
          ),
          child: IconeFine(icone, taille: 18, couleur: actif ? p.accent : p.texteDoux),
        ),
      ),
    );
  }
}
