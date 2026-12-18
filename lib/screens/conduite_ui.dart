// V5.8 : réglages de la conduite à la main (progressivité, ralentissements en
// courbe et en gare, sécurité si un train est perdu).
import 'package:flutter/material.dart';

import '../logic/sim_session.dart';

Future<void> dialogueConduite(BuildContext context, SimSession s) async {
  final r = s.conduite;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) {
        void change(VoidCallback f) {
          s.c.noter(f);
          maj(() {});
        }

        Widget curseur(String nom, double v, double min, double max, int div, String Function(double) txt,
                ValueChanged<double> onChanged,
                {bool actif = true}) =>
            Row(children: [
              SizedBox(width: 120, child: Text(nom, style: const TextStyle(fontSize: 13))),
              Expanded(
                child: Slider(
                  value: v.clamp(min, max).toDouble(),
                  min: min,
                  max: max,
                  divisions: div,
                  onChanged: actif ? (x) => change(() => onChanged(x)) : null,
                ),
              ),
              SizedBox(width: 64, child: Text(txt(v), style: const TextStyle(fontSize: 12))),
            ]);

        return AlertDialog(
          title: const Text('Conduite'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  key: const ValueKey('conduite-progressive'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Accélération et freinage progressifs'),
                  subtitle: const Text(
                      'Les trains démarrent et s\'arrêtent en douceur. La progressivité se règle par train (fiche du train) '
                      'ou pour tous dans le mode auto. Changer de sens à pleine vitesse ralentit d\'abord jusqu\'à l\'arrêt.'),
                  value: r.progressive,
                  onChanged: (v) => change(() => r.progressive = v),
                ),
                const Divider(),
                SwitchListTile(
                  key: const ValueKey('conduite-courbes'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ralentir dans les courbes'),
                  subtitle: const Text('Courbes et aiguillages déviés, un peu avant d\'y entrer.'),
                  value: r.ralentirCourbes,
                  onChanged: (v) => change(() => r.ralentirCourbes = v),
                ),
                curseur('Puissance', r.facteurCourbe, 0.3, 1, 14, (v) => '${(v * 100).round()} %',
                    (v) => r.facteurCourbe = v,
                    actif: r.ralentirCourbes),
                SwitchListTile(
                  key: const ValueKey('conduite-gares'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ralentir à l\'approche des gares'),
                  value: r.ralentirGares,
                  onChanged: (v) => change(() => r.ralentirGares = v),
                ),
                curseur('Puissance', r.facteurGare, 0.3, 1, 14, (v) => '${(v * 100).round()} %', (v) => r.facteurGare = v,
                    actif: r.ralentirGares),
                curseur('Distance', r.distanceGareMm, 100, 1000, 18, (v) => '${v.round()} mm', (v) => r.distanceGareMm = v,
                    actif: r.ralentirGares),
                const Divider(),
                SwitchListTile(
                  key: const ValueKey('conduite-incertain'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Arrêter un train dont la position est perdue'),
                  subtitle: const Text('Un ILS n\'a pas vu passer le train : la section s\'arrête après ce délai.'),
                  value: r.arretSiIncertain,
                  onChanged: (v) => change(() => r.arretSiIncertain = v),
                ),
                curseur('Délai', r.delaiIncertainS, 2, 30, 14, (v) => '${v.round()} s', (v) => r.delaiIncertainS = v,
                    actif: r.arretSiIncertain),
                const Text(
                  'Un ralentissement ne descend jamais sous 20 % (en dessous, la loco cale), sauf si la puissance demandée est plus basse.',
                  style: TextStyle(fontSize: 12),
                ),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        );
      },
    ),
  );
}
