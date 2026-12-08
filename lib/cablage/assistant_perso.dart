// V3.2 — Assistant « Composant personnalisé » : modèle de départ, broches
// (nom, type, côté), aperçu en direct et contrôles, en trois étapes.
import 'package:flutter/material.dart';

import '../model/composants.dart';
import '../theme/theme.dart';

/// Broche en cours d'édition dans l'assistant.
class BrocheEdit {
  String id;
  String type;
  bool droite;
  BrocheEdit(this.id, this.type, this.droite);

  Map<String, dynamic> toJson() => {'id': id.trim(), 'nom': id.trim(), 'type': type, 'droite': droite};
}

/// Côté par défaut d'un type de broche (alimentations à gauche).
bool coteParDefaut(String type) =>
    !const ['gnd', 'v12', 'puissance', 'vcc', 'v5', 'v3', 'vin', 'ac'].contains(type);

/// Modèles proposés à la première étape.
const Map<String, (String, String, List<(String, String)>)> kModelesPerso = {
  'vide': ('Composant vide', 'Je définis moi-même chaque broche.', []),
  'capteur': ('Capteur 3 fils', 'Alimentation, masse et signal.', [('VCC', 'vcc'), ('GND', 'gnd'), ('OUT', 'sortie')]),
  'module': ('Module commandé', 'Alimentation, masse et entrée de commande.', [('VCC', 'vcc'), ('GND', 'gnd'), ('IN', 'logique')]),
  'i2c': ('Module I2C', 'Alimentation, masse, SDA et SCL.', [('VCC', 'vcc'), ('GND', 'gnd'), ('SDA', 'gpio'), ('SCL', 'gpio')]),
  'charge': ('Charge à 2 bornes', 'Moteur, lampe, bobine…', [('+', 'charge'), ('−', 'charge')]),
};

/// Contrôles : liste de messages (vide = valide).
List<String> validerBrochesPerso(List<BrocheEdit> l) {
  final res = <String>[];
  if (l.isEmpty) res.add('Ajoutez au moins une broche.');
  final vus = <String>{};
  for (final b in l) {
    final id = b.id.trim();
    if (id.isEmpty) {
      res.add('Une broche n\'a pas de nom.');
    } else if (!vus.add(id)) {
      res.add('Le nom « $id » est utilisé deux fois.');
    }
  }
  return res;
}

/// Ouvre l'assistant. Retourne {nom, broches} ou null. [existant] : params
/// d'un composant perso à modifier (l'assistant démarre à l'étape Broches).
Future<Map<String, dynamic>?> assistantComposantPerso(BuildContext context, [Map<String, dynamic>? existant]) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _Assistant(existant: existant),
    );

class _Assistant extends StatefulWidget {
  const _Assistant({this.existant});
  final Map<String, dynamic>? existant;
  @override
  State<_Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<_Assistant> {
  late final TextEditingController _nom;
  final List<BrocheEdit> _broches = [];
  int _etape = 0;
  String _modele = 'capteur';

  @override
  void initState() {
    super.initState();
    final e = widget.existant;
    _nom = TextEditingController(text: '${e?['nom'] ?? 'Mon composant'}');
    if (e != null) {
      for (final b in composantPerso(e).broches) {
        _broches.add(BrocheEdit(b.id, b.type, b.droite));
      }
      _etape = 1;
    } else {
      _appliquerModele(_modele);
    }
  }

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  void _appliquerModele(String m) {
    _modele = m;
    _broches
      ..clear()
      ..addAll([for (final (id, t) in kModelesPerso[m]!.$3) BrocheEdit(id, t, coteParDefaut(t))]);
  }

  String _nomLibre(String base) {
    var i = 1;
    String n() => i == 1 ? base : '$base$i';
    while (_broches.any((b) => b.id.trim() == n())) {
      i++;
    }
    return n();
  }

  List<String> get _erreurs => validerBrochesPerso(_broches);

  Widget _apercu(Pal p) {
    final g = _broches.where((b) => !b.droite).toList(), d = _broches.where((b) => b.droite).toList();
    final n = g.length > d.length ? g.length : d.length;
    Widget col(List<BrocheEdit> l, bool droite) => Column(
          crossAxisAlignment: droite ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            for (final b in l)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (droite) Text(b.id.isEmpty ? '?' : b.id, style: const TextStyle(fontSize: 11)),
                  Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle)),
                  if (!droite) Text(b.id.isEmpty ? '?' : b.id, style: const TextStyle(fontSize: 11)),
                ]),
              ),
          ],
        );
    return Container(
      key: const ValueKey('apercu-perso'),
      constraints: BoxConstraints(minHeight: 40 + n * 18.0),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          color: p.surface, border: Border.all(color: p.bordureForte), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_nom.text.trim().isEmpty ? 'Composant' : _nom.text.trim(),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: col(g, false)),
          Expanded(child: col(d, true)),
        ]),
      ]),
    );
  }

  Widget _etapeModele() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          key: const ValueKey('perso-nom'),
          controller: _nom,
          decoration: const InputDecoration(labelText: 'Nom du composant'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        const Text('Partir d\'un modèle :'),
        for (final e in kModelesPerso.entries)
          RadioListTile<String>(
            key: ValueKey('modele-${e.key}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: e.key,
            groupValue: _modele,
            title: Text(e.value.$1),
            subtitle: Text(e.value.$2, style: const TextStyle(fontSize: 11)),
            onChanged: (v) => setState(() => _appliquerModele(v!)),
          ),
      ]);

  Widget _etapeBroches() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < _broches.length; i++)
          Padding(
            key: ObjectKey(_broches[i]),
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              SizedBox(
                width: 90,
                child: TextFormField(
                  key: ValueKey('broche-nom-$i'),
                  initialValue: _broches[i].id,
                  decoration: const InputDecoration(isDense: true, labelText: 'Nom'),
                  onChanged: (v) => setState(() => _broches[i].id = v),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _broches[i].type,
                  items: [
                    for (final t in kTypesBroches)
                      DropdownMenuItem(value: t, child: Text(kLibellesTypesBroches[t] ?? t, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() {
                    _broches[i].type = v!;
                    _broches[i].droite = coteParDefaut(v);
                  }),
                ),
              ),
              IconButton(
                tooltip: _broches[i].droite ? 'Côté droit' : 'Côté gauche',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _broches[i].droite = !_broches[i].droite),
                icon: Icon(_broches[i].droite ? Icons.align_horizontal_right : Icons.align_horizontal_left, size: 18),
              ),
              IconButton(
                tooltip: 'Monter',
                visualDensity: VisualDensity.compact,
                onPressed: i == 0
                    ? null
                    : () => setState(() {
                          final b = _broches.removeAt(i);
                          _broches.insert(i - 1, b);
                        }),
                icon: const Icon(Icons.arrow_upward, size: 18),
              ),
              IconButton(
                tooltip: 'Supprimer',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _broches.removeAt(i)),
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ]),
          ),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ActionChip(
            key: const ValueKey('ajouter-broche'),
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('Broche'),
            onPressed: () => setState(() => _broches.add(BrocheEdit(_nomLibre('P'), 'passif', true))),
          ),
          for (final (id, t) in const [('VCC', 'vcc'), ('GND', 'gnd'), ('IN', 'logique'), ('OUT', 'sortie'), ('SDA', 'gpio'), ('SCL', 'gpio')])
            if (!_broches.any((b) => b.id.trim() == id))
              ActionChip(
                label: Text(id),
                onPressed: () => setState(() => _broches.add(BrocheEdit(id, t, coteParDefaut(t)))),
              ),
        ]),
      ]);

  Widget _etapeVerif(Pal p) {
    final err = _erreurs;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (err.isEmpty)
        const Text('Tout est prêt : le composant sera ajouté au câblage.')
      else
        for (final e in err) Text('• $e', style: TextStyle(color: p.danger)),
      const SizedBox(height: 8),
      Text('${_broches.length} broche(s). Vous pourrez modifier ce composant plus tard (bouton « Broches… »).',
          style: const TextStyle(fontSize: 12)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final titres = ['1. Modèle', '2. Broches', '3. Vérification'];
    final corps = switch (_etape) {
      0 => _etapeModele(),
      1 => _etapeBroches(),
      _ => _etapeVerif(p),
    };
    final bloque = (_etape == 1 && _erreurs.isNotEmpty) || (_etape == 2 && _erreurs.isNotEmpty);
    return AlertDialog(
      title: Text('Composant personnalisé · ${titres[_etape]}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: LayoutBuilder(builder: (ctx, bc) {
            final large = bc.maxWidth > 520;
            final ap = SizedBox(width: large ? 200 : double.infinity, child: _apercu(p));
            return large
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: corps),
                    const SizedBox(width: 14),
                    ap,
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ap, const SizedBox(height: 10), corps]);
          }),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        if ((_etape > 0 && widget.existant == null) || _etape > 1)
          TextButton(onPressed: () => setState(() => _etape--), child: const Text('Précédent')),
        if (_etape < 2)
          FilledButton(
              key: const ValueKey('perso-suivant'),
              onPressed: bloque ? null : () => setState(() => _etape++),
              child: const Text('Suivant'))
        else
          FilledButton(
              key: const ValueKey('perso-terminer'),
              onPressed: bloque
                  ? null
                  : () => Navigator.pop(context, {
                        'nom': _nom.text.trim().isEmpty ? 'Composant' : _nom.text.trim(),
                        'broches': [for (final b in _broches) b.toJson()],
                      }),
              child: Text(widget.existant == null ? 'Ajouter' : 'Enregistrer')),
      ],
    );
  }
}
