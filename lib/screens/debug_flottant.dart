// V4.6 : la fenêtre de débogage flotte au-dessus de tous les écrans (et des
// dialogues) tant qu'elle est activée. Déplaçable par son en-tête,
// redimensionnable par le coin, réductible en pastille.
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../services/liaison.dart';
import '../services/reglages.dart';
import '../theme/theme.dart';
import '../tutoriel/guide_flottant.dart';
import '../tutoriel/visite.dart';
import 'debug_liaison.dart';

/// À passer à `MaterialApp.builder`.
Widget coucheDebug(BuildContext context, Widget? enfant) => Stack(children: [
      Positioned.fill(child: enfant ?? const SizedBox.shrink()),
      // V5.7 : guide complet, sous la fenêtre de débogage.
      Positioned.fill(child: coucheGuide()),
      Positioned.fill(
        child: ValueListenableBuilder<bool>(
          valueListenable: debugVisible,
          builder: (context, visible, _) => visible ? const _Flottante() : const SizedBox.shrink(),
        ),
      ),
      // V5.7 : visites guidées, tout au-dessus.
      Positioned.fill(child: coucheVisite()),
    ]);

class _Flottante extends StatefulWidget {
  const _Flottante();
  @override
  State<_Flottante> createState() => _FlottanteState();
}

class _FlottanteState extends State<_Flottante> {
  // Conservés d'une ouverture à l'autre.
  static Offset? _position;
  static Size _taille = const Size(580, 320);
  bool _reduite = false;

  // Le champ de saisie et les infobulles exigent un Overlay.
  late final OverlayEntry _entree = OverlayEntry(builder: _contenu);

  void _maj(VoidCallback f) {
    f();
    _entree.markNeedsBuild();
  }

  Widget _contenu(BuildContext context) {
    final p = Pal.of(context);
    final mq = MediaQuery.of(context);
    final ecran = Size(mq.size.width, mq.size.height - mq.viewInsets.bottom);
    final l = _taille.width.clamp(300.0, (ecran.width - 8).clamp(300.0, double.infinity));
    final h = _taille.height.clamp(200.0, (ecran.height - 8).clamp(200.0, double.infinity));
    final largeur = _reduite ? 150.0 : l;
    final hauteur = _reduite ? 44.0 : h;
    final voulue = _position ?? Offset(ecran.width - l - 80, ecran.height - h - 70);
    final x = voulue.dx.clamp(0.0, (ecran.width - largeur).clamp(0.0, double.infinity));
    final y = voulue.dy.clamp(0.0, (ecran.height - hauteur).clamp(0.0, double.infinity));
    // Cumul sur la valeur courante (pas sur celle du dernier rendu) : plusieurs
    // événements de doigt peuvent arriver entre deux rendus.
    void glisser(Offset d) => _maj(() => _position = (_position ?? Offset(x, y)) + d);
    return Stack(children: [
      Positioned(
        left: x,
        top: y,
        width: largeur,
        height: hauteur,
        child: _reduite
            ? GestureDetector(
                dragStartBehavior: DragStartBehavior.down,
                onPanUpdate: (d) => glisser(d.delta),
                child: FilledButton(
                    key: const ValueKey('debug-agrandir'),
                    onPressed: () => _maj(() => _reduite = false),
                    child: const Text('Débogage')),
              )
            : Stack(children: [
                Positioned.fill(
                  child: DebugLiaison(
                    liaison: Liaison.instance,
                    remplir: true,
                    onGlisser: glisser,
                    onReduire: () => _maj(() => _reduite = true),
                    onFermer: () => debugVisible.value = false,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    key: const ValueKey('debug-redimensionner'),
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onPanUpdate: (d) => _maj(() {
                      _position ??= Offset(x, y);
                      _taille = Size(_taille.width + d.delta.dx, _taille.height + d.delta.dy);
                    }),
                    child: Icon(Icons.south_east, size: 18, color: p.texteFaible),
                  ),
                ),
              ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entree]);
}
