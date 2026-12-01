import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Champ numérique. Par défaut valide à la touche Entrée ou à la perte de
/// focus ; avec [immediat] la valeur est transmise à chaque frappe valide.
class NumField extends StatefulWidget {
  const NumField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.suffixe,
    this.entier = false,
    this.nullable = false,
    this.immediat = false,
    this.largeur = 110,
    this.decimales = 1,
    this.indice,
  });

  final String label;
  final double? value;
  final ValueChanged<double?> onChanged;
  final String? suffixe;
  final bool entier;
  final bool nullable;
  final bool immediat;
  final double largeur;
  final int decimales;
  final String? indice; // texte affiché quand le champ est vide

  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  late final TextEditingController _ctl;
  final FocusNode _focus = FocusNode();

  String _fmt(double? v) {
    if (v == null) return '';
    if (widget.entier || v == v.roundToDouble()) return v.round().toString();
    final t = v.toStringAsFixed(widget.decimales);
    return t.contains('.') ? t.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '') : t;
  }

  double? _lire() {
    final t = _ctl.text.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    if (v == null) return null;
    return widget.entier ? v.roundToDouble() : v;
  }

  @override
  void initState() {
    super.initState();
    _ctl = TextEditingController(text: _fmt(widget.value));
    _focus.addListener(() {
      if (!_focus.hasFocus && !widget.immediat) _valider();
    });
  }

  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.value != widget.value) {
      _ctl.text = _fmt(widget.value);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _valider() {
    final v = _lire();
    final vide = _ctl.text.trim().isEmpty;
    if (v == null && !(vide && widget.nullable)) {
      _ctl.text = _fmt(widget.value);
      return;
    }
    if (v != widget.value) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.largeur,
      child: TextField(
        controller: _ctl,
        focusNode: _focus,
        keyboardType: TextInputType.numberWithOptions(
            decimal: !widget.entier, signed: true),
        style: Theme.of(context).textTheme.bodyMedium,
        decoration: decoChamp(context, label: widget.label, suffixe: widget.suffixe, indice: widget.indice),
        onChanged: widget.immediat
            ? (_) {
                final v = _lire();
                if (v != null || (widget.nullable && _ctl.text.trim().isEmpty)) {
                  widget.onChanged(v);
                }
              }
            : null,
        onSubmitted: (_) => _valider(),
        onTapOutside: (_) => _focus.unfocus(),
      ),
    );
  }
}
