// Briques de formulaire communes aux écrans de réglages (mode auto, sons).
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../services/sons.dart';
import '../theme/theme.dart';

mixin BriquesReglages<T extends StatefulWidget> on State<T> {
  EditorController get ctrl;

  /// Modifie un réglage (enregistré avec le plan).
  void _maj(VoidCallback f) {
    ctrl.noter(f);
    setState(() {});
  }

  void maj(VoidCallback f) => _maj(f);

  // ---------------------------------------------------------- briques
  Widget bTitre(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget bAide(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(t, style: TextStyle(fontSize: 12, color: Pal.of(context).texteDoux)));

  Widget bBascule(String t, bool v, ValueChanged<bool> f) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(t),
      value: v,
      onChanged: (x) => _maj(() => f(x)));

  Widget bCurseur(String titre, double v, double min, double max, ValueChanged<double> f,
          {double pas = 1, String unite = ''}) =>
      Row(children: [
        SizedBox(width: 190, child: Text(titre, style: const TextStyle(fontSize: 13))),
        Expanded(
          child: Slider(
            value: v.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: ((max - min) / pas).round(),
            onChanged: (x) => _maj(() => f((x / pas).round() * pas)),
          ),
        ),
        SizedBox(width: 62, child: Text('${v.toStringAsFixed(pas < 1 ? 1 : 0)} $unite')),
      ]);

  /// Réglage facultatif : décoché, la valeur générale s'applique.
  Widget bOption(String titre, double? v, double defaut, double min, double max, ValueChanged<double?> f,
          {double pas = 1, String unite = ''}) =>
      Row(children: [
        Checkbox(value: v != null, onChanged: (x) => _maj(() => f(x == true ? defaut : null))),
        Expanded(
          child: v == null
              ? Text('$titre : général (${defaut.toStringAsFixed(0)} $unite)', style: const TextStyle(fontSize: 13))
              : bCurseur(titre, v, min, max, f, pas: pas, unite: unite),
        ),
      ]);

  Widget bTexte(String cle, String titre, String valeur, ValueChanged<String> f, {String? indice}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          key: ValueKey(cle),
          initialValue: valeur,
          decoration: InputDecoration(labelText: titre, hintText: indice),
          onChanged: (v) => ctrl.noter(() => f(v)),
        ),
      );

  Widget bFichier(String titre, String? nom, ValueChanged<String?> f) => Row(children: [
        Expanded(child: Text('$titre : ${nom ?? 'aucun'}', style: const TextStyle(fontSize: 13))),
        TextButton(
            onPressed: () async {
              final n = await importerSon();
              if (n != null && mounted) _maj(() => f(n));
            },
            child: const Text('Importer')),
        if (nom != null) TextButton(onPressed: () => _maj(() => f(null)), child: const Text('Retirer')),
      ]);

  Widget bPage(List<Widget> enfants) => ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: enfants),
          ),
        ),
      ]);

}
