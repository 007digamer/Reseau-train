import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_canvas.dart';
import '../editor/editor_controller.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';

/// Onglet Simulation, plein écran : aucune barre ; plan en lecture seule
/// (déplacer / zoomer). Sortie discrète en haut à gauche, Échap ou retour.
/// Le moteur de simulation arrive en V2.
class SimulationView extends StatefulWidget {
  const SimulationView({super.key, required this.c, required this.onQuitter});
  final EditorController c;
  final VoidCallback onQuitter;

  @override
  State<SimulationView> createState() => _SimulationViewState();
}

class _SimulationViewState extends State<SimulationView> {
  final FocusNode _focus = FocusNode(debugLabel: 'simulation');

  @override
  void initState() {
    super.initState();
    // Prend le focus clavier à la conception (Échap = quitter).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final c = widget.c;
    final onQuitter = widget.onQuitter;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onQuitter},
      child: Focus(
        focusNode: _focus,
        child: Stack(children: [
          Positioned.fill(child: EditorCanvas(c: c, lectureSeule: true)),
          Positioned(
            left: 10,
            top: 10,
            child: Tooltip(
              message: 'Quitter la simulation (Échap)',
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: onQuitter,
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.surface.withAlpha(0xB0),
                    shape: BoxShape.circle,
                    border: Border.all(color: p.bordure),
                  ),
                  child: IconeFine(Ic.reduire, taille: 16, couleur: p.texteDoux),
                ),
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 10,
            child: IgnorePointer(
              child: Text('Simulation — V2',
                  style: TextStyle(fontSize: 11, color: p.texteFaible, letterSpacing: 0.4)),
            ),
          ),
        ]),
      ),
    );
  }
}
