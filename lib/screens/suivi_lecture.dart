// V7.1 — Progression d'une lecture en ligne : barre, étape, temps écoulé,
// journal discret et texte qui arrive.
import 'dart:async';

import 'package:flutter/material.dart';

import '../services/transcription.dart';
import '../theme/theme.dart';

class PanneauSuivi extends StatefulWidget {
  const PanneauSuivi(this.suivi, {super.key});
  final SuiviLecture suivi;
  @override
  State<PanneauSuivi> createState() => _PanneauSuiviState();
}

class _PanneauSuiviState extends State<PanneauSuivi> {
  late final Timer _horloge;
  int _secondes = 0;

  @override
  void initState() {
    super.initState();
    widget.suivi.addListener(_maj);
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) {
      _secondes++;
      // Pendant l'attente du modèle la barre avance doucement, sans dépasser 55 %.
      final a = widget.suivi.avancement;
      if (a >= 0.4 && a < 0.55) widget.suivi.avancer(a + (0.55 - a) * 0.05);
      _maj();
    });
  }

  @override
  void dispose() {
    _horloge.cancel();
    widget.suivi.removeListener(_maj);
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = widget.suivi;
    final journal = s.journal.length > 5 ? s.journal.sublist(s.journal.length - 5) : s.journal;
    final apercu = s.apercu.length > 240 ? '…${s.apercu.substring(s.apercu.length - 240)}' : s.apercu;
    return Container(
      key: const ValueKey('suivi-lecture'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: p.bordure), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        LinearProgressIndicator(value: s.avancement.clamp(0, 1).toDouble(), minHeight: 6),
        Row(children: [
          Expanded(
              child: Text('${(s.avancement * 100).round()} % · $_secondes s',
                  style: TextStyle(fontSize: 12, color: p.texteDoux))),
          TextButton(onPressed: s.annuler, child: const Text('Annuler')),
        ]),
        for (final l in journal) Text(l, style: TextStyle(fontSize: 11, color: p.texteFaible)),
        if (apercu.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(apercu,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.texteFaible, fontStyle: FontStyle.italic)),
          ),
      ]),
    );
  }
}
