// V5.8 : liste des sauvegardes automatiques et choix de la version à restaurer.
import 'package:flutter/material.dart';

import '../services/sauvegardes.dart';
import '../theme/theme.dart';

String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Propose les sauvegardes de [idProjet] (ou de tous les réseaux, supprimés
/// compris) ; retourne celle qui est choisie, ou null.
Future<InfoSauvegarde?> choisirSauvegarde(BuildContext context, {String? idProjet}) async {
  final liste = (await Sauvegardes.lister(id: idProjet)).take(60).toList();
  if (!context.mounted) return null;
  final noms = <String, String>{};
  if (idProjet == null) {
    for (final i in liste) {
      if (noms.containsKey(i.projetId)) continue;
      final s = await Sauvegardes.lire(i);
      noms[i.projetId] = s == null ? i.projetId : Sauvegardes.nomDe(s);
    }
  }
  if (!context.mounted) return null;
  final p = Pal.of(context);
  return showDialog<InfoSauvegarde>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sauvegardes automatiques'),
      content: SizedBox(
        width: 460,
        height: 380,
        child: liste.isEmpty
            ? const Center(child: Text('Aucune sauvegarde pour l\'instant.'))
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    'Prises à l\'ouverture, toutes les 15 minutes si le réseau change, et avant un import, '
                    'une suppression ou une synchronisation. Touche une ligne pour la restaurer.',
                    style: TextStyle(fontSize: 12, color: p.texteDoux)),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: liste.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: p.bordure),
                    itemBuilder: (_, k) {
                      final i = liste[k];
                      return ListTile(
                        key: ValueKey('sauvegarde-${i.fichier}'),
                        dense: true,
                        title: Text(idProjet == null ? '${noms[i.projetId] ?? i.projetId} · ${_date(i.date)}' : _date(i.date)),
                        subtitle: Text('${i.libelleMotif} · ${(i.taille / 1024).round()} Ko'),
                        onTap: () => Navigator.pop(ctx, i),
                      );
                    },
                  ),
                ),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
    ),
  );
}
