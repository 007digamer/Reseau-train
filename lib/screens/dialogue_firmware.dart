// Croquis à téléverser sur la carte pour le pilotage depuis l'application.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_controller.dart';
import '../logic/firmware.dart';
import '../services/storage.dart';
import '../theme/theme.dart';

Future<void> dialogueFirmware(BuildContext context, EditorController c, {bool nfc = false}) {
  final cartes = [
    for (final k in c.layout.cablage.composants)
      if (k.def?.estCarte ?? false) k
  ];
  var carte = cartes.isEmpty ? null : cartes.first.id;
  var avecNfc = nfc;
  var cible = c.layout.carteCible; // null = carte du câblage
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, maj) {
      final r = genererFirmware(c.layout, c.def, c.topo, carte: carte, cible: cible, nfc: avecNfc);
      final p = Pal.of(ctx);
      return AlertDialog(
        title: const Text('Croquis de pilotage'),
        content: SizedBox(
          width: 720,
          height: 480,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (cartes.length > 1)
                DropdownButton<String>(
                  value: carte,
                  items: [for (final k in cartes) DropdownMenuItem(value: k.id, child: Text(k.nom))],
                  onChanged: (v) => maj(() => carte = v),
                ),
              DropdownButton<String?>(
                key: const ValueKey('carte-cible'),
                value: cible,
                hint: const Text('Carte cible'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Carte du câblage')),
                  for (final e in kCartesCibles.entries) DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  c.definirCarteCible(v);
                  maj(() => cible = v);
                },
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Checkbox(value: avecNfc, onChanged: (v) => maj(() => avecNfc = v ?? false)),
                const Text('Avec lecteur NFC PN532'),
              ]),
            ]),
            if (!r.adapte)
              Container(
                key: const ValueKey('croquis-inadapte'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                    color: p.danger.withAlpha(30),
                    border: Border.all(color: p.danger),
                    borderRadius: BorderRadius.circular(8)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 90),
                  child: SingleChildScrollView(
                    child: Text('✖ Croquis inadapté à la carte cible — ne pas téléverser tel quel :\n• ${r.incompatibilites.join('\n• ')}',
                        style: TextStyle(fontSize: 12, color: p.danger)),
                  ),
                ),
              ),
            if (r.avertissements.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 80),
                child: SingleChildScrollView(
                  child: Text('⚠ ${r.avertissements.join('\n⚠ ')}',
                      style: TextStyle(fontSize: 12, color: p.attention)),
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(r.code, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: r.code)), child: const Text('Copier')),
          TextButton(
              onPressed: () => Storage.exporter('reseaux_pilotage.ino', r.code),
              child: const Text('Enregistrer…')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      );
    }),
  );
}
