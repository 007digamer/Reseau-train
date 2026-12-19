// V5.9 : itinéraires de gare à gare — liste, lancement, éditeur.
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/sim_session.dart';
import '../model/automatismes.dart';
import '../theme/theme.dart';

String _idLibre(Iterable<String> pris) {
  var n = 1;
  while (pris.contains('I$n')) {
    n++;
  }
  return 'I$n';
}

const _nomsMode = {
  ModeItineraire.uneFois: 'Une fois',
  ModeItineraire.boucle: 'En boucle',
  ModeItineraire.allerRetour: 'Aller-retour',
};
const _nomsChemin = {
  ChoixChemin.plusCourt: 'Le plus court',
  ChoixChemin.moinsAiguillages: 'Le moins d\'aiguillages',
};
const _nomsDepart = {
  DepartItineraire.maintenant: 'Tout de suite',
  DepartItineraire.heure: 'À une heure (horloge du réseau)',
  DepartItineraire.detecteur: 'Quand un détecteur s\'active',
};

/// Résumé d'un itinéraire : « Lyon → Paris → Lyon · boucle ».
String resumeItineraire(EditorController c, Itineraire it) {
  if (!it.gareAGare) return '${it.positions.length} aiguillage(s)';
  final gares = c.layout.automatismes.gares;
  String nom(String id) => gares.where((g) => g.id == id).map((g) => g.nom).firstOrNull ?? '?';
  return '${it.etapes.map((e) => nom(e.gare)).join(' → ')} · ${_nomsMode[it.mode]!.toLowerCase()}';
}

/// Lance l'itinéraire (choix du train si besoin) et affiche le refus éventuel.
Future<void> lancerItineraireUi(BuildContext context, SimSession s, Itineraire it) async {
  final c = s.c;
  String? train = it.train;
  if (train == null) {
    final posés = [for (final t in c.layout.trains) if (t.position != null) t];
    if (posés.isEmpty) {
      _message(context, 'Aucun train posé sur le plan.');
      return;
    }
    if (posés.length == 1) {
      train = posés.first.id;
    } else {
      train = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(title: const Text('Quel train ?'), children: [
                for (final t in posés)
                  SimpleDialogOption(
                      key: ValueKey('it-train-${t.id}'),
                      onPressed: () => Navigator.pop(ctx, t.id),
                      child: Text(t.nom)),
              ]));
      if (train == null) return;
    }
  }
  final refus = s.missions.lancer(it, train: train);
  if (refus != null && context.mounted) _message(context, refus);
}

void _message(BuildContext context, String t) => ScaffoldMessenger.maybeOf(context)
    ?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 5)));

/// Lignes de la section « Itinéraires » du panneau de pilotage.
List<Widget> lignesItineraires(BuildContext context, SimSession s,
    {bool invite = false,
    required Widget Function(VoidCallback) modifier,
    required void Function(Itineraire) editerAncien}) {
  final c = s.c;
  final p = Pal.of(context);
  final a = c.layout.automatismes;
  return [
    for (final it in a.itineraires)
      if (it.gareAGare)
        Builder(builder: (context) {
          final m = s.missions.de(it.id);
          final enCours = s.missions.enCours(it.id);
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: FilledButton.tonal(
                    key: ValueKey('itineraire-${it.id}'),
                    onPressed: () =>
                        enCours ? s.missions.arreter(it.id) : lancerItineraireUi(context, s, it),
                    child: Text(enCours ? 'Arrêter : ${it.nom}' : it.nom, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (!invite) modifier(() => editerItineraireGares(context, c, it)),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 2),
                child: Text(
                    m != null && (enCours || m.etat == EtatMission.erreur || m.etat == EtatMission.finie)
                        ? '${s.c.layout.trains.where((t) => t.id == m.train).map((t) => t.nom).firstOrNull ?? m.train} : ${m.message}'
                        : resumeItineraire(c, it),
                    key: ValueKey('itineraire-etat-${it.id}'),
                    style: TextStyle(fontSize: 11.5, color: m?.etat == EtatMission.erreur ? Colors.red : p.texteFaible)),
              ),
            ]),
          );
        })
      else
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
          if (!invite) modifier(() => editerAncien(it)),
        ]),
  ];
}

Widget _champ(String cle, String label, String valeur, ValueChanged<String> onChanged, {double? largeur, String? aide}) {
  final f = TextFormField(
      key: ValueKey(cle),
      initialValue: valeur,
      keyboardType: TextInputType.text,
      decoration: InputDecoration(labelText: label, helperText: aide, isDense: true),
      onChanged: onChanged);
  return largeur == null ? f : SizedBox(width: largeur, child: f);
}

Widget _liste<T>(String cle, String titre, T valeur, Map<T, String> options, ValueChanged<T> onChange) => Row(children: [
      Expanded(child: Text(titre, style: const TextStyle(fontSize: 13))),
      DropdownButton<T>(
        key: ValueKey(cle),
        value: valeur,
        items: [for (final e in options.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value))],
        onChanged: (v) {
          if (v != null) onChange(v);
        },
      ),
    ]);

double? _nombre(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

/// Éditeur d'un itinéraire de gare à gare ([it] null : nouvel itinéraire).
Future<void> editerItineraireGares(BuildContext context, EditorController c, [Itineraire? it]) async {
  final a = c.layout.automatismes;
  final gares = {for (final g in a.gares) g.id: g.nom};
  if (gares.length < 2) {
    _message(context, 'Il faut au moins deux gares (onglet Gares du mode auto, ou Automatismes) pour créer un itinéraire.');
    return;
  }
  final x = it == null
      ? Itineraire(_idLibre(a.itineraires.map((v) => v.id)), 'Itinéraire ${a.itineraires.length + 1}', null,
          [EtapeItineraire(gares.keys.first), EtapeItineraire(gares.keys.elementAt(1))])
      : Itineraire.fromJson(it.toJson());
  final dets = c.detecteursDisponibles();
  final sections = [for (final v in c.layout.sections) if (c.topo.sectionsAlimentees.contains(v.id)) v];
  var heure = ecrireHeure(x.heure);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => AlertDialog(
        title: Text(it == null ? 'Nouvel itinéraire' : 'Itinéraire'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _champ('it-nom', 'Nom', x.nom, (v) => x.nom = v),
              const SizedBox(height: 8),
              _liste<String?>('it-train', 'Train', x.train, {
                null: 'Choisi au lancement',
                for (final t in c.layout.trains) t.id: t.nom,
              }, (v) => maj(() => x.train = v)),
              const SizedBox(height: 10),
              const Text('Gares, dans l\'ordre', style: TextStyle(fontWeight: FontWeight.w600)),
              for (var i = 0; i < x.etapes.length; i++)
                Padding(
                  key: ValueKey('it-etape-$i-${x.etapes[i].gare}'),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 2, children: [
                    Text('${i + 1}.'),
                    DropdownButton<String>(
                      key: ValueKey('it-gare-$i'),
                      value: gares.containsKey(x.etapes[i].gare) ? x.etapes[i].gare : null,
                      items: [for (final e in gares.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                      onChanged: (v) => maj(() => x.etapes[i].gare = v ?? x.etapes[i].gare),
                    ),
                    FilterChip(
                        key: ValueKey('it-arret-$i'),
                        label: Text(x.etapes[i].arret ? 'S\'arrête' : 'Passe sans s\'arrêter'),
                        selected: x.etapes[i].arret,
                        onSelected: (v) => maj(() => x.etapes[i].arret = v)),
                    _champ('it-attente-$i', 'Attente (s)', x.etapes[i].attente?.toString() ?? '',
                        (v) => x.etapes[i].attente = _nombre(v),
                        largeur: 90),
                    _champ('it-vitesse-$i', 'Vitesse (%)', x.etapes[i].vitesse?.toString() ?? '',
                        (v) => x.etapes[i].vitesse = _nombre(v),
                        largeur: 90),
                    IconButton(
                        tooltip: 'Monter',
                        visualDensity: VisualDensity.compact,
                        onPressed: i == 0
                            ? null
                            : () => maj(() {
                                  final e = x.etapes.removeAt(i);
                                  x.etapes.insert(i - 1, e);
                                }),
                        icon: const Icon(Icons.arrow_upward, size: 18)),
                    IconButton(
                        key: ValueKey('it-retirer-$i'),
                        tooltip: 'Retirer',
                        visualDensity: VisualDensity.compact,
                        onPressed: x.etapes.length <= 2 ? null : () => maj(() => x.etapes.removeAt(i)),
                        icon: const Icon(Icons.close, size: 18)),
                  ]),
                ),
              TextButton.icon(
                  key: const ValueKey('it-ajout-gare'),
                  onPressed: () => maj(() => x.etapes.add(EtapeItineraire(gares.keys.first))),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Ajouter une gare')),
              const Divider(),
              _liste<ModeItineraire>('it-mode', 'Répétition', x.mode, _nomsMode, (v) => maj(() => x.mode = v)),
              _liste<ChoixChemin>('it-chemin', 'Chemin', x.chemin, _nomsChemin, (v) => maj(() => x.chemin = v)),
              Row(children: [
                Expanded(
                    child: _champ('it-attente', 'Attente par défaut (s)', x.attente?.toString() ?? '',
                        (v) => x.attente = _nombre(v),
                        aide: 'Vide : réglage du mode auto')),
                const SizedBox(width: 12),
                Expanded(
                    child: _champ('it-vitesse', 'Vitesse par défaut (%)', x.vitesse?.toString() ?? '',
                        (v) => x.vitesse = _nombre(v),
                        aide: 'Vide : réglage du mode auto')),
              ]),
              SwitchListTile(
                  key: const ValueKey('it-reroutage'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Chercher un autre chemin si celui-ci est occupé'),
                  subtitle: const Text('Sinon le train attend que la voie se libère.'),
                  value: x.reroutage,
                  onChanged: (v) => maj(() => x.reroutage = v)),
              if (sections.isNotEmpty) ...[
                const Text('Sections à éviter', style: TextStyle(fontWeight: FontWeight.w600)),
                Wrap(spacing: 6, children: [
                  for (final v in sections)
                    FilterChip(
                        key: ValueKey('it-eviter-${v.id}'),
                        label: Text(v.nom),
                        selected: x.eviter.contains(v.id),
                        onSelected: (s) => maj(() => s ? x.eviter.add(v.id) : x.eviter.remove(v.id))),
                ]),
              ],
              const Divider(),
              _liste<DepartItineraire>('it-depart', 'Départ', x.depart, _nomsDepart, (v) => maj(() => x.depart = v)),
              if (x.depart == DepartItineraire.heure)
                _champ('it-heure', 'Heure (HH:MM)', heure, (v) {
                  heure = v;
                  final m = lireHeure(v);
                  if (m != null) x.heure = m;
                }, largeur: 140),
              if (x.depart == DepartItineraire.detecteur)
                _liste<String?>('it-detecteur', 'Détecteur', dets.any((d) => d.$1 == x.detecteur) ? x.detecteur : null, {
                  null: '—',
                  for (final d in dets) d.$1: d.$2,
                }, (v) => maj(() => x.detecteur = v)),
            ]),
          ),
        ),
        actions: [
          if (it != null) TextButton(onPressed: () => Navigator.pop(ctx, 'supprimer'), child: const Text('Supprimer')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              key: const ValueKey('it-enregistrer'),
              onPressed: () => Navigator.pop(ctx, 'ok'),
              child: const Text('Enregistrer')),
        ],
      ),
    ),
  );
  if (r == null) return;
  c.appliquer(() {
    if (r == 'supprimer') {
      a.itineraires.removeWhere((v) => v.id == x.id);
      return;
    }
    x.nom = x.nom.trim().isEmpty ? x.id : x.nom.trim();
    final i = a.itineraires.indexWhere((v) => v.id == x.id);
    if (i >= 0) {
      a.itineraires[i] = x;
    } else {
      a.itineraires.add(x);
    }
  });
}
