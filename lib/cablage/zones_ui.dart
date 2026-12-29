// V5.9 — Zones du câblage : rectangles autour de groupes de composants. Une
// carte posée dans une zone ne câble automatiquement que les composants de
// cette zone et les éléments des sections choisies pour elle.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/extensions.dart';
import '../model/cablage.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';
import 'champ_nom.dart';

const List<int> kCouleursZones = [0xFF2E86C1, 0xFF27AE60, 0xFFE67E22, 0xFF8E44AD, 0xFFC0392B, 0xFF16A085];

/// Prochain identifiant libre : Z1, Z2…
String idZoneLibre(Cablage cab) {
  var n = 1;
  while (cab.zones.any((z) => z.id == 'Z$n')) {
    n++;
  }
  return 'Z$n';
}

/// Rectangle (mm) englobant [ks] avec une marge ; null si la liste est vide.
Rect? entourer(Iterable<ComposantInstance> ks, {double marge = 30}) {
  Rect? r;
  for (final k in ks) {
    r = r == null ? k.emprise : r.expandToInclude(k.emprise);
  }
  return r?.inflate(marge);
}

/// Ajoute une zone autour de [ks] (ou vide, près des composants) et la renvoie.
ZoneCablage ajouterZone(EditorController c, {Iterable<ComposantInstance> ks = const []}) {
  final cab = c.layout.cablage;
  final id = idZoneLibre(cab);
  var r = entourer(ks);
  if (r == null) {
    final tout = entourer(cab.composants, marge: 0);
    r = tout == null ? const Rect.fromLTWH(0, 0, 300, 200) : Rect.fromLTWH(tout.left, tout.bottom + 40, 300, 200);
  }
  final z = ZoneCablage(id, 'Zone ${id.substring(1)}', r.left, r.top, r.width, r.height,
      couleur: kCouleursZones[cab.zones.length % kCouleursZones.length]);
  c.appliquer(() => cab.zones.add(z));
  return z;
}

/// Renvoie l'id de la zone à déplacer (bouton « Déplacer »), sinon null.
Future<String?> dialogueZones(BuildContext context, EditorController c) =>
    showDialog<String>(context: context, builder: (ctx) => _DialogueZones(c: c));

class _DialogueZones extends StatefulWidget {
  const _DialogueZones({required this.c});
  final EditorController c;

  @override
  State<_DialogueZones> createState() => _DialogueZonesState();
}

class _DialogueZonesState extends State<_DialogueZones> {
  EditorController get c => widget.c;
  Cablage get cab => c.layout.cablage;

  /// [z] : zone modifiée à la main, « Ranger » la garde.
  void _maj(void Function() f, [ZoneCablage? z]) {
    c.appliquer(() {
      z?.auto = false;
      f();
    });
    if (mounted) setState(() {});
  }

  Future<void> _choisirComposants(ZoneCablage z) async {
    final dedans = {for (final k in cab.composants) if (cab.zoneDe(k)?.id == z.id) k.id};
    final choix = {...dedans};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setL) => AlertDialog(
          title: Text('Entourer des composants — ${z.nom}'),
          content: SizedBox(
            width: 380,
            height: 360,
            child: cab.composants.isEmpty
                ? const Text('Aucun composant dans le câblage.')
                : ListView(children: [
                    for (final k in cab.composants)
                      CheckboxListTile(
                        key: ValueKey('zone-comp-${k.id}'),
                        dense: true,
                        value: choix.contains(k.id),
                        title: Text(k.nom),
                        subtitle: Text(k.def?.nom ?? k.type, style: const TextStyle(fontSize: 11)),
                        onChanged: (v) => setL(() => v == true ? choix.add(k.id) : choix.remove(k.id)),
                      ),
                  ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(
                key: const ValueKey('zone-entourer-ok'),
                onPressed: choix.isEmpty ? null : () => Navigator.pop(ctx, true),
                child: const Text('Entourer')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final r = entourer(cab.composants.where((k) => choix.contains(k.id)));
    if (r == null) return;
    _maj(() {
      z.x = r.left;
      z.y = r.top;
      z.largeur = r.width;
      z.hauteur = r.height;
    }, z);
  }

  Widget _zone(Pal p, ZoneCablage z) {
    final cartes = cartesDeZone(cab, z);
    final comps = composantsDeZone(cab, z);
    final besoin = comps.fold<int>(0, (n, k) => n + besoinBroches(k));
    final capacite = cartes.fold<int>(0, (n, k) => n + capaciteBroches(k, c.layout));
    return Card(
      key: ValueKey('zone-${z.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: ChampNom(
                key: ValueKey('zone-nom-${z.id}'),
                valeur: z.nom,
                label: 'Nom de la zone',
                valider: (v) {
                  if (v != z.nom && cab.zones.any((e) => identical(e, z))) _maj(() => z.nom = v, z);
                },
              ),
            ),
            IconButton(
                key: ValueKey('zone-suppr-${z.id}'),
                tooltip: 'Supprimer la zone (les composants restent)',
                onPressed: () => _maj(() => cab.zones.removeWhere((x) => x.id == z.id)),
                icon: Icon(Icons.delete_outline, color: p.danger)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final col in kCouleursZones)
              InkWell(
                onTap: () => _maj(() => z.couleur = col, z),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Color(col),
                    shape: BoxShape.circle,
                    border: Border.all(color: z.couleur == col ? p.texte : Colors.transparent, width: 2),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (cle, nom, val, set) in <(String, String, double, void Function(double))>[
              ('x', 'X', z.x, (v) => z.x = v),
              ('y', 'Y', z.y, (v) => z.y = v),
              ('l', 'Largeur', z.largeur, (v) => z.largeur = math.max(40, v)),
              ('h', 'Hauteur', z.hauteur, (v) => z.hauteur = math.max(40, v)),
            ])
              NumField(
                key: ValueKey('zone-$cle-${z.id}-${val.round()}'),
                label: nom,
                suffixe: 'mm',
                entier: true,
                largeur: 100,
                value: val,
                onChanged: (v) {
                  if (v != null && v.roundToDouble() != val.roundToDouble()) _maj(() => set(v), z);
                },
              ),
          ]),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              OutlinedButton(
                  key: ValueKey('zone-entourer-${z.id}'),
                  onPressed: () => _choisirComposants(z),
                  child: const Text('Entourer des composants…')),
              OutlinedButton.icon(
                  key: ValueKey('zone-deplacer-${z.id}'),
                  onPressed: () => Navigator.pop(context, z.id),
                  icon: const Icon(Icons.open_with, size: 18),
                  label: const Text('Déplacer')),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Sections desservies (leurs aiguillages, détecteurs, feux, passages et voies sont câblés par les cartes de la zone)',
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
          const SizedBox(height: 4),
          if (c.layout.sections.isEmpty)
            Text('Aucune section sur le plan.', style: TextStyle(fontSize: 12, color: p.texteFaible))
          else
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final s in c.layout.sections)
                FilterChip(
                  key: ValueKey('zone-section-${z.id}-${s.id}'),
                  label: Text(s.nom.isEmpty ? s.id : s.nom, style: const TextStyle(fontSize: 12)),
                  selected: z.sections.contains(s.id),
                  onSelected: (v) => _maj(() => v ? z.sections.add(s.id) : z.sections.remove(s.id), z),
                ),
            ]),
          const SizedBox(height: 6),
          Text(
            '${comps.length} composant(s) dedans · cartes : ${cartes.isEmpty ? 'aucune' : cartes.map((k) => k.nom).join(', ')}'
            '${cartes.isEmpty ? '' : ' · ~$besoin broche(s) demandée(s) pour ~$capacite'}',
            style: TextStyle(fontSize: 12, color: besoin > capacite && cartes.isNotEmpty ? p.danger : p.texteDoux),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final problemes = problemesExtensions(c.layout);
    return AlertDialog(
      title: const Text('Zones du câblage'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                'Une zone entoure un groupe de composants (village, montagne…). Une carte posée dans la zone ne câble '
                'automatiquement que ses composants et les éléments des sections choisies ; le reste revient à la carte principale.',
                style: TextStyle(fontSize: 13, color: p.texteDoux)),
            const SizedBox(height: 10),
            for (final z in cab.zones) _zone(p, z),
            if (cab.zones.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('Aucune zone.', style: TextStyle(color: p.texteFaible)),
              ),
            for (final t in problemes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('⚠ $t', style: TextStyle(fontSize: 12, color: p.attention)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton.icon(
            key: const ValueKey('zone-ajouter'),
            onPressed: () {
              ajouterZone(c);
              setState(() {});
            },
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une zone')),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
      ],
    );
  }
}
