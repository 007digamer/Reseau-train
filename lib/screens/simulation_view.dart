import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../blocs/blocs_view.dart';
import '../cablage/cablage_view.dart';
import '../editor/editor_canvas.dart';
import '../editor/editor_controller.dart';
import '../logic/sim_session.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../view3d/vue3d.dart';

enum ModeSimulation { plan, vue3d, cablage, blocs }

/// Onglet Simulation, plein écran : colonne d'icônes à gauche (quitter, plan
/// 2D, 3D, câblage, programmes), contenu plein écran à droite. Échap ou retour
/// pour quitter. Le moteur de programmes (blocs) tourne dans [SimSession].
class SimulationView extends StatefulWidget {
  const SimulationView({super.key, required this.c, required this.onQuitter});
  final EditorController c;
  final VoidCallback onQuitter;

  @override
  State<SimulationView> createState() => _SimulationViewState();
}

class _SimulationViewState extends State<SimulationView> {
  final FocusNode _focus = FocusNode(debugLabel: 'simulation');
  late final SimSession _session = SimSession(widget.c);
  ModeSimulation _mode = ModeSimulation.plan;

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
    _session.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _bouton(Pal p, Ic i, String aide, VoidCallback onTap, {bool actif = false, Color? couleur}) {
    return Tooltip(
      message: aide,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          margin: const EdgeInsets.only(bottom: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: actif ? p.accentDoux : p.surface.withAlpha(0xB0),
            shape: BoxShape.circle,
            border: Border.all(color: actif ? p.accent : p.bordure),
          ),
          child: IconeFine(i, taille: 18, couleur: couleur ?? (actif ? p.accent : p.texteDoux)),
        ),
      ),
    );
  }

  Widget _contenu() {
    final c = widget.c;
    switch (_mode) {
      case ModeSimulation.plan:
        return EditorCanvas(c: c, lectureSeule: true);
      case ModeSimulation.vue3d:
        return Vue3D(c: c, session: _session);
      case ModeSimulation.cablage:
        return CablageView(c: c);
      case ModeSimulation.blocs:
        return BlocsView(c: c, session: _session);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onQuitter},
      child: Focus(
        focusNode: _focus,
        child: Row(children: [
          Container(
            width: 54,
            color: p.fond,
            padding: const EdgeInsets.only(top: 10),
            child: Column(children: [
              _bouton(p, Ic.reduire, 'Quitter la simulation (Échap)', widget.onQuitter),
              const SizedBox(height: 8),
              _bouton(p, Ic.plan2d, 'Plan (vue de dessus)', () => setState(() => _mode = ModeSimulation.plan),
                  actif: _mode == ModeSimulation.plan),
              _bouton(p, Ic.cube, 'Vue 3D (altitudes, ponts, tunnels)',
                  () => setState(() => _mode = ModeSimulation.vue3d),
                  actif: _mode == ModeSimulation.vue3d),
              _bouton(p, Ic.fil, 'Câblage (vue de dessus)', () => setState(() => _mode = ModeSimulation.cablage),
                  actif: _mode == ModeSimulation.cablage),
              _bouton(p, Ic.blocs, 'Programmes par blocs', () => setState(() => _mode = ModeSimulation.blocs),
                  actif: _mode == ModeSimulation.blocs),
              const Spacer(),
              ListenableBuilder(
                listenable: _session,
                builder: (context, _) => _session.actif
                    ? _bouton(p, Ic.arret, 'Arrêter le programme', _session.arreter, couleur: p.danger)
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 4),
            ]),
          ),
          VerticalDivider(width: 1, color: p.bordure),
          Expanded(child: ClipRect(child: _contenu())),
        ]),
      ),
    );
  }
}
