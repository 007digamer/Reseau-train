// V4 : choix de la ligne mise en avant en simulation (plan et 3D). Une ligne
// est une section alimentée, celle que commande un curseur de traction.
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../services/reglages.dart';
import '../theme/theme.dart';

class BarreLignes extends StatelessWidget {
  const BarreLignes({super.key, required this.c});
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c, selectionLignes]),
      builder: (context, _) {
        final lignes = [
          for (final s in c.layout.sections)
            if (c.topo.sectionsAlimentees.contains(s.id)) s
        ];
        if (lignes.isEmpty) return const SizedBox.shrink();
        Widget pastille(String cle, String texte, bool actif, VoidCallback onTap, [Color? couleur]) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Material(
                key: ValueKey(cle),
                color: actif ? p.accentDoux : p.surface.withAlpha(0xD0),
                shape: StadiumBorder(side: BorderSide(color: actif ? p.accent : p.bordureForte, width: actif ? 2 : 1)),
                elevation: 3,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (couleur != null) ...[
                        Container(width: 11, height: 11, decoration: BoxDecoration(color: couleur, shape: BoxShape.circle)),
                        const SizedBox(width: 7),
                      ],
                      Text(texte, style: TextStyle(fontSize: 13, color: p.texte)),
                    ]),
                  ),
                ),
              ),
            );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            pastille('ligne-selection', selectionLignes.value ? 'Surlignage : oui' : 'Surlignage : non',
                false, () {
              final v = !selectionLignes.value;
              reglerSelectionLignes(v);
              if (!v) c.isolerLigne(null);
            }),
            if (selectionLignes.value && lignes.length > 1) pastille('ligne-toutes', 'Toutes', c.ligneIsolee == null, () => c.isolerLigne(null)),
            if (selectionLignes.value && lignes.length > 1)
              for (final s in lignes)
                pastille('ligne-${s.id}', s.nom, c.ligneIsolee == s.id, () => c.isolerLigne(s.id),
                  c.couleurSection(s.id).withAlpha(255)),
          ]),
        );
      },
    );
  }
}
