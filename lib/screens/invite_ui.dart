// V5.9 : mode invité = la Simulation plein écran habituelle, sans la fenêtre de
// débogage, sans gestion des trains (onglets Trains et Carte du pilotage, mode
// auto réduit à marche / arrêt), sans édition. La sortie se fait dans la liste
// du bouton menu (en haut à droite) : appui long de 3 s sur « Quitter le mode
// invité », dont le texte se souligne peu à peu.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/sim_session.dart';
import '../theme/theme.dart';

const Duration kDureeSortieInvite = Duration(seconds: 3);

/// Ligne du menu : maintenir [duree] pour quitter le mode invité. Un simple
/// toucher ou un appui relâché trop tôt ne fait rien (le soulignement repart de zéro).
class LigneSortieInvite extends StatefulWidget {
  const LigneSortieInvite({super.key, required this.onSortir, this.duree = kDureeSortieInvite});
  final VoidCallback onSortir;
  final Duration duree;

  @override
  State<LigneSortieInvite> createState() => _LigneSortieInviteState();
}

class _LigneSortieInviteState extends State<LigneSortieInvite> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: widget.duree)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onSortir();
      }
    });

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Listener(
      key: const ValueKey('invite-sortie'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _anim.forward(from: 0),
      onPointerUp: (_) => _anim.reset(),
      onPointerCancel: (_) => _anim.reset(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Icon(Icons.lock_outline, size: 20, color: p.texteDoux),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Le soulignement avance de gauche à droite pendant l'appui, sur la largeur du texte.
                Stack(children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('Quitter le mode invité', style: TextStyle(fontSize: 14, color: p.texte)),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: _anim.value,
                        child: Container(key: const ValueKey('invite-souligne'), height: 2, color: p.accent),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 2),
                Text('maintenir ${widget.duree.inSeconds} secondes', style: TextStyle(fontSize: 11, color: p.texteFaible)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Mode auto pour un invité : seulement marche / arrêt (les réglages restent au propriétaire).
Future<void> dialogueAutoInvite(BuildContext context, SimSession s) {
  final messager = ScaffoldMessenger.maybeOf(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: s,
      builder: (ctx, _) => AlertDialog(
        title: const Text('Mode auto'),
        content: Text(s.modeAuto
            ? 'Les trains roulent tout seuls.'
            : 'Les trains posés sur le plan roulent tout seuls, comme réglé par le propriétaire du réseau.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
          FilledButton(
            key: const ValueKey('invite-auto'),
            onPressed: () {
              if (s.modeAuto) {
                s.arreterAuto();
                return;
              }
              final refus = s.demarrerAuto();
              if (refus != null) {
                messager?.clearSnackBars();
                messager?.showSnackBar(SnackBar(content: Text(refus)));
              }
            },
            child: Text(s.modeAuto ? 'Arrêter le mode auto' : 'Lancer le mode auto'),
          ),
        ],
      ),
    ),
  );
}
