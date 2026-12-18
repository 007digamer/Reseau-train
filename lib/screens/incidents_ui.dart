// V5.8 : bandeau des incidents (liaison coupée, ILS manqué, deux trains dans
// un canton…). Chaque carte dit ce qui s'est passé et propose les gestes.
import 'package:flutter/material.dart';

import '../logic/incidents.dart';
import '../logic/sim_session.dart';
import '../theme/theme.dart';

class BandeauIncidents extends StatelessWidget {
  const BandeauIncidents({super.key, required this.session, this.grand = false});
  final SimSession session;

  /// Mode invité : textes et boutons plus grands.
  final bool grand;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final liste = session.incidents;
          if (liste.isEmpty) return const SizedBox.shrink();
          return ConstrainedBox(
            constraints: BoxConstraints(maxWidth: grand ? 680 : 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final i in liste.take(3)) _carte(context, i),
              if (liste.length > 3)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('+ ${liste.length - 3} autre(s)', style: TextStyle(fontSize: grand ? 14 : 12)),
                ),
            ]),
          );
        },
      );

  Widget _carte(BuildContext context, Incident i) {
    final p = Pal.of(context);
    final couleur = switch (i.gravite) {
      GraviteIncident.arret => p.danger,
      GraviteIncident.attention => p.attention,
      GraviteIncident.info => p.accent,
    };
    final icone = switch (i.gravite) {
      GraviteIncident.arret => Icons.error_outline,
      GraviteIncident.attention => Icons.warning_amber_rounded,
      GraviteIncident.info => Icons.info_outline,
    };
    final t = grand ? 16.0 : 13.5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        key: ValueKey('incident-${i.cle}'),
        color: p.surface,
        elevation: 5,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: couleur, width: 1.5)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icone, color: couleur, size: grand ? 28 : 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.titre, style: TextStyle(fontSize: t, fontWeight: FontWeight.w700, color: p.texte)),
                  if (i.detail.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(i.detail, style: TextStyle(fontSize: t - 1.5, color: p.texteDoux)),
                    ),
                ]),
              ),
              IconButton(
                key: ValueKey('incident-fermer-${i.cle}'),
                tooltip: 'Fermer',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => session.ecarterIncident(i.cle),
              ),
            ]),
            if (i.actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final a in i.actions)
                    grand
                        ? FilledButton.tonal(onPressed: () => session.executerAction(i, a), child: Text(a.libelle))
                        : TextButton(onPressed: () => session.executerAction(i, a), child: Text(a.libelle)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
