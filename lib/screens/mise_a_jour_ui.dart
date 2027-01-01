// V7 : bandeau « mise à jour disponible » de l'écran d'accueil.
import 'dart:io';

import 'package:flutter/material.dart';

import '../services/mise_a_jour.dart';
import '../services/storage.dart';
import '../theme/theme.dart';

/// Une seule recherche automatique par lancement (jamais pendant les tests).
Future<MiseAJour?>? _auLancement;

/// V7.1 : désactivable dans « Mes données ».
Future<MiseAJour?> _chercher() async =>
    (await Storage.lireParametres())['verif_maj'] == false ? null : await chercherMiseAJour();

class BandeauMiseAJour extends StatefulWidget {
  const BandeauMiseAJour({super.key});
  @override
  State<BandeauMiseAJour> createState() => _BandeauMiseAJourState();
}

class _BandeauMiseAJourState extends State<BandeauMiseAJour> {
  MiseAJour? _maj;
  bool _enCours = false;

  @override
  void initState() {
    super.initState();
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    (_auLancement ??= _chercher()).then((m) {
      if (mounted) setState(() => _maj = m);
    });
  }

  Future<void> _installer(MiseAJour m) async {
    setState(() => _enCours = true);
    try {
      await installerMiseAJour(m);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => _enCours = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = _maj;
    if (m == null) return const SizedBox.shrink();
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        Expanded(child: Text('Version ${m.version} disponible', style: TextStyle(color: p.texte))),
        FilledButton(
            key: const ValueKey('mettre-a-jour'),
            onPressed: _enCours ? null : () => _installer(m),
            child: Text(_enCours ? 'Téléchargement…' : 'Mettre à jour')),
      ]),
    );
  }
}
