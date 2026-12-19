// V4.6 : itinéraires, feux et cantons dans le panneau de pilotage.
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/signalisation.dart';
import '../logic/sim_session.dart';
import '../model/automatismes.dart';
import '../model/layout.dart';
import '../theme/theme.dart';

List<RailInstance> _aiguillages(EditorController c) =>
    [for (final r in c.layout.rails) if (c.def(r.defId).estAiguillage) r];
List<(String, String)> _detecteurs(EditorController c) => c.detecteursDisponibles();
List<Section> _sections(EditorController c) =>
    [for (final x in c.layout.sections) if (c.topo.sectionsAlimentees.contains(x.id)) x];

String _nomEtat(EditorController c, RailInstance r, int e) {
  final d = c.def(r.defId);
  return e < d.nomsEtats.length ? d.nomsEtats[e] : 'Position ${e + 1}';
}

String _idLibre(String prefixe, Iterable<String> pris) {
  var n = 1;
  while (pris.contains('$prefixe$n')) {
    n++;
  }
  return '$prefixe$n';
}

void _message(BuildContext context, String t) => ScaffoldMessenger.maybeOf(context)
    ?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 5)));

/// Liste déroulante « — » + valeurs.
Widget _choix<T>(String titre, T? valeur, Map<T, String> options, ValueChanged<T?> onChange) => Row(children: [
      Expanded(child: Text(titre, style: const TextStyle(fontSize: 13))),
      DropdownButton<T?>(
        value: options.containsKey(valeur) ? valeur : null,
        items: [
          DropdownMenuItem<T?>(value: null, child: const Text('—')),
          for (final e in options.entries) DropdownMenuItem<T?>(value: e.key, child: Text(e.value)),
        ],
        onChanged: onChange,
      ),
    ]);

Widget _choixPosition(EditorController c, RailInstance r, Map<String, int> map, StateSetter maj) => _choix<int>(
      'Aiguillage ${r.id}',
      map[r.id],
      {for (var e = 0; e < c.def(r.defId).etats.length; e++) e: _nomEtat(c, r, e)},
      (v) => maj(() => v == null ? map.remove(r.id) : map[r.id] = v),
    );

Widget _puces(List<(String, String)> dets, Set<String> choisis, StateSetter maj) => dets.isEmpty
    ? const Text('Aucun détecteur sur le plan.', style: TextStyle(fontSize: 12))
    : Wrap(spacing: 6, children: [
        for (final r in dets)
          FilterChip(
              label: Text(r.$2),
              selected: choisis.contains(r.$1),
              onSelected: (v) => maj(() => v ? choisis.add(r.$1) : choisis.remove(r.$1))),
      ]);

Widget _titreBloc(String t) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)));

Future<String?> _dialogue(BuildContext context, String titre, Widget Function(StateSetter) contenu,
        {bool supprimable = false}) =>
    showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, maj) => AlertDialog(
          title: Text(titre),
          content: SizedBox(width: 420, child: SingleChildScrollView(child: contenu(maj))),
          actions: [
            if (supprimable) TextButton(onPressed: () => Navigator.pop(ctx, 'supprimer'), child: const Text('Supprimer')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );

Future<void> editerItineraire(BuildContext context, EditorController c, SimSession s, [Itineraire? it]) async {
  var nom = it?.nom ?? 'Itinéraire ${c.layout.automatismes.itineraires.length + 1}';
  final positions = {...?it?.positions};
  final r = await _dialogue(
      context,
      it == null ? 'Nouvel itinéraire' : 'Itinéraire',
      (maj) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFormField(
                key: const ValueKey('itineraire-nom'),
                initialValue: nom,
                decoration: const InputDecoration(labelText: 'Nom (ex. Gare → voie 2)'),
                onChanged: (v) => nom = v),
            TextButton(
                key: const ValueKey('itineraire-actuel'),
                onPressed: () => maj(() {
                      for (final a in _aiguillages(c)) {
                        positions[a.id] = s.etatRail(a.id);
                      }
                    }),
                child: const Text('Prendre les positions actuelles')),
            for (final a in _aiguillages(c))
              KeyedSubtree(key: ValueKey('it-${a.id}-${positions[a.id]}'), child: _choixPosition(c, a, positions, maj)),
          ]),
      supprimable: it != null);
  if (r == null) return;
  final liste = c.layout.automatismes.itineraires;
  c.appliquer(() {
    if (r == 'supprimer') {
      liste.remove(it);
    } else if (it == null) {
      liste.add(Itineraire(_idLibre('I', liste.map((x) => x.id)), nom.trim(), positions));
    } else {
      it.nom = nom.trim();
      it.positions
        ..clear()
        ..addAll(positions);
    }
  });
}

Future<void> editerFeu(BuildContext context, EditorController c, {required Feu feu}) async {
  final a = c.layout.automatismes;
  final f = Feu.fromJson(feu.toJson());
  final r = await _dialogue(
      context,
      f.nom,
      (maj) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFormField(
                initialValue: f.nom, decoration: const InputDecoration(labelText: 'Nom'), onChanged: (v) => f.nom = v),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('À gauche de la voie'),
                value: f.aGauche,
                onChanged: (v) => maj(() => f.aGauche = v)),
            _titreBloc('Rouge quand un détecteur est actif'),
            _puces(_detecteurs(c), f.detecteurs, maj),
            _choix<String>('Rouge quand ce canton est occupé', f.canton, {for (final x in _sections(c)) x.id: x.nom},
                (v) => maj(() => f.canton = v)),
            if (_aiguillages(c).isNotEmpty) _titreBloc('Rouge sauf si'),
            for (final x in _aiguillages(c)) _choixPosition(c, x, f.exige, maj),
            if (_aiguillages(c).isNotEmpty) _titreBloc('Orange si'),
            for (final x in _aiguillages(c)) _choixPosition(c, x, f.ralentir, maj),
            _choix<String>('Orange si ce feu est rouge', f.suivant,
                {for (final x in a.feux) if (x.id != f.id) x.id: x.nom}, (v) => maj(() => f.suivant = v)),
            const SizedBox(height: 8),
            const Text('Toucher le feu sur le plan : rouge forcé. Câblage : bouton « Auto ».',
                style: TextStyle(fontSize: 12)),
          ]),
      supprimable: true);
  if (r == null) return;
  if (r == 'supprimer') {
    c.retirerAutomatisme(f.id);
    return;
  }
  c.appliquer(() {
    final i = a.feux.indexWhere((x) => x.id == f.id);
    if (i >= 0) a.feux[i] = f;
  });
}

Future<void> editerCanton(BuildContext context, EditorController c, Section section) async {
  final a = c.layout.automatismes;
  final ancien = a.canton(section.id);
  final x = ancien == null ? Canton(section.id) : Canton.fromJson(ancien.toJson());
  final autres = {for (final v in _sections(c)) if (v.id != section.id) v.id: v.nom};
  final r = await _dialogue(
      context,
      'Canton ${section.nom}',
      (maj) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _titreBloc('Détecteurs de ce canton (à son entrée)'),
            _puces(_detecteurs(c), x.detecteurs, maj),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Détecteurs à impulsion (rail de contact)'),
                subtitle: const Text('Occupé jusqu\'au passage dans le canton suivant. '
                    'Non : occupé tant que le détecteur est actif.'),
                value: x.parImpulsion,
                onChanged: (v) => maj(() => x.parImpulsion = v)),
            _titreBloc('Cantons suivants (marche avant)'),
            for (final (i, suite) in x.suites.indexed)
              Row(children: [
                Expanded(
                  child: Text(
                      '→ ${autres[suite.section] ?? suite.section}'
                      '${suite.si.isEmpty ? '' : ' si ${suite.si.entries.map((e) => '${e.key}=${e.value + 1}').join(', ')}'}',
                      style: const TextStyle(fontSize: 13)),
                ),
                IconButton(onPressed: () => maj(() => x.suites.removeAt(i)), icon: const Icon(Icons.close, size: 18)),
              ]),
            TextButton(
                onPressed: autres.isEmpty
                    ? null
                    : () async {
                        final suite = await _nouvelleSuite(context, c, autres);
                        if (suite != null) maj(() => x.suites.add(suite));
                      },
                child: const Text('Ajouter un canton suivant')),
          ]),
      supprimable: ancien != null);
  if (r == null) return;
  c.appliquer(() {
    a.cantons.removeWhere((v) => v.section == section.id);
    if (r == 'ok') a.cantons.add(x);
  });
}

Future<Suite?> _nouvelleSuite(BuildContext context, EditorController c, Map<String, String> sections) async {
  String? cible = sections.keys.first;
  final si = <String, int>{};
  final r = await _dialogue(
      context,
      'Canton suivant',
      (maj) => Column(children: [
            _choix<String>('Section', cible, sections, (v) => maj(() => cible = v)),
            if (_aiguillages(c).isNotEmpty) _titreBloc('Seulement si (facultatif)'),
            for (final a in _aiguillages(c)) _choixPosition(c, a, si, maj),
          ]));
  return r == 'ok' && cible != null ? Suite(cible!, si) : null;
}

/// Sections « Itinéraires », « Feux », « Cantons » du panneau de pilotage.
List<Widget> sectionsAutomatismes(BuildContext context, SimSession s, {bool invite = false}) {
  final c = s.c;
  final p = Pal.of(context);
  final a = c.layout.automatismes;
  Widget titre(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w700, color: p.texteFaible)),
      );
  Widget modifier(VoidCallback f) =>
      IconButton(tooltip: 'Modifier', visualDensity: VisualDensity.compact, onPressed: f, icon: const Icon(Icons.edit, size: 18));
  const feux = {CouleurFeu.rouge: Color(0xFFE53935), CouleurFeu.orange: Color(0xFFFFA000), CouleurFeu.vert: Color(0xFF43A047)};

  return [
    if (_aiguillages(c).isNotEmpty) ...[
      titre('Itinéraires'),
      for (final it in a.itineraires)
        Row(children: [
          Expanded(
            child: FilledButton.tonal(
              key: ValueKey('itineraire-${it.id}'),
              onPressed: s.itineraireEnCours != null
                  ? null
                  : () async {
                      final refus = await s.lancerItineraire(it);
                      if (refus.isNotEmpty && context.mounted) _message(context, refus.join('\n'));
                    },
              child: Text(s.itineraireEnCours == it.id ? '${it.nom}…' : it.nom),
            ),
          ),
          if (!invite) modifier(() => editerItineraire(context, c, s, it)),
        ]),
      if (!invite)
        TextButton(
            key: const ValueKey('itineraire-nouveau'),
            onPressed: () => editerItineraire(context, c, s),
            child: const Text('Nouvel itinéraire')),
    ],
    if (a.feux.isNotEmpty) ...[
      titre('Feux de signalisation'),
      for (final f in a.feux)
        Row(children: [
          Icon(Icons.circle, size: 14, color: feux[c.couleursFeux[f.id]] ?? p.texteFaible),
          const SizedBox(width: 8),
          Expanded(child: Text(f.nom, style: const TextStyle(fontSize: 14))),
          TextButton(onPressed: () => s.forcerFeu(f.id), child: Text(s.feuxForces.contains(f.id) ? 'Auto' : 'Rouge')),
          if (!invite) modifier(() => editerFeu(context, c, feu: f)),
        ]),
    ],
    if (a.passages.isNotEmpty) ...[
      titre('Passages à niveau'),
      for (final x in a.passages)
        Row(children: [
          Icon(Icons.circle, size: 14, color: c.passagesFermes.contains(x.id) ? feux[CouleurFeu.rouge] : p.texteFaible),
          const SizedBox(width: 8),
          Expanded(child: Text(x.nom, style: const TextStyle(fontSize: 14))),
          TextButton(
              key: ValueKey('passage-${x.id}'),
              onPressed: () => s.basculerPassage(x.id),
              child: Text(c.passagesFermes.contains(x.id) ? 'Ouvrir' : 'Fermer')),
        ]),
    ],
    if (a.gares.isNotEmpty) ...[
      titre('Gares'),
      for (final g in a.gares)
        Builder(builder: (context) {
          final sid = c.sectionDe(g.pos);
          return Row(children: [
            Expanded(
                child: Text('${g.nom}${sid == null ? ' (hors section)' : ' · section ${c.section(sid)?.nom ?? sid}'}',
                    style: const TextStyle(fontSize: 14))),
            TextButton(
                key: ValueKey('gare-${g.id}'),
                onPressed: sid == null ? null : () => s.arreterGare(g),
                child: Text(sid != null && s.section(sid).pct > 0 ? 'Arrêter' : 'À l\'arrêt')),
          ]);
        }),
    ],
    if (!invite && _detecteurs(c).isNotEmpty) ...[
      titre('Détecteurs (toucher pour simuler)'),
      Wrap(spacing: 6, children: [
        for (final r in _detecteurs(c))
          FilterChip(
              key: ValueKey('detecteur-${r.$1}'),
              label: Text(r.$2),
              selected: c.occupation.detecteurs.contains(r.$1),
              onSelected: (v) => s.signalerDetecteur(r.$1, v)),
      ]),
    ],
    if (!invite && _sections(c).length > 1) ...[
      titre('Anti-collision par cantons'),
      SwitchListTile(
          key: const ValueKey('anti-collision'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Actif'),
          subtitle: const Text('Dépend de détecteurs fiables : surveillez les trains.'),
          value: a.antiCollision,
          onChanged: s.activerAntiCollision),
      for (final x in _sections(c))
        Row(children: [
          Expanded(
              child: Text(
                  'Canton ${x.nom} · ${a.canton(x.id) == null ? 'non réglé' : c.occupation.occupe(a, x.id) ? 'OCCUPÉ' : 'libre'}',
                  style: const TextStyle(fontSize: 13))),
          if (a.canton(x.id)?.parImpulsion == true && c.occupation.occupe(a, x.id))
            TextButton(onPressed: () => s.libererCanton(x.id), child: const Text('Libérer')),
          modifier(() => editerCanton(context, c, x)),
        ]),
    ],
  ];
}
