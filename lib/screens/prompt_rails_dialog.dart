// V7.1.5 — Fenêtre « Avec une IA » : copier le prompt, coller la réponse.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/prompt_rails.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';

/// Renvoie la réponse collée, ou null si la fenêtre est fermée.
Future<String?> dialoguePromptRails(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _PromptRails());

class _PromptRails extends StatefulWidget {
  const _PromptRails();

  @override
  State<_PromptRails> createState() => _PromptRailsState();
}

class _PromptRailsState extends State<_PromptRails> {
  final _reponse = TextEditingController();
  bool _copie = false;

  @override
  void dispose() {
    _reponse.dispose();
    super.dispose();
  }

  Future<void> _copier() async {
    await Clipboard.setData(const ClipboardData(text: kPromptRails));
    if (mounted) setState(() => _copie = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return AlertDialog(
      title: const Text('Ajouter des rails avec une IA'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('1. Copie le prompt et colle-le dans l\'IA de ton choix.'),
            const SizedBox(height: 8),
            Container(
              height: 140,
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(border: Border.all(color: p.bordure)),
              child: SingleChildScrollView(
                child: SelectableText(kPromptRails,
                    style: TextStyle(fontSize: 11, color: p.texteDoux)),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
                onPressed: _copier, child: Text(_copie ? 'Copié' : 'Copier le prompt')),
            const SizedBox(height: 14),
            const Text('2. Colle ici sa réponse.'),
            const SizedBox(height: 8),
            TextField(
              controller: _reponse,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              decoration: decoChamp(context, indice: '{"rails": [ … ]}'),
              onChanged: (_) => setState(() {}),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        FilledButton(
            onPressed: _reponse.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, _reponse.text),
            child: const Text('Ajouter')),
      ],
    );
  }
}
