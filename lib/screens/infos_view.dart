import 'package:flutter/material.dart';

import '../theme/icones.dart';
import '../theme/theme.dart';

/// Onglet Infos : fiche d'un train lue depuis un tag NFC.
/// Indépendant du plan et de la simulation. Pas encore développé
/// (lecture NFC et fiches train : version ultérieure).
class InfosView extends StatelessWidget {
  const InfosView({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 96,
              height: 96,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: p.bordure),
              ),
              child: IconeFine(Ic.nfc, taille: 40, couleur: p.texteFaible, epaisseur: 1.2),
            ),
            const SizedBox(height: 24),
            Text('Approcher un train',
                style: t.titleLarge?.copyWith(fontFamily: kPoliceTitres)),
            const SizedBox(height: 10),
            Text(
              'Le tag NFC placé sous le train ouvrira sa fiche : modèle, référence, '
              'notes d\'entretien.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.texteDoux, height: 1.5),
            ),
            const SizedBox(height: 20),
            Text('À venir', style: TextStyle(fontSize: 12, color: p.texteFaible)),
          ]),
        ),
      ),
    );
  }
}
