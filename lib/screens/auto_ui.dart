// V5.2 : écran « Mode auto » : marche, gares, trains. Les sons se règlent dans
// Conception (screens/sons_ui.dart).
import 'dart:async';

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/auto_trains.dart';
import '../logic/sim_session.dart';
import '../model/automatismes.dart';
import '../model/horaires.dart';
import '../model/trains.dart';
import 'briques.dart';

Future<void> ouvrirAuto(BuildContext context, SimSession s) => Navigator.of(context)
    .push<void>(MaterialPageRoute(builder: (_) => EcranAuto(session: s), fullscreenDialog: true));

class EcranAuto extends StatefulWidget {
  const EcranAuto({super.key, required this.session});
  final SimSession session;

  @override
  State<EcranAuto> createState() => _EcranAutoState();
}

class _EcranAutoState extends State<EcranAuto> with BriquesReglages<EcranAuto> {
  SimSession get s => widget.session;
  @override
  EditorController get ctrl => s.c;
  ReglagesAuto get r => s.c.layout.automatismes.auto;
  Timer? _rafraichir;

  @override
  void initState() {
    super.initState();
    _rafraichir = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && s.modeAuto) setState(() {});
    });
  }

  @override
  void dispose() {
    _rafraichir?.cancel();
    super.dispose();
  }

  void _maj(VoidCallback f) => maj(f);

  // ---------------------------------------------------------- marche
  String _etatTrain(TrainSimple t) {
    final p = s.pilote;
    if (t.position == null) return 'Pas placé sur le plan';
    if (!r.train(t.id).auto) return 'Conduite manuelle (mode auto désactivé pour ce train)';
    final e = p?.etats[t.id];
    if (e == null) return 'Prêt';
    String gare(String? id) =>
        s.c.layout.automatismes.gares.where((g) => g.id == id).firstOrNull?.nom ?? 'gare';
    switch (e.phase) {
      case PhaseAuto.roule:
        return 'Roule à ${e.pct.round()} %';
      case PhaseAuto.freine:
        return 'Freine pour ${gare(e.gare)}';
      case PhaseAuto.attente:
        final h = e.departHeure;
        return 'À ${gare(e.gare)}, départ ${h != null ? 'à ${ecrireHeure(h)}' : 'dans ${p!.secondesRestantes(t.id).ceil()} s'}';
      case PhaseAuto.manuel:
        return 'Repris à la main';
    }
  }

  Widget _marche() => bPage([
        FilledButton.icon(
          key: const ValueKey('auto-demarrer'),
          icon: Icon(s.modeAuto ? Icons.stop : Icons.play_arrow),
          label: Text(s.modeAuto ? 'Arrêter le mode auto' : 'Démarrer le mode auto'),
          onPressed: () {
            if (s.modeAuto) {
              s.arreterAuto();
            } else {
              final refus = s.demarrerAuto();
              if (refus != null) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(refus)));
              }
            }
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            icon: const Icon(Icons.dangerous_outlined),
            label: const Text('Tout arrêter (urgence)'),
            onPressed: () => setState(s.toutArreter)),
        if (s.pilote != null && r.horloge) bTitre('Heure du réseau : ${ecrireHeure(s.pilote!.minute)}'),
        bTitre('Trains'),
        for (final t in s.c.layout.trains)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.nom),
            subtitle: Text(_etatTrain(t)),
            trailing: Wrap(children: [
              if (s.pilote?.etats[t.id]?.phase == PhaseAuto.manuel)
                TextButton(
                    onPressed: () => setState(() => s.rendreAuto(t.id)), child: const Text('Rendre à l\'auto')),
            ]),
          ),
        bAide('Une commande manuelle sur la section d\'un train reprend la main sur lui. '
            'Pour des arrêts indépendants, chaque train doit avoir sa propre section.'),
        bTitre('Réglages généraux'),
        bBascule('Promenade au hasard', r.hasard, (v) => r.hasard = v),
        if (r.hasard) ...[
          bAide('Les trains choisissent leur branche au hasard aux aiguillages libres. '
              'Les itinéraires, eux, suivent toujours leur trajet exact.'),
          bCurseur('Probabilité de s\'arrêter en gare', r.probArret, 0, 100, (v) => r.probArret = v, pas: 5, unite: '%'),
        ],
        bCurseur('Attente en gare', r.attente, 0, 120, (v) => r.attente = v, unite: 's'),
        bCurseur('Attente aléatoire en plus', r.alea, 0, 60, (v) => r.alea = v, unite: 's'),
        bCurseur('Vitesse par défaut', r.vitesse, 10, 100, (v) => r.vitesse = v, pas: 5, unite: '%'),
        bCurseur('Accélération', r.accel, 5, 100, (v) => r.accel = v, pas: 5, unite: '%/s'),
        bCurseur('Freinage', r.frein, 5, 100, (v) => r.frein = v, pas: 5, unite: '%/s'),
        bTitre('Horloge et horaires'),
        bBascule('Utiliser les horaires', r.horloge, (v) => r.horloge = v),
        if (r.horloge) ...[
          bCurseur('Heure au démarrage', r.heureDebut / 60, 0, 23, (v) => r.heureDebut = v.round() * 60, unite: 'h'),
          bCurseur('Horloge accélérée', r.facteur, 1, 60, (v) => r.facteur = v, unite: '×'),
          bAide('Les heures de départ se règlent dans l\'onglet Gares.'),
        ],
      ]);

  // ---------------------------------------------------------- gares
  Widget _gare(Gare g) {
    final x = r.gare(g.id);
    String depart(Depart d) =>
        '${ecrireHeure(d.minute)}${d.train == null ? '' : ' · ${s.c.layout.trains.where((t) => t.id == d.train).firstOrNull?.nom ?? d.train}'}';
    return ExpansionTile(
      key: ValueKey('gare-${g.id}'),
      title: Text(g.nom),
      subtitle: Text(g.detecteur == null ? 'Arrêt par position estimée' : 'Arrêt par le détecteur ${g.detecteur}'),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bTexte('g-nom-${g.id}', 'Nom de la gare', g.nom, (v) => g.nom = v),
        Row(children: [
          const Expanded(child: Text('Détecteur d\'arrivée', style: TextStyle(fontSize: 13))),
          DropdownButton<String?>(
            value: s.c.detecteursDisponibles().any((d) => d.$1 == g.detecteur) ? g.detecteur : null,
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Aucun (position estimée)')),
              for (final d in s.c.detecteursDisponibles()) DropdownMenuItem<String?>(value: d.$1, child: Text(d.$2)),
            ],
            onChanged: (v) => _maj(() => g.detecteur = v),
          ),
        ]),
        bBascule('Les trains s\'arrêtent ici', x.arret, (v) => x.arret = v),
        bOption('Attente', x.attente, r.attente, 0, 300, (v) => x.attente = v, unite: 's'),
        bOption('Aléatoire en plus', x.alea, r.alea, 0, 120, (v) => x.alea = v, unite: 's'),
        if (g.detecteur != null)
          bCurseur('Freinage après détecteur', x.delaiFrein, 0, 10, (v) => x.delaiFrein = v, pas: 0.5, unite: 's')
        else ...[
          bCurseur('Arrêt avant le repère', x.marge, 0, 300, (v) => x.marge = v, pas: 10, unite: 'mm'),
          bAide('Position estimée : le train doit avoir été calibré (vitesses apprises entre deux ILS).'),
        ],
        if (r.horloge) ...[
          bTitre('Départs à heures fixes'),
          Wrap(spacing: 6, children: [
            for (final d in x.departs) InputChip(label: Text(depart(d)), onDeleted: () => _maj(() => x.departs.remove(d))),
            ActionChip(label: const Text('+ Ajouter'), onPressed: () => _ajouterDepart(x)),
          ]),
          bCurseur('Puis toutes les', x.cadence.toDouble(), 0, 120, (v) => x.cadence = v.round(), pas: 5, unite: 'min'),
          if (x.cadence > 0)
            bCurseur('À partir de la minute', x.decalage.toDouble(), 0, 55, (v) => x.decalage = v.round(),
                pas: 5, unite: 'min'),
        ],
      ],
    );
  }

  Future<void> _ajouterDepart(RegleGare x) async {
    final h = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 8, minute: 0));
    if (h == null || !mounted) return;
    final choix = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Pour quel train ?'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Tous les trains')),
        for (final t in s.c.layout.trains)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, t.id), child: Text(t.nom)),
      ]),
    );
    if (choix == null || !mounted) return;
    _maj(() => x.departs
      ..add(Depart(h.hour * 60 + h.minute, choix.isEmpty ? null : choix))
      ..sort((a, b) => a.minute - b.minute));
  }

  Widget _gares() {
    final gares = s.c.layout.automatismes.gares;
    return bPage([
      if (gares.isEmpty) bAide('Aucune gare : pose-les sur les rails dans l\'onglet Conception.'),
      for (final g in gares) _gare(g),
    ]);
  }

  // ---------------------------------------------------------- trains
  Widget _train(TrainSimple t) {
    final x = r.train(t.id);
    final gares = s.c.layout.automatismes.gares;
    return ExpansionTile(
      key: ValueKey('train-${t.id}'),
      title: Text(t.nom),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bBascule('Conduit par le mode auto', x.auto, (v) => x.auto = v),
        bOption('Vitesse', x.vitesse, r.vitesse, 10, 100, (v) => x.vitesse = v, pas: 5, unite: '%'),
        bOption('Attente', x.attente, r.attente, 0, 300, (v) => x.attente = v, unite: 's'),
        bOption('Accélération', x.accel, r.accel, 5, 100, (v) => x.accel = v, pas: 5, unite: '%/s'),
        bOption('Freinage', x.frein, r.frein, 5, 100, (v) => x.frein = v, pas: 5, unite: '%/s'),
        if (gares.isNotEmpty) ...[
          bTitre('S\'arrête à'),
          Wrap(spacing: 6, children: [
            for (final g in gares)
              FilterChip(
                  label: Text(g.nom),
                  selected: !x.sauter.contains(g.id),
                  onSelected: (v) => _maj(() => v ? x.sauter.remove(g.id) : x.sauter.add(g.id))),
          ]),
        ],
      ],
    );
  }

  Widget _trains() => bPage([
        if (s.c.layout.trains.isEmpty) bAide('Aucun train : ajoute-les dans le panneau de pilotage ou par NFC.'),
        for (final t in s.c.layout.trains) _train(t),
        bAide('Les annonces et la voix se règlent dans Conception → Sons.'),
      ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Mode auto'),
            bottom: const TabBar(tabs: [Tab(text: 'Marche'), Tab(text: 'Gares'), Tab(text: 'Trains')]),
          ),
          body: TabBarView(children: [_marche(), _gares(), _trains()]),
        ),
      );
}
