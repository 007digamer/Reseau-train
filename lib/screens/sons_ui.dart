// V5.5 : réglages des sons et annonces, dans Conception : voix, sortie
// (appareil / lecteur MP3 de la carte), textes par gare, noms des trains,
// annonces libres et liste des pistes du lecteur MP3.
import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/pistes_son.dart';
import '../model/automatismes.dart';
import '../model/horaires.dart';
import '../services/sons.dart';
import '../theme/theme.dart';
import 'briques.dart';

Future<void> ouvrirSons(BuildContext context, EditorController c, {Sonneur? sonneur}) =>
    Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => EcranSons(c: c, sonneur: sonneur), fullscreenDialog: true));

class EcranSons extends StatefulWidget {
  const EcranSons({super.key, required this.c, this.sonneur});
  final EditorController c;
  final Sonneur? sonneur;

  @override
  State<EcranSons> createState() => _EcranSonsState();
}

class _EcranSonsState extends State<EcranSons> with BriquesReglages<EcranSons> {
  @override
  EditorController get ctrl => widget.c;
  ReglagesSons get sons => widget.c.layout.automatismes.sons;
  ReglagesAuto get auto => widget.c.layout.automatismes.auto;
  late final Sonneur _sonneur = widget.sonneur ?? SonneurAppareil();

  @override
  void dispose() {
    _sonneur.taire();
    _sonneur.dispose();
    super.dispose();
  }

  void _ecouter(Son s) => _sonneur.jouer([s], sons);

  // ---------------------------------------------------------- général
  Widget _general() {
    final p = Pal.of(context);
    final carte = sons.sortie != 'appareil';
    return bPage([
      bBascule('Sons activés', sons.actif, (v) => sons.actif = v),
      bTitre('Sortie du son'),
      SegmentedButton<String>(
        key: const ValueKey('sortie-son'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'appareil', label: Text('Tablette / PC')),
          ButtonSegment(value: 'carte', label: Text('Carte (MP3)')),
          ButtonSegment(value: 'les_deux', label: Text('Les deux')),
        ],
        selected: {sons.sortie},
        onSelectionChanged: (v) => maj(() => sons.sortie = v.first),
      ),
      if (carte) ...[
        bAide('Lecteur MP3 DFPlayer Mini branché sur la carte (Câblage automatique le ajoute). '
            'Un écouteur se branche entre SPK_1 et SPK_2. La carte ne lit que des fichiers MP3 : '
            'la voix de la tablette n\'y est pas disponible.'),
        bCurseur('Volume du lecteur', sons.volumeCarte.toDouble(), 0, 30, (v) => sons.volumeCarte = v.round(), pas: 1),
      ],
      ValueListenableBuilder<String?>(
        valueListenable: SonneurAppareil.erreur,
        builder: (context, e, _) => e == null ? const SizedBox.shrink() : bAide(e),
      ),
      bTitre('Voix de la tablette'),
      bCurseur('Volume', sons.volume * 100, 0, 100, (v) => sons.volume = v / 100, pas: 5, unite: '%'),
      bCurseur('Débit de la voix', sons.debit * 100, 10, 100, (v) => sons.debit = v / 100, pas: 5, unite: '%'),
      bCurseur('Ton de la voix', sons.ton, 0.5, 2, (v) => sons.ton = v, pas: 0.1, unite: '×'),
      bBascule('Carillon avant les annonces', sons.carillon, (v) => sons.carillon = v),
      bTitre('Quand ?'),
      bBascule('Annonce à l\'arrivée', sons.annonceArrivee, (v) => sons.annonceArrivee = v),
      bBascule('Annonce au départ', sons.annonceDepart, (v) => sons.annonceDepart = v),
      bTitre('Textes généraux'),
      bAide('Mots remplacés : {train}, {gare}, {heure}, {attente} (secondes).'),
      bTexte('m-arr', 'Arrivée en gare', sons.modeleArrivee, (v) => sons.modeleArrivee = v),
      bTexte('m-dep', 'Départ', sons.modeleDepart, (v) => sons.modeleDepart = v),
      Row(children: [
        OutlinedButton(
            key: const ValueKey('ecouter-modele'),
            onPressed: () => _ecouter(Son.annonce(remplirAnnonce(sons.modeleArrivee, train: 'Le TGV', gare: 'Lyon'))),
            child: const Text('Écouter l\'arrivée')),
        const SizedBox(width: 8),
        TextButton(onPressed: _sonneur.taire, child: const Text('Faire taire')),
      ]),
      if (carte) ...[
        bTitre('Fichiers à copier sur la carte microSD'),
        bAide('Formater en FAT32, créer un dossier « MP3 » et y copier ces fichiers (nommés exactement ainsi).'),
        for (final x in pistesCarte(widget.c.layout))
          Padding(
            key: ValueKey('piste-${x.numero}'),
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: 92, child: Text(x.fichier, style: TextStyle(fontSize: 13, color: p.texteDoux))),
              Expanded(child: Text(x.libelle, style: const TextStyle(fontSize: 13))),
            ]),
          ),
      ],
      bAide('Les fichiers audio importés restent sur cet appareil : ils ne sont pas inclus dans l\'export du projet.'),
    ]);
  }

  // ---------------------------------------------------------- gares
  Widget _gares() {
    final gares = widget.c.layout.automatismes.gares;
    return bPage([
      if (gares.isEmpty) bAide('Aucune gare : pose-les sur les rails (Conception).'),
      for (final g in gares) _gare(g),
    ]);
  }

  Widget _gare(Gare g) {
    final x = auto.gare(g.id);
    return Card(
      key: ValueKey('sons-gare-${g.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(g.nom, style: const TextStyle(fontWeight: FontWeight.w600)),
          bTexte('g-nom-${g.id}', 'Nom de la gare', g.nom, (v) => g.nom = v),
          bTexte('g-arr-${g.id}', 'Annonce d\'arrivée', x.texteArrivee, (v) => x.texteArrivee = v,
              indice: sons.modeleArrivee),
          bTexte('g-dep-${g.id}', 'Annonce de départ', x.texteDepart, (v) => x.texteDepart = v,
              indice: sons.modeleDepart),
          bFichier('Audio d\'arrivée', x.fichierArrivee, (v) => x.fichierArrivee = v),
          bFichier('Audio de départ', x.fichierDepart, (v) => x.fichierDepart = v),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------- trains
  Widget _trains() => bPage([
        if (widget.c.layout.trains.isEmpty) bAide('Aucun train : ajoute-les dans le panneau de pilotage.'),
        for (final t in widget.c.layout.trains)
          Card(
            key: ValueKey('sons-train-${t.id}'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: bTexte('t-nom-${t.id}', 'Nom de « ${t.nom} » dans les annonces', auto.train(t.id).nomAnnonce,
                  (v) => auto.train(t.id).nomAnnonce = v,
                  indice: t.nom),
            ),
          ),
      ]);

  // ---------------------------------------------------------- annonces libres
  Widget _libres() => bPage([
        bAide('Annonces lancées à la main depuis le mode auto ou ici.'),
        for (var i = 0; i < sons.libres.length; i++)
          Card(
            key: ObjectKey(sons.libres[i]),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(children: [
                bTexte('l-nom-$i', 'Nom', sons.libres[i].nom, (v) => sons.libres[i].nom = v),
                bTexte('l-txt-$i', 'Texte lu', sons.libres[i].texte, (v) => sons.libres[i].texte = v),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => maj(() => sons.libres.removeAt(i)), child: const Text('Supprimer')),
                  FilledButton(onPressed: () => _ecouter(Son.annonce(sons.libres[i].texte)), child: const Text('Écouter')),
                ]),
              ]),
            ),
          ),
        TextButton(
            key: const ValueKey('nouvelle-annonce'),
            onPressed: () => maj(() => sons.libres.add(AnnonceLibre('Annonce ${sons.libres.length + 1}', ''))),
            child: const Text('+ Nouvelle annonce')),
      ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Sons et annonces'),
            bottom: const TabBar(tabs: [Tab(text: 'Général'), Tab(text: 'Gares'), Tab(text: 'Trains'), Tab(text: 'Libres')]),
          ),
          body: TabBarView(children: [_general(), _gares(), _trains(), _libres()]),
        ),
      );
}
