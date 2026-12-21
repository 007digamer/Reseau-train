// V6 : assistant courbe (corde + flèche, ou cercle complet).
import 'package:flutter/material.dart';

import '../logic/geometrie_rail.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';

/// Renvoie {« rayon », « angle »}, ou null si annulé.
Future<Map<String, double>?> assistantCourbe(BuildContext context, {required double voie}) =>
    showDialog<Map<String, double>>(context: context, builder: (_) => _Assistant(voie));

class _Assistant extends StatefulWidget {
  const _Assistant(this.voie);
  final double voie;
  @override
  State<_Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<_Assistant> {
  bool _cercle = false;
  double? _corde, _fleche, _diametre, _pieces;
  Repere _repere = Repere.milieu;
  bool _arrondir = true;

  Courbe? get _resultat {
    final dec = decalageRepere(_repere, widget.voie);
    if (_cercle) {
      return courbeDepuisCercle((_pieces ?? 0).round(), _diametre ?? 0, decalage: dec);
    }
    return courbeDepuisCorde(_corde ?? 0, _fleche ?? 0, decalage: dec);
  }

  Widget _champ(String label, double? v, ValueChanged<double?> f, {String? suffixe = 'mm', bool entier = false}) =>
      NumField(
          key: ValueKey(label),
          label: label,
          suffixe: suffixe,
          entier: entier,
          nullable: true,
          immediat: true,
          largeur: 130,
          value: v,
          onChanged: (x) => setState(() => f(x)));

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final c = _resultat;
    final std = c == null || _cercle ? null : angleStandard(c.angle);
    final angle = c == null ? null : (_arrondir && std != null ? std : c.angle);
    return AlertDialog(
      title: const Text('Assistant courbe'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, children: [
              ChoiceChip(
                  label: const Text('Corde et flèche'),
                  selected: !_cercle,
                  onSelected: (_) => setState(() => _cercle = false)),
              ChoiceChip(
                  label: const Text('Cercle complet'),
                  selected: _cercle,
                  onSelected: (_) => setState(() => _cercle = true)),
            ]),
            const SizedBox(height: 8),
            Text(
                _cercle
                    ? 'Compte les pièces d\'un tour complet et mesure le diamètre du cercle.'
                    : 'Corde : ligne droite d\'un bout à l\'autre. Flèche : plus grand écart entre cette ligne et le rail.',
                style: TextStyle(fontSize: 12.5, color: p.texteDoux)),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: [
              if (_cercle) ...[
                _champ('Pièces par tour', _pieces, (v) => _pieces = v, suffixe: null, entier: true),
                _champ('Diamètre', _diametre, (v) => _diametre = v),
              ] else ...[
                _champ('Corde', _corde, (v) => _corde = v),
                _champ('Flèche', _fleche, (v) => _fleche = v),
              ],
            ]),
            const SizedBox(height: 10),
            Text('Mesuré sur', style: TextStyle(fontSize: 12, color: p.texteDoux)),
            DropdownButton<Repere>(
              isExpanded: true,
              value: _repere,
              style: TextStyle(fontSize: 13, color: p.texte),
              dropdownColor: p.surface,
              items: [
                for (final e in kLibellesRepere.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _repere = v ?? _repere),
            ),
            if (std != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _arrondir,
                title: Text('Arrondir l\'angle à ${nombre(std)}°'),
                onChanged: (v) => setState(() => _arrondir = v == true),
              ),
            const SizedBox(height: 8),
            Text(
                c == null
                    ? 'Saisis les deux mesures.'
                    : 'Rayon ${c.rayon.toStringAsFixed(1)} mm · angle ${nombre(angle!)}°',
                style: TextStyle(fontWeight: FontWeight.w600, color: p.texte)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
        FilledButton(
          onPressed: c == null || angle! > 180
              ? null
              : () => Navigator.of(context).pop({'rayon': arrondi(c.rayon, 1), 'angle': arrondi(angle, 2)}),
          child: const Text('Appliquer'),
        ),
      ],
    );
  }
}
