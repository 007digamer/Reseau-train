// V4.6 : dialogues « Assistant de montage » et « Liste de matériel ».
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_controller.dart';
import '../logic/montage.dart';
import '../theme/theme.dart';

Future<void> dialogueMontage(BuildContext context, EditorController c) => showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: c,
        builder: (ctx, _) {
          final p = Pal.of(ctx);
          final etapes = etapesMontage(c.layout, c.def);
          final faits = etapes.where((e) => e.fil.monte).length;
          return AlertDialog(
            title: Text('Montage — $faits / ${etapes.length} fil(s)'),
            content: SizedBox(
              width: 560,
              height: 440,
              child: etapes.isEmpty
                  ? const Center(child: Text('Aucun fil : utilisez d\'abord le câblage « Auto ».'))
                  : Column(children: [
                      LinearProgressIndicator(value: faits / etapes.length),
                      Expanded(
                        child: ListView.builder(
                          itemCount: etapes.length,
                          itemBuilder: (_, i) {
                            final e = etapes[i];
                            final entete = i == 0 || etapes[i - 1].groupe != e.groupe;
                            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              if (entete)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(kGroupesMontage[e.groupe],
                                      style: TextStyle(fontWeight: FontWeight.w600, color: p.accent)),
                                ),
                              CheckboxListTile(
                                key: ValueKey('montage-${e.fil.id}'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                secondary: Icon(Icons.horizontal_rule, color: Color(e.fil.couleur), size: 28),
                                title: Text(e.texte,
                                    style: TextStyle(
                                        decoration: e.fil.monte ? TextDecoration.lineThrough : null,
                                        color: e.fil.monte ? p.texteFaible : p.texte)),
                                value: e.fil.monte,
                                onChanged: (v) => c.noter(() => e.fil.monte = v ?? false),
                              ),
                            ]);
                          },
                        ),
                      ),
                    ]),
            ),
            actions: [
              TextButton(
                  onPressed: faits == 0
                      ? null
                      : () => c.noter(() {
                            for (final f in c.layout.cablage.fils) {
                              f.monte = false;
                            }
                          }),
                  child: const Text('Tout décocher')),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
            ],
          );
        },
      ),
    );

Future<void> dialogueListeMateriel(BuildContext context, EditorController c) {
  final blocs = listeMateriel(c.layout, c.def, c.topo,
      (b) => positionBorneMontage(c.layout, c.def, b, c.poseEmplacement));
  final texte = [for (final b in blocs) '${b.titre}\n${b.lignes.map((l) => '- $l').join('\n')}'].join('\n\n');
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Liste de matériel électronique'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(child: SelectableText(texte.isEmpty ? 'Aucun composant dans le câblage.' : texte)),
      ),
      actions: [
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: texte)), child: const Text('Copier')),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
      ],
    ),
  );
}
