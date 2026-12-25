import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../model/layout.dart';
import '../logic/sim_session.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'scene3d.dart';

/// Vue 3D de la simulation : orbite (1 doigt / clic gauche), déplacement et
/// zoom (2 doigts, clic droit, molette), double toucher = recentrer.
/// [epuree] : plein écran, sans aucun bouton propre à la vue.
class Vue3D extends StatefulWidget {
  const Vue3D({super.key, required this.c, required this.session, this.epuree = false, this.surAppareilLong});
  final EditorController c;
  final SimSession session;
  final bool epuree;

  /// Appui long sur un aiguillage ou une plaque tournante.
  final ValueChanged<RailInstance>? surAppareilLong;

  @override
  State<Vue3D> createState() => _Vue3DState();
}

class _Vue3DState extends State<Vue3D> {
  Scene3D? _scene;
  bool _modeDeplacer = false;
  bool _clicDroit = false;
  double _echellePrec = 1;
  Size _taille = Size.zero;
  int _revision = 0;
  final CacheProjection _cache = CacheProjection();
  bool _enMouvement = false;
  Timer? _finMolette;

  Camera3D get cam => widget.session.camera3d;

  @override
  void initState() {
    super.initState();
    _revision = widget.c.revision;
    widget.c.addListener(_planModifie);
  }

  @override
  void dispose() {
    widget.c.removeListener(_planModifie);
    _finMolette?.cancel();
    super.dispose();
  }

  /// Le maillage n'est reconstruit que si le plan a vraiment changé (pas pour
  /// un cadrage ou une ligne mise en avant).
  void _planModifie() {
    if (_revision == widget.c.revision) return;
    _revision = widget.c.revision;
    _scene = null;
  }

  Scene3D _obtenir() => _scene ??= Scene3D.construire(widget.c.layout, widget.c.def, widget.c.topo,
      exag: widget.session.exagerationZ);

  void _recentrer() => setState(() => cam.cadrer(_obtenir().reperes, _taille));

  /// Cadrage automatique tant que l'utilisateur n'a pas bougé la caméra.
  void _cadrerSiBesoin(Size s) {
    _taille = s;
    if (cam.tailleCadrage == null || (!cam.manuelle && cam.tailleCadrage != s)) {
      cam.cadrer(_obtenir().reperes, s, reinitAngles: cam.tailleCadrage == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final c = widget.c;
    return Stack(children: [
      Positioned.fill(
        child: LayoutBuilder(builder: (context, box) {
          _cadrerSiBesoin(box.biggest);
          return Listener(
            onPointerDown: (e) => _clicDroit = e.kind == PointerDeviceKind.mouse &&
                (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0,
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                setState(() {
                  _enMouvement = true;
                  cam.zoom(e.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12);
                });
                _finMolette?.cancel();
                _finMolette = Timer(const Duration(milliseconds: 180), () {
                  if (mounted) setState(() => _enMouvement = false);
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _recentrer,
              onTapUp: (d) => c.isolerLigne(ligneSousEcran(c.layout, c.def, c.topo, cam, _taille, d.localPosition,
                  exag: widget.session.exagerationZ)),
              onLongPressStart: widget.surAppareilLong == null
                  ? null
                  : (d) {
                      final r = appareilSousEcran(c.layout, c.def, cam, _taille, d.localPosition,
                          exag: widget.session.exagerationZ);
                      if (r != null) widget.surAppareilLong!(r);
                    },
              onScaleStart: (_) => _echellePrec = 1,
              onScaleEnd: (_) => setState(() => _enMouvement = false),
              onScaleUpdate: (d) {
                setState(() {
                  _enMouvement = true;
                  final f = Camera3D.focale(_taille);
                  if (d.pointerCount >= 2) {
                    if (_echellePrec > 0) cam.zoom(d.scale / _echellePrec);
                    _echellePrec = d.scale;
                    cam.deplace(d.focalPointDelta.dx, d.focalPointDelta.dy, f);
                  } else if (_modeDeplacer || _clicDroit) {
                    cam.deplace(d.focalPointDelta.dx, d.focalPointDelta.dy, f);
                  } else {
                    cam.orbite(d.focalPointDelta.dx, d.focalPointDelta.dy);
                  }
                });
              },
              child: RepaintBoundary(
                child: ListenableBuilder(
                listenable: Listenable.merge([widget.session, c, c.trainsChange]),
                builder: (context, _) => CustomPaint(
                  size: Size.infinite,
                  painter: Peintre3D(
                    cache: _cache,
                    enMouvement: _enMouvement,
                    scene: _obtenir(),
                    cam: cam,
                    couleurSegment: widget.session.couleurSegment,
                    fond: p.canvas,
                    estompe: c.ligneIsolee == null ? null : c.segmentEstompe,
                    trains: construireTrains(c.layout, c.def, widget.session.exagerationZ,
                        trains: c.suivi.actifs(c.layout),
                        voie: c.planVoie,
                        etat: widget.session.etatRail,
                        profil: ProfilZ(c.layout, c.def, c.topo),
                        fermes: c.passagesFermes,
                        couleursFeux: c.couleursFeux),
                  ),
                ),
              ),
              ),
            ),
          );
        }),
      ),
      if (!widget.epuree)
        Positioned(
          right: 12,
          top: 12,
          child: Column(children: [
            _Bouton(Ic.plus, 'Zoom +', () => setState(() => cam.zoom(1.25))),
            _Bouton(Ic.moins, 'Zoom −', () => setState(() => cam.zoom(0.8))),
            _Bouton(
                _modeDeplacer ? Ic.deplacer : Ic.retourner,
                _modeDeplacer
                    ? 'Un doigt : déplacer (toucher pour orbiter)'
                    : 'Un doigt : orbiter (toucher pour déplacer)',
                () => setState(() => _modeDeplacer = !_modeDeplacer),
                actif: _modeDeplacer),
            _Bouton(Ic.ajuster, 'Recentrer', _recentrer),
            Tooltip(
              message: 'Exagération verticale des altitudes',
              child: InkWell(
                onTap: () => setState(() {
                  final e = widget.session.exagerationZ;
                  widget.session.exagerationZ = e >= 5 ? 1 : (e >= 3 ? 5 : (e >= 2 ? 3 : 2));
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
                    border:
                        Border.all(color: widget.session.exagerationZ > 1 ? p.accent : p.bordure),
                  ),
                  child: Text('×${widget.session.exagerationZ.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 12, color: p.texteDoux)),
                ),
              ),
            ),
          ]),
        ),
      if (!widget.epuree)
        Positioned(
          left: 14,
          bottom: 10,
          child: IgnorePointer(
            child: Text(
                '3D — glisser : orbite · deux doigts : zoom / déplacement · double toucher : recentrer'
                '${widget.surAppareilLong == null ? '' : ' · appui long : aiguillage'}',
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
