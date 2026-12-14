// V5.2 : écran « Mode auto et sons » : marche, gares, trains, sons.
import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/auto_trains.dart';
import '../logic/sim_session.dart';
import '../model/automatismes.dart';
import '../model/trains.dart';
import '../services/sons.dart';
import '../theme/theme.dart';

Future<void> ouvrirAuto(BuildContext context, SimSession s) => Navigator.of(context)
    .push<void>(MaterialPageRoute(builder: (_) => EcranAuto(session: s), fullscreenDialog: true));

/// Klaxon immédiat ; choix du train s'il y en a plusieurs.
Future<void> klaxonChoisi(BuildContext context, SimSession s) async {
  final places = [for (final t in s.c.layout.trains) if (t.position != null) t];
  final liste = places.isEmpty ? s.c.layout.trains : places;
  if (liste.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Aucun train enregistré.')));
    return;
  }
  var id = liste.first.id;
  if (liste.length > 1) {
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Klaxon'), children: [
        for (final t in liste) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, t.id), child: Text(t.nom)),
      ]),
    );
    if (r == null) return;
    id = r;
  }
  s.klaxonner(id);
}

class EcranAuto extends StatefulWidget {
  const EcranAuto({super.key, required this.session});
  final SimSession session;

  @override
  State<EcranAuto> createState() => _EcranAutoState();
}

class _EcranAutoState extends State<EcranAuto> {
  SimSession get s => widget.session;
  ReglagesAuto get r => s.c.layout.automatismes.auto;
  ReglagesSons get sons => s.sons;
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

  /// Modifie un réglage (enregistré avec le plan).
  void _maj(VoidCallback f) {
    s.c.noter(f);
    setState(() {});
  }

  // ---------------------------------------------------------- briques
  Widget _titre(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget _aide(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(t, style: TextStyle(fontSize: 12, color: Pal.of(context).texteDoux)));

  Widget _bascule(String t, bool v, ValueChanged<bool> f) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(t),
      value: v,
      onChanged: (x) => _maj(() => f(x)));

  Widget _curseur(String titre, double v, double min, double max, ValueChanged<double> f,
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
  Widget _option(String titre, double? v, double defaut, double min, double max, ValueChanged<double?> f,
          {double pas = 1, String unite = ''}) =>
      Row(children: [
        Checkbox(value: v != null, onChanged: (x) => _maj(() => f(x == true ? defaut : null))),
        Expanded(
          child: v == null
              ? Text('$titre : général (${defaut.toStringAsFixed(0)} $unite)', style: const TextStyle(fontSize: 13))
              : _curseur(titre, v, min, max, f, pas: pas, unite: unite),
        ),
      ]);

  Widget _texte(String cle, String titre, String valeur, ValueChanged<String> f, {String? indice}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          key: ValueKey(cle),
          initialValue: valeur,
          decoration: InputDecoration(labelText: titre, hintText: indice),
          onChanged: (v) => s.c.noter(() => f(v)),
        ),
      );

  Widget _fichier(String titre, String? nom, ValueChanged<String?> f) => Row(children: [
        Expanded(child: Text('$titre : ${nom ?? 'aucun'}', style: const TextStyle(fontSize: 13))),
        TextButton(
            onPressed: () async {
              final n = await importerSon();
              if (n != null && mounted) _maj(() => f(n));
            },
            child: const Text('Importer')),
        if (nom != null) TextButton(onPressed: () => _maj(() => f(null)), child: const Text('Retirer')),
      ]);

  Widget _page(List<Widget> enfants) => ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: enfants),
          ),
        ),
      ]);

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

  Widget _marche() => _page([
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
        if (s.pilote != null && r.horloge) _titre('Heure du réseau : ${ecrireHeure(s.pilote!.minute)}'),
        _titre('Trains'),
        for (final t in s.c.layout.trains)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.nom),
            subtitle: Text(_etatTrain(t)),
            trailing: Wrap(children: [
              if (s.pilote?.etats[t.id]?.phase == PhaseAuto.manuel)
                TextButton(
                    onPressed: () => setState(() => s.rendreAuto(t.id)), child: const Text('Rendre à l\'auto')),
              IconButton(tooltip: 'Klaxon', icon: const Icon(Icons.campaign), onPressed: () => s.klaxonner(t.id)),
            ]),
          ),
        _aide('Une commande manuelle sur la section d\'un train reprend la main sur lui. '
            'Pour des arrêts indépendants, chaque train doit avoir sa propre section.'),
        _titre('Réglages généraux'),
        _curseur('Attente en gare', r.attente, 0, 120, (v) => r.attente = v, unite: 's'),
        _curseur('Attente aléatoire en plus', r.alea, 0, 60, (v) => r.alea = v, unite: 's'),
        _curseur('Vitesse par défaut', r.vitesse, 10, 100, (v) => r.vitesse = v, pas: 5, unite: '%'),
        _curseur('Accélération', r.accel, 5, 100, (v) => r.accel = v, pas: 5, unite: '%/s'),
        _curseur('Freinage', r.frein, 5, 100, (v) => r.frein = v, pas: 5, unite: '%/s'),
        _titre('Horloge et horaires'),
        _bascule('Utiliser les horaires', r.horloge, (v) => r.horloge = v),
        if (r.horloge) ...[
          _curseur('Heure au démarrage', r.heureDebut / 60, 0, 23, (v) => r.heureDebut = v.round() * 60, unite: 'h'),
          _curseur('Horloge accélérée', r.facteur, 1, 60, (v) => r.facteur = v, unite: '×'),
          _aide('Les heures de départ se règlent dans l\'onglet Gares.'),
        ],
      ]);

  // ---------------------------------------------------------- gares
  Widget _gare(Gare g) {
    final x = r.gare(g.id);
    String depart(Depart d) =>
        '${ecrireHeure(d.minute)}${d.train == null ? '' : ' · ${s.c.layout.trains.where((t) => t.id == d.train).firstOrNull?.nom ?? d.train}'}';
    return ExpansionTile(
      key: PageStorageKey('gare-${g.id}'),
      title: Text(g.nom),
      subtitle: Text(g.detecteur == null ? 'Arrêt par position estimée' : 'Arrêt par le détecteur ${g.detecteur}'),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _texte('g-nom-${g.id}', 'Nom de la gare', g.nom, (v) => g.nom = v),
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
        _bascule('Les trains s\'arrêtent ici', x.arret, (v) => x.arret = v),
        _option('Attente', x.attente, r.attente, 0, 300, (v) => x.attente = v, unite: 's'),
        _option('Aléatoire en plus', x.alea, r.alea, 0, 120, (v) => x.alea = v, unite: 's'),
        if (g.detecteur != null)
          _curseur('Freinage après détecteur', x.delaiFrein, 0, 10, (v) => x.delaiFrein = v, pas: 0.5, unite: 's')
        else ...[
          _curseur('Arrêt avant le repère', x.marge, 0, 300, (v) => x.marge = v, pas: 10, unite: 'mm'),
          _aide('Position estimée : le train doit avoir été calibré (vitesses apprises entre deux ILS).'),
        ],
        if (r.horloge) ...[
          _titre('Départs à heures fixes'),
          Wrap(spacing: 6, children: [
            for (final d in x.departs) InputChip(label: Text(depart(d)), onDeleted: () => _maj(() => x.departs.remove(d))),
            ActionChip(label: const Text('+ Ajouter'), onPressed: () => _ajouterDepart(x)),
          ]),
          _curseur('Puis toutes les', x.cadence.toDouble(), 0, 120, (v) => x.cadence = v.round(), pas: 5, unite: 'min'),
          if (x.cadence > 0)
            _curseur('À partir de la minute', x.decalage.toDouble(), 0, 55, (v) => x.decalage = v.round(),
                pas: 5, unite: 'min'),
        ],
        _titre('Annonces de cette gare'),
        _texte('g-arr-${g.id}', 'Arrivée', x.texteArrivee, (v) => x.texteArrivee = v, indice: sons.modeleArrivee),
        _texte('g-dep-${g.id}', 'Départ', x.texteDepart, (v) => x.texteDepart = v, indice: sons.modeleDepart),
        _fichier('Audio d\'arrivée', x.fichierArrivee, (v) => x.fichierArrivee = v),
        _fichier('Audio de départ', x.fichierDepart, (v) => x.fichierDepart = v),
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
    return _page([
      if (gares.isEmpty) _aide('Aucune gare : pose-les sur les rails dans l\'onglet Conception.'),
      for (final g in gares) _gare(g),
    ]);
  }

  // ---------------------------------------------------------- trains
  Widget _train(TrainSimple t) {
    final x = r.train(t.id);
    final gares = s.c.layout.automatismes.gares;
    return ExpansionTile(
      key: PageStorageKey('train-${t.id}'),
      title: Text(t.nom),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bascule('Conduit par le mode auto', x.auto, (v) => x.auto = v),
        _option('Vitesse', x.vitesse, r.vitesse, 10, 100, (v) => x.vitesse = v, pas: 5, unite: '%'),
        _option('Attente', x.attente, r.attente, 0, 300, (v) => x.attente = v, unite: 's'),
        _option('Accélération', x.accel, r.accel, 5, 100, (v) => x.accel = v, pas: 5, unite: '%/s'),
        _option('Freinage', x.frein, r.frein, 5, 100, (v) => x.frein = v, pas: 5, unite: '%/s'),
        if (gares.isNotEmpty) ...[
          _titre('S\'arrête à'),
          Wrap(spacing: 6, children: [
            for (final g in gares)
              FilterChip(
                  label: Text(g.nom),
                  selected: !x.sauter.contains(g.id),
                  onSelected: (v) => _maj(() => v ? x.sauter.remove(g.id) : x.sauter.add(g.id))),
          ]),
        ],
        _titre('Sons'),
        _texte('t-nom-${t.id}', 'Nom dans les annonces', x.nomAnnonce, (v) => x.nomAnnonce = v, indice: t.nom),
        Row(children: [
          const Expanded(child: Text('Klaxon', style: TextStyle(fontSize: 13))),
          DropdownButton<String>(
            value: kKlaxons.containsKey(x.klaxon) ? x.klaxon : 'diesel',
            items: [for (final k in kKlaxons.entries) DropdownMenuItem(value: k.key, child: Text(k.value))],
            onChanged: (v) => _maj(() => x.klaxon = v ?? 'diesel'),
          ),
          IconButton(tooltip: 'Écouter', icon: const Icon(Icons.play_arrow), onPressed: () => s.klaxonner(t.id)),
        ]),
        if (x.klaxon == 'fichier')
          _fichier('Fichier', x.fichierKlaxon, (v) => x.fichierKlaxon = v)
        else ...[
          _curseur('Hauteur', x.hauteur, 0.5, 2, (v) => x.hauteur = v, pas: 0.1, unite: '×'),
          _curseur('Durée', x.duree, 0.3, 3, (v) => x.duree = v, pas: 0.1, unite: '×'),
        ],
      ],
    );
  }

  Widget _trains() => _page([
        if (s.c.layout.trains.isEmpty) _aide('Aucun train : ajoute-les dans le panneau de pilotage ou par NFC.'),
        for (final t in s.c.layout.trains) _train(t),
      ]);

  // ---------------------------------------------------------- sons
  Widget _sons() => _page([
        _bascule('Sons activés', sons.actif, (v) => sons.actif = v),
        ValueListenableBuilder<String?>(
          valueListenable: SonneurAppareil.erreur,
          builder: (context, e, _) => e == null ? const SizedBox.shrink() : _aide(e),
        ),
        _curseur('Volume', sons.volume * 100, 0, 100, (v) => sons.volume = v / 100, pas: 5, unite: '%'),
        _curseur('Débit de la voix', sons.debit * 100, 10, 100, (v) => sons.debit = v / 100, pas: 5, unite: '%'),
        _curseur('Ton de la voix', sons.ton, 0.5, 2, (v) => sons.ton = v, pas: 0.1, unite: '×'),
        _bascule('Carillon avant les annonces', sons.carillon, (v) => sons.carillon = v),
        _titre('Quand ?'),
        _bascule('Annonce à l\'arrivée', sons.annonceArrivee, (v) => sons.annonceArrivee = v),
        _bascule('Annonce au départ', sons.annonceDepart, (v) => sons.annonceDepart = v),
        _bascule('Klaxon à l\'arrivée', sons.klaxonArrivee, (v) => sons.klaxonArrivee = v),
        _bascule('Klaxon au départ', sons.klaxonDepart, (v) => sons.klaxonDepart = v),
        _titre('Klaxon au passage d\'un détecteur (passage à niveau, tunnel)'),
        Wrap(spacing: 6, children: [
          for (final d in s.c.detecteursDisponibles())
            FilterChip(
                label: Text(d.$2),
                selected: sons.klaxonDetecteurs.contains(d.$1),
                onSelected: (v) =>
                    _maj(() => v ? sons.klaxonDetecteurs.add(d.$1) : sons.klaxonDetecteurs.remove(d.$1))),
        ]),
        _titre('Textes généraux'),
        _aide('Mots remplacés : {train}, {gare}, {heure}, {attente} (secondes).'),
        _texte('m-arr', 'Arrivée en gare', sons.modeleArrivee, (v) => sons.modeleArrivee = v),
        _texte('m-dep', 'Départ', sons.modeleDepart, (v) => sons.modeleDepart = v),
        _titre('Annonces libres'),
        for (var i = 0; i < sons.libres.length; i++)
          Card(
            key: ObjectKey(sons.libres[i]),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(children: [
                _texte('l-nom-$i', 'Nom', sons.libres[i].nom, (v) => sons.libres[i].nom = v),
                _texte('l-txt-$i', 'Texte lu', sons.libres[i].texte, (v) => sons.libres[i].texte = v),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => _maj(() => sons.libres.removeAt(i)), child: const Text('Supprimer')),
                  FilledButton(onPressed: () => s.annonceLibre(sons.libres[i]), child: const Text('Diffuser')),
                ]),
              ]),
            ),
          ),
        TextButton(
            onPressed: () => _maj(() => sons.libres.add(AnnonceLibre('Annonce ${sons.libres.length + 1}', ''))),
            child: const Text('+ Nouvelle annonce')),
        OutlinedButton(onPressed: s.sonneur.taire, child: const Text('Faire taire')),
        _aide('Les fichiers audio importés restent sur cet appareil : ils ne sont pas inclus dans l\'export du projet.'),
      ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Mode auto et sons'),
            bottom: const TabBar(tabs: [Tab(text: 'Marche'), Tab(text: 'Gares'), Tab(text: 'Trains'), Tab(text: 'Sons')]),
          ),
          body: TabBarView(children: [_marche(), _gares(), _trains(), _sons()]),
        ),
      );
}
