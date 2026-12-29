// V6.7 — Choix proposés par « Ranger le câblage ».
import 'package:flutter/material.dart';

import '../theme/theme.dart';

Future<({bool composants, bool zones})?> dialogueRangement(BuildContext context, int manuels) {
  var composants = true, zones = true;
  return showDialog<({bool composants, bool zones})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => AlertDialog(
        title: const Text('Ranger le câblage'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            CheckboxListTile(
              dense: true,
              value: composants,
              title: const Text('Replacer les modules en colonnes'),
              onChanged: (v) => maj(() => composants = v ?? false),
            ),
            CheckboxListTile(
              dense: true,
              value: composants && zones,
              title: const Text('Zones de couleur par groupe'),
              onChanged: composants ? (v) => maj(() => zones = v ?? false) : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '${manuels == 0 ? '' : '$manuels tracé(s) à la main effacé(s). '}Annulable.',
                style: TextStyle(fontSize: 12, color: Pal.of(ctx).texteDoux),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              key: const ValueKey('rangement-ok'),
              onPressed: () => Navigator.pop(ctx, (composants: composants, zones: zones)),
              child: const Text('Ranger')),
        ],
      ),
    ),
  );
}
