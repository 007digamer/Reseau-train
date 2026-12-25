// V4.5 — Bouton « Câblage auto » : choix (compléter / tout recâbler), aperçu,
// puis application en une seule étape annulable. Le câblage manuel ne change pas.
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/autocablage.dart';
import '../theme/theme.dart';

/// Vrai si le câblage a été modifié.
Future<bool> dialogueAutocablage(BuildContext context, EditorController c) async {
  var tout = false;
  if (c.layout.cablage.fils.isNotEmpty) {
    final choix = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Câblage automatique'),
        content: Text('${c.layout.cablage.fils.length} fil(s) déjà posé(s). Que faire ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tout recâbler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Garder et compléter')),
        ],
      ),
    );
    if (choix == null || !context.mounted) return false;
    tout = choix;
  }
  var retracer = false;
  final manuels = c.layout.cablage.fils.where((f) => f.points.isNotEmpty).length;
  if (!tout && manuels > 0) {
    final choix = await demanderRetracer(context, manuels);
    if (choix == null || !context.mounted) return false;
    retracer = choix;
  }
  final r = autocabler(c.layout, c.def, c.topo, toutRecabler: tout);
  final ok = await showDialog<bool>(context: context, builder: (ctx) => _apercu(ctx, r));
  if (ok != true) return false;
  if (retracer) {
    for (final f in r.cablage.fils) {
      f.points = [];
    }
  }
  c.appliquer(() {
    c.layout.cablage.composants
      ..clear()
      ..addAll(r.cablage.composants);
    c.layout.cablage.fils
      ..clear()
      ..addAll(r.cablage.fils);
    // Les zones peuvent avoir grandi pour accueillir les composants ajoutés.
    c.layout.cablage.zones
      ..clear()
      ..addAll(r.cablage.zones);
  });
  return true;
}

/// Vrai : retracer ; faux : conserver ; null : annuler.
Future<bool?> demanderRetracer(BuildContext context, int n) => showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Fils placés à la main'),
        content: Text('$n fil(s) ont un tracé placé à la main.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(
              key: const ValueKey('traces-retracer'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Retracer automatiquement')),
          FilledButton(
              key: const ValueKey('traces-garder'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Conserver')),
        ],
      ),
    );

Widget _apercu(BuildContext context, ResultatAutocablage r) {
  final p = Pal.of(context);
  List<Widget> bloc(String titre, List<String> lignes, [Color? couleur]) => lignes.isEmpty
      ? const []
      : [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(titre, style: TextStyle(fontWeight: FontWeight.w600, color: couleur)),
          ),
          for (final l in lignes) Text(l, style: const TextStyle(fontSize: 13)),
        ];

  return AlertDialog(
    title: Text(r.rienAFaire ? 'Rien à câbler' : 'Aperçu du câblage automatique'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!r.rienAFaire)
            Text('${r.ajoutes.length} composant(s) et ${r.filsAjoutes} fil(s) ajoutés'
                '${r.filsRetires > 0 ? ', ${r.filsRetires} fil(s) retirés' : ''}.'),
          ...bloc('Composants ajoutés', [for (final k in r.ajoutes) '${k.nom} — ${k.def?.nom ?? k.type}']),
          ...bloc('Branchements', r.cables),
          ...bloc('À faire à la main', r.impossibles, p.danger),
          if (!r.rienAFaire) ...bloc('Remarques', r.remarques),
        ]),
      ),
    ),
    actions: [
      TextButton(
          onPressed: () => Navigator.pop(context, false), child: Text(r.rienAFaire ? 'Fermer' : 'Annuler')),
      if (!r.rienAFaire) FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Appliquer')),
    ],
  );
}
