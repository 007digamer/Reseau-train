// V5.4 : carnet d'entretien d'une loco (distance estimée, rappel, historique).
import 'package:flutter/material.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../model/trains.dart';
import '../theme/theme.dart';

String distance(double mm) =>
    mm >= 1e6 ? '${(mm / 1e6).toStringAsFixed(2)} km' : '${(mm / 1000).toStringAsFixed(0)} m';

Future<void> ouvrirCarnet(BuildContext context, EditorController c, TrainSimple t) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.nom),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: CarnetEntretien(c: c, train: t))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
      ),
    );

class CarnetEntretien extends StatefulWidget {
  const CarnetEntretien({super.key, required this.c, required this.train});
  final EditorController c;
  final TrainSimple train;

  @override
  State<CarnetEntretien> createState() => _CarnetEntretienState();
}

class _CarnetEntretienState extends State<CarnetEntretien> {
  TrainSimple get t => widget.train;

  Future<void> _noter() async {
    final note = await demanderTexte(context, 'Entretien effectué', 'Nettoyage');
    if (note == null || !mounted) return;
    widget.c.appliquer(() => t.noterEntretien(note.trim(), DateTime.now()));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final min = (t.tempsS / 60).round();
    String jour(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Parcouru : ${distance(t.distanceMm)} (≈ ${distance(t.distanceMm * 87)} à l\'échelle) · '
          '${min ~/ 60} h ${min % 60} min'),
      Text('Depuis le dernier entretien : ${distance(t.depuisEntretienMm)}'),
      if (t.aEntretenir) Text('Entretien à faire.', style: TextStyle(color: p.attention)),
      const SizedBox(height: 8),
      SizedBox(
        width: 220,
        child: TextFormField(
          key: ValueKey('carnet-seuil-${t.id}'),
          initialValue: '${t.seuilM}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Rappel tous les (0 = aucun)', suffixText: 'm', isDense: true),
          onChanged: (v) {
            final n = int.tryParse(v.trim());
            if (n == null || n < 0) return;
            widget.c.noter(() => t.seuilM = n);
            setState(() {});
          },
        ),
      ),
      const SizedBox(height: 8),
      FilledButton.tonal(
          key: const ValueKey('carnet-noter'), onPressed: _noter, child: const Text('Noter un entretien')),
      for (final e in t.journal)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(e.note.isEmpty ? 'Entretien' : e.note),
          subtitle: Text(jour(e.date)),
          trailing: IconButton(
            tooltip: 'Supprimer',
            icon: const Icon(Icons.close, size: 16),
            onPressed: () {
              widget.c.appliquer(() => t.journal.remove(e));
              setState(() {});
            },
          ),
        ),
      Text('Distance estimée par les vitesses apprises et les ILS, carte connectée seulement.',
          style: TextStyle(fontSize: 12, color: p.texteDoux)),
    ]);
  }
}
