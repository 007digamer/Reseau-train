// V6.7 — Champ de nom : le nom est pris même sans la touche Entrée (toucher
// ailleurs, fermer le panneau ou la fenêtre).
import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/theme.dart';

class ChampNom extends StatefulWidget {
  const ChampNom({super.key, required this.valeur, required this.label, required this.valider});
  final String valeur;
  final String label;

  /// Appelé avec un nom non vide et différent. Peut arriver après la fermeture
  /// du champ : vérifier que l'élément existe toujours.
  final ValueChanged<String> valider;

  @override
  State<ChampNom> createState() => _ChampNomState();
}

class _ChampNomState extends State<ChampNom> {
  late final TextEditingController _texte = TextEditingController(text: widget.valeur);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && mounted) _valider();
    });
  }

  @override
  void didUpdateWidget(ChampNom old) {
    super.didUpdateWidget(old);
    if (old.valeur != widget.valeur) _texte.text = widget.valeur;
  }

  void _valider() {
    final v = _texte.text.trim();
    if (v.isEmpty) {
      _texte.text = widget.valeur;
    } else if (v != widget.valeur) {
      widget.valider(v);
    }
  }

  @override
  void dispose() {
    final v = _texte.text.trim(), avant = widget.valeur, valider = widget.valider;
    // Pas de modification pendant la reconstruction de l'écran.
    if (v.isNotEmpty && v != avant) scheduleMicrotask(() => valider(v));
    _focus.dispose();
    _texte.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _texte,
        focusNode: _focus,
        textInputAction: TextInputAction.done,
        decoration: decoChamp(context, label: widget.label),
        onSubmitted: (_) => _valider(),
      );
}
