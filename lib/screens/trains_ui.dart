// V5 : trains dans le pilotage (placer, identifier, vitesses apprises).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/conduite.dart';
import '../logic/parcours.dart';
import '../logic/sim_session.dart';
import '../logic/suivi_trains.dart';
import '../model/trains.dart';
import '../theme/theme.dart';

const List<int> _couleurs = [0xFFAE5F40, 0xFF1565C0, 0xFF2E7D32, 0xFF6A1B9A, 0xFFF9A825, 0xFF00838F];

String _nomIls(EditorController c, String id) =>
    c.layout.automatismes.point(id)?.nom ?? 'Rail $id';

String _etatTrain(SimSession s, TrainSimple t) {
  final c = s.c;
  final p = c.suivi.marche(t, c.planVoie, s.alimSection);
  final appris = t.mesures.length;
  final tronc = '$appris tronçon${appris > 1 ? 's' : ''} appris';
  if (p == null) return 'non placé · $tronc';
  final e = c.suivi.etats[t.id];
  final section = c.planVoie.section(p);
  return [
    if (section != null) 'canton ${c.section(section)?.nom ?? section}',
    if (e != null && !e.sensConnu) 'sens inconnu (attend un 2ᵉ ILS)',
    if (e != null && e.vitesse > 0) '${e.vitesse.round()} mm/s',
    if (e != null && e.vitesse > 0 && e.attendu != null) 'vers ${_nomIls(c, e.attendu!)}',
    if (e?.incertain ?? false) 'position incertaine',
    tronc,
  ].join(' · ');
}

/// Bloc « Trains » du panneau de pilotage.
List<Widget> sectionTrains(BuildContext context, SimSession s) {
  final c = s.c;
  final p = Pal.of(context);
  final trains = [...c.layout.trains, ...c.suivi.inconnus];
  return [
    Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text('TRAINS',
          style: TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w700, color: p.texteFaible)),
    ),
    // La position et la vitesse changent sans reconstruire tout le panneau.
    ValueListenableBuilder<int>(
      valueListenable: c.trainsChange,
      builder: (context, _, __) => Column(children: [
        for (final t in trains)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: Color(t.couleur), shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  key: ValueKey('train-${t.id}'),
                  onTap: SuiviTrains.estInconnu(t) ? null : () => dialogueTrain(context, s, t),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.nom, style: const TextStyle(fontSize: 14)),
                    Text(_etatTrain(s, t), style: TextStyle(fontSize: 11.5, color: p.texteDoux)),
                  ]),
                ),
              ),
              if (SuiviTrains.estInconnu(t)) ...[
                PopupMenuButton<String>(
                  key: ValueKey('identifier-${t.id}'),
                  tooltip: 'C\'est quel train ?',
                  icon: const Icon(Icons.help_outline, size: 20),
                  onSelected: (id) => s.identifierTrain(t.id, id),
                  itemBuilder: (_) =>
                      [
                    for (final x in c.layout.trains)
                      if (x.ecartement == t.ecartement) PopupMenuItem(value: x.id, child: Text('C\'est ${x.nom}'))
                  ],
                ),
                IconButton(
                    tooltip: 'Ignorer',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => s.retirerTrain(t.id)),
              ] else ...[
                IconButton(
                  key: ValueKey('placer-${t.id}'),
                  tooltip: 'Placer sur un rail',
                  icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                  onPressed: () => c.placement.value = t.id,
                ),
                PopupMenuButton<String>(
                  key: ValueKey('menu-train-${t.id}'),
                  tooltip: 'Plus',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (a) {
                    switch (a) {
                      case 'modifier':
                        dialogueTrain(context, s, t);
                      case 'retirer':
                        s.retirerTrain(t.id);
                      case 'supprimer':
                        supprimerTrain(context, s, t);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'modifier', child: Text('Modifier')),
                    if (t.position != null) const PopupMenuItem(value: 'retirer', child: Text('Retirer du plan')),
                    PopupMenuItem(
                        key: ValueKey('supprimer-${t.id}'), value: 'supprimer', child: const Text('Supprimer le train')),
                  ],
                ),
              ],
            ]),
          ),
      ]),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('nouveau-train'),
        onPressed: () => ajouterTrain(c),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Ajouter un train'),
      ),
    ),
  ];
}

/// Supprime définitivement un train (après confirmation) et ses réglages auto.
Future<void> supprimerTrain(BuildContext context, SimSession s, TrainSimple t) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Supprimer « ${t.nom} » ?'),
      content: const Text('Le train, ses vitesses apprises et son carnet d\'entretien seront perdus.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(key: const ValueKey('confirmer-suppression'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
      ],
    ),
  );
  if (ok != true) return;
  s.retirerTrain(t.id);
  s.c.appliquer(() {
    s.c.layout.trains.removeWhere((x) => x.id == t.id);
    s.c.layout.automatismes.auto.trains.remove(t.id);
  });
}

TrainSimple ajouterTrain(EditorController c) {
  var n = 1;
  while (c.layout.trains.any((t) => t.id == 'T$n')) {
    n++;
  }
  final t = TrainSimple('T$n', nom: 'Train $n', couleur: _couleurs[(n - 1) % _couleurs.length]);
  c.appliquer(() => c.layout.trains.add(t));
  return t;
}

/// Nom, longueur, vitesses apprises.
Future<void> dialogueTrain(BuildContext context, SimSession s, TrainSimple t) async {
  final c = s.c;
  var nom = t.nom;
  var longueur = '${t.longueurMm.round()}';
  var effacer = false;
  var ecartement = t.ecartement;
  final presets = List<double>.of(t.presets);
  final regle = c.layout.automatismes.auto.trains[t.id];
  final aut = c.layout.automatismes.auto;
  var accel = '${(regle?.accel ?? aut.accel).round()}';
  var frein = '${(regle?.frein ?? aut.frein).round()}';
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => AlertDialog(
        title: Text(t.nom),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(initialValue: nom, decoration: const InputDecoration(labelText: 'Nom'), onChanged: (v) => nom = v),
              TextFormField(
                  initialValue: longueur,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Longueur de la rame (mm)'),
                  onChanged: (v) => longueur = v),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                key: const ValueKey('train-ecartement'),
                segments: const [
                  ButtonSegment(value: 'HO', label: Text('HO')),
                  ButtonSegment(value: 'HOe', label: Text('HOe')),
                ],
                selected: {ecartement},
                onSelectionChanged: (v) => maj(() => ecartement = v.first),
              ),
              const SizedBox(height: 12),
              const Text('Conduite', style: TextStyle(fontWeight: FontWeight.w600)),
              Row(children: [
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextFormField(
                          key: ValueKey('preset-train-$i'),
                          initialValue: '${presets[i].round()}',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: '${kNomsPresets[i]} (%)'),
                          onChanged: (v) => presets[i] = (double.tryParse(v) ?? presets[i]).clamp(5, 100).toDouble()),
                    ),
                  ),
              ]),
              Row(children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: TextFormField(
                        key: const ValueKey('train-accel'),
                        initialValue: accel,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Démarrage (% par s)'),
                        onChanged: (v) => accel = v),
                  ),
                ),
                Expanded(
                  child: TextFormField(
                      key: const ValueKey('train-frein'),
                      initialValue: frein,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Freinage (% par s)'),
                      onChanged: (v) => frein = v),
                ),
              ]),
              const SizedBox(height: 12),
              const Text('Vitesses apprises', style: TextStyle(fontWeight: FontWeight.w600)),
              if (t.mesures.isEmpty || effacer)
                const Text('Aucune : faites rouler le train sur au moins deux ILS.', style: TextStyle(fontSize: 12))
              else
                for (final e in t.mesures.entries)
                  Text(
                      '${e.key.split('>').map((i) => _nomIls(c, i)).join(' → ')} : '
                      '${(e.value.entries.toList()..sort((a, b) => a.key - b.key)).map((m) => '${m.key} % = ${m.value.round()} mm/s').join(', ')}',
                      style: const TextStyle(fontSize: 12)),
              if (t.mesures.isNotEmpty)
                TextButton(onPressed: () => maj(() => effacer = true), child: const Text('Effacer les vitesses')),
            ]),
          ),
        ),
        actions: [
          if (t.position != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 'retirer'), child: const Text('Retirer du plan')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'supprimer'), child: const Text('Supprimer')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('Enregistrer')),
        ],
      ),
    ),
  );
  if (r == null) return;
  if (r == 'retirer') return s.retirerTrain(t.id);
  if (r == 'supprimer') return context.mounted ? supprimerTrain(context, s, t) : null;
  // V5.3 : changer d'écartement retire le train de l'ancienne voie.
  if (ecartement != t.ecartement && t.position != null) s.retirerTrain(t.id);
  c.appliquer(() {
    if (nom.trim().isNotEmpty) t.nom = nom.trim();
    t.ecartement = ecartement;
    t.longueurMm = (double.tryParse(longueur) ?? t.longueurMm).clamp(40, 2000).toDouble();
    t.presets = presets;
    // La progressivité du train n'est enregistrée que si elle diffère de la générale.
    final a = double.tryParse(accel), f = double.tryParse(frein);
    final rt = c.layout.automatismes.auto.trains[t.id];
    if (rt != null || (a != null && a.round() != aut.accel.round()) || (f != null && f.round() != aut.frein.round())) {
      final x = c.layout.automatismes.auto.train(t.id);
      if (a != null) x.accel = a.clamp(1, 100).toDouble();
      if (f != null) x.frein = f.clamp(1, 100).toDouble();
    }
  });
  if (effacer) c.noter(t.mesures.clear);
}

/// Place le train en attente au rail touché : sens de marche à choisir.
Future<void> dialoguePlacement(BuildContext context, SimSession s, String train, Offset monde,
    {Set<String>? parmi}) async {
  final c = s.c;
  final t = c.layout.trains.where((x) => x.id == train).firstOrNull;
  final point = c.pointVoieSous(monde, parmi: parmi);
  if (t == null) {
    c.placement.value = null;
    return;
  }
  if (point == null) return; // à côté de la voie : on attend un autre toucher
  final voie = c.planVoie.ecartement(point.rail);
  if (voie != t.ecartement) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('« ${t.nom} » est un train ${t.ecartement} : voie $voie. '
            'Changer son écartement en touchant son nom.')));
    return;
  }
  final cap = c.planVoie.pose(point)!.cap;
  var recule = t.recule;
  final sens = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => AlertDialog(
        title: Text('Placer « ${t.nom} » (aimant au point touché)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Sens de marche :'),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final d in const [1, -1])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: IconButton.filledTonal(
                  key: ValueKey('sens-$d'),
                  iconSize: 36,
                  onPressed: () => Navigator.pop(ctx, d),
                  icon: Transform.rotate(
                      angle: (d > 0 ? cap : cap + 180) * math.pi / 180, child: const Icon(Icons.arrow_forward)),
                ),
              ),
          ]),
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('La loco roule en marche arrière'),
              value: recule,
              onChanged: (v) => maj(() => recule = v ?? false)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler'))],
      ),
    ),
  );
  if (sens == null) return;
  c.placement.value = null;
  s.placerTrain(t.id, PointVoie(point.rail, point.chemin, point.t, sens), recule: recule);
}
