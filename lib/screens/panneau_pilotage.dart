// Panneau repliable de la simulation : connexion à la carte et commande des
// aiguillages, de la traction, des plaques, lampes, relais et programmes.
import 'package:flutter/material.dart';

import '../logic/conduite.dart';
import '../logic/auto_trains.dart' show PhaseAuto;
import '../logic/firmware.dart';
import '../model/composants.dart';
import '../model/layout.dart';
import '../model/trains.dart';
import '../logic/reseau_electrique.dart';
import '../logic/sim_session.dart';
import '../services/liaison.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import 'automatismes_ui.dart';
import 'conduite_ui.dart';
import 'dialogue_firmware.dart';
import 'test_materiel.dart';
import 'trains_ui.dart';

const double kLargeurPanneau = 330;

class PanneauPilotage extends StatefulWidget {
  const PanneauPilotage({super.key, required this.session, required this.onFermer, this.invite = false});
  final SimSession session;
  final VoidCallback onFermer;

  /// V5.9 : mode invité — onglets Trains et Carte retirés (pas de suppression de
  /// trains, de croquis ni de réglage de carte), pas de relais ni de boîtiers bruts,
  /// pas d'édition des automatismes.
  final bool invite;

  @override
  State<PanneauPilotage> createState() => _PanneauPilotageState();
}

class _PanneauPilotageState extends State<PanneauPilotage> {
  SimSession get s => widget.session;
  Liaison get liaison => s.liaison;
  late final TextEditingController _hote = TextEditingController(text: liaison.hote);
  String? _prog;

  @override
  void initState() {
    super.initState();
    if (liaison.etat == EtatLiaison.coupee && liaison.mode == ModeLiaison.usb) {
      liaison.actualiserPorts();
    }
    tutoPilotage.value = 0;
  }

  @override
  void dispose() {
    _hote.dispose();
    super.dispose();
  }

  Widget _titre(Pal p, String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w700, color: p.texteFaible)),
      );

  /// « non câblé » passe à la ligne quand la place manque (pas de débordement).
  Widget _nom(Pal p, String t, bool cable) => Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(t, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
        if (!cable) Text('  non câblé', style: TextStyle(fontSize: 11, color: p.texteFaible)),
      ]);

  Widget _choix(List<String> noms, int actuel, ValueChanged<int> onChoix) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < noms.length; i++)
          ChoiceChip(label: Text(noms[i]), selected: i == actuel, onSelected: (_) => onChoix(i)),
      ]);

  Widget _connexion(Pal p) {
    final coupee = liaison.etat == EtatLiaison.coupee;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: liaison.prete ? p.succes : (coupee ? p.texteFaible : p.attention)),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(liaison.message, style: TextStyle(fontSize: 12, color: p.texteDoux))),
      ]),
      const SizedBox(height: 8),
      SegmentedButton<ModeLiaison>(
        segments: const [
          ButtonSegment(value: ModeLiaison.usb, label: Text('USB')),
          ButtonSegment(value: ModeLiaison.wifi, label: Text('Wi-Fi ESP32')),
        ],
        selected: {liaison.mode},
        onSelectionChanged: coupee
            ? (v) {
                liaison.regler(() => liaison.mode = v.first);
                if (v.first == ModeLiaison.usb) liaison.actualiserPorts();
              }
            : null,
      ),
      const SizedBox(height: 8),
      if (liaison.mode == ModeLiaison.usb)
        Row(children: [
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: liaison.ports.any((x) => x.nom == liaison.portUsb)
                  ? liaison.portUsb
                  : (liaison.ports.isEmpty ? null : liaison.ports.first.nom),
              hint: const Text('Aucune carte USB'),
              items: [
                for (final nom in {for (final x in liaison.ports) x.nom})
                  DropdownMenuItem(value: nom, child: Text(nom, overflow: TextOverflow.ellipsis))
              ],
              onChanged: coupee ? (v) => liaison.regler(() => liaison.portUsb = v) : null,
            ),
          ),
          IconButton(
              tooltip: 'Actualiser les ports',
              onPressed: coupee ? liaison.actualiserPorts : null,
              icon: const Icon(Icons.refresh)),
        ])
      else
        TextField(
          controller: _hote,
          enabled: coupee,
          decoration: decoChamp(context, label: 'Adresse de l\'ESP32'),
          onChanged: (v) => liaison.hote = v.trim(),
        ),
      const SizedBox(height: 6),
      SizedBox(
        width: double.infinity,
        child: coupee
            ? FilledButton(
                onPressed: () {
                  liaison.sauver().catchError((Object _) {});
                  liaison.connecter();
                },
                child: const Text('Connecter'))
            : OutlinedButton(onPressed: liaison.deconnecter, child: const Text('Déconnecter')),
      ),
    ]);
  }

  (List<Widget>, List<Widget>) _commandes(Pal p) {
    final c = s.c;
    final m = materielDe(c);
    final reservees = brochesReservees(m);
    final aigs = [for (final r in c.layout.rails) if (c.def(r.defId).estAiguillage) r];
    final plaques = [for (final r in c.layout.rails) if (c.def(r.defId).estPlaque) r];
    final sections = [for (final x in c.layout.sections) if (c.topo.sectionsAlimentees.contains(x.id)) x];
    final lampes = [
      for (final k in c.layout.cablage.composants)
        if (k.type == 'led' || k.type == 'ampoule') k
    ];
    final voies = <(ComposantInstanceRef, int, bool)>[];
    for (final k in c.layout.cablage.composants) {
      final d = k.def;
      if (widget.invite || d == null || d.categorie != 'relais') continue;
      for (final b in d.broches) {
        if (!b.id.startsWith('IN')) continue;
        final n = int.parse(b.id.substring(2));
        final sortie = m.relais[k.id]?[n];
        // Les voies d'aiguillage ou de traction ne se commandent pas à la main.
        if (m.voiesAiguillage.contains('${k.id}/$n')) continue;
        if (sortie != null && reservees.contains(sortie.pin.toString())) continue;
        voies.add((ComposantInstanceRef(k.id, k.nom), n, sortie != null));
      }
    }
    final boitiers = [for (final k in c.layout.cablage.composants) if (!widget.invite && k.type == 'boitier_jouef') k];
    final progs = c.layout.programmes;
    final prog = progs.any((x) => x.id == _prog) ? _prog : (progs.isEmpty ? null : progs.first.id);

    final poses = [for (final t in c.layout.trains) if (t.position != null && c.topo.sectionsAlimentees.isNotEmpty) t];
    final conduire = <Widget>[
      if (poses.isNotEmpty) ...[
        _titre(p, 'Trains'),
        for (final t in poses) _conduiteTrain(p, t),
      ],
      if (sections.isNotEmpty) _titre(p, 'Traction (par section)'),
      for (var k = 0; k < sections.length; k++)
        k == 0
            ? AncreTuto('pilotage-premiere-section',
                child: _traction(p, sections[k].id, sections[k].nom, m.sections[sections[k].id]))
            : _traction(p, sections[k].id, sections[k].nom, m.sections[sections[k].id]),
      if (plaques.isNotEmpty) _titre(p, 'Plaques tournantes'),
      for (final r in plaques) ...[
        _nom(p, r.id, m.plaques.containsKey(r.id)),
        _choix([for (var e = 0; e < c.def(r.defId).etats.length; e++) 'Voie ${e + 1}'], s.etatRail(r.id),
            (e) => s.commanderPlaque(r.id, e)),
      ],
      if (progs.isNotEmpty) ...[
        _titre(p, 'Programmes'),
        Row(children: [
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: prog,
              items: [for (final x in progs) DropdownMenuItem(value: x.id, child: Text(x.nom))],
              onChanged: s.actif ? null : (v) => setState(() => _prog = v),
            ),
          ),
          const SizedBox(width: 8),
          s.actif
              ? FilledButton(onPressed: s.arreter, child: const Text('Arrêter'))
              : FilledButton(
                  onPressed: () => s.demarrer(progs.firstWhere((x) => x.id == prog)),
                  child: const Text('Lancer')),
        ]),
      ],
      if (sections.isEmpty && plaques.isEmpty && progs.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('Rien à conduire : aucune section alimentée.', style: TextStyle(color: p.texteFaible)),
        ),
    ];
    final reseau = <Widget>[
      if (aigs.isNotEmpty) ...[
        _titre(p, 'Aiguillages'),
        Text(
            'Appui long sur un aiguillage du plan pour le commuter. '
            'Le relais associé n\'envoie qu\'une courte impulsion (200 ms) sur la bobine.',
            key: const ValueKey('aide-aiguillages'),
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
        const SizedBox(height: 6),
        for (final r in aigs)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(children: [
              Expanded(child: _nom(p, r.id, m.aiguillages.containsKey(r.id))),
              Text(_nomEtat(r), style: TextStyle(fontSize: 12, color: p.texteDoux)),
            ]),
          ),
      ],
      ...sectionsAutomatismes(context, s, invite: widget.invite),
      if (boitiers.isNotEmpty) _titre(p, 'Boîtiers Jouef'),
      for (final k in boitiers) ...[
        Text(k.nom, style: TextStyle(fontSize: 12, color: p.texteDoux)),
        for (var t = 1; t <= ((k.params['n'] as num?)?.toInt() ?? kBoitierDefaut).clamp(kBoitierMin, kBoitierMax); t++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Expanded(child: _nom(p, 'Inverseur $t', m.boitiers.values.any((l) => l.any((x) => x != null && x.boitierId == k.id && x.toggle == t)))),
              for (final pos in [0, 1])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: ValueKey('boitier-${k.id}-$t-${pos == 0 ? 'A' : 'B'}'),
                    label: Text(pos == 0 ? 'A' : 'B'),
                    selected: s.boitierPos(k.id, t) == pos,
                    onSelected: (_) {
                      final err = s.basculerBoitier(k.id, t, pos);
                      if (err != null) {
                        final mess = ScaffoldMessenger.of(context);
                        mess.clearSnackBars();
                        mess.showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red.shade800, duration: const Duration(seconds: 6)));
                      }
                    },
                  ),
                ),
            ]),
          ),
      ],
      if (lampes.isNotEmpty) _titre(p, 'Lampes'),
      for (final k in lampes)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: _nom(p, k.nom, m.lumieres.containsKey(k.id)),
          value: s.lumiere(k.id),
          onChanged: (v) => s.commanderLumiere(k.id, v),
        ),
      if (voies.isNotEmpty) _titre(p, 'Relais'),
      for (final (k, n, cable) in voies)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: _nom(p, '${k.nom} · voie $n', cable),
          value: s.relais(k.id, n),
          onChanged: (v) => s.commanderRelais(k.id, n, v),
        ),
      if (aigs.isEmpty && lampes.isEmpty && voies.isEmpty && boitiers.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('Aucun appareil à commander sur ce réseau.', style: TextStyle(color: p.texteFaible)),
        ),
    ];
    return (conduire, reseau);
  }

  String _nomEtat(RailInstance r) {
    final d = s.c.def(r.defId);
    final e = s.etatRail(r.id);
    return e < d.nomsEtats.length ? d.nomsEtats[e] : 'Position ${e + 1}';
  }

  /// V5.9 : conduite d'un train précis (la section où il roule suit).
  Widget _conduiteTrain(Pal p, TrainSimple t) {
    final pil = s.pilotage;
    final pct = pil.puissance(t);
    final avert = pil.avertissements[t.id];
    final mission = s.missions.pourTrain(t.id);
    final auto = s.pilote?.etats[t.id]?.phase != null && s.pilote!.etats[t.id]!.phase != PhaseAuto.manuel && !pil.estPilote(t.id);
    final valeurs = t.presets;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.circle, size: 12, color: Color(t.couleur)),
          const SizedBox(width: 6),
          Expanded(child: Text(t.nom, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${pct.round()} %', key: ValueKey('train-pct-${t.id}'), style: TextStyle(fontSize: 12, color: p.texteDoux)),
          const SizedBox(width: 6),
          OutlinedButton(
              key: ValueKey('train-sens-${t.id}'),
              onPressed: () => _piloterTrain(t.id, avant: !pil.sens(t)),
              child: Text(pil.sens(t) ? 'Avant ▶' : '◀ Arrière')),
        ]),
        Slider(
          key: ValueKey('train-vitesse-${t.id}'),
          value: pct.clamp(0, 100).toDouble(),
          max: 100,
          divisions: 20,
          onChanged: (v) => _piloterTrain(t.id, pct: v),
        ),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ActionChip(
              key: ValueKey('train-stop-${t.id}'),
              visualDensity: VisualDensity.compact,
              label: const Text('Stop'),
              onPressed: () => _piloterTrain(t.id, pct: 0)),
          for (var i = 0; i < 3; i++)
            ActionChip(
                key: ValueKey('train-preset-$i-${t.id}'),
                visualDensity: VisualDensity.compact,
                label: Text('${kNomsPresets[i]} ${valeurs[i].round()} %'),
                onPressed: () => _piloterTrain(t.id, pct: valeurs[i])),
          if (pil.estPilote(t.id))
            ActionChip(
                key: ValueKey('train-liberer-${t.id}'),
                visualDensity: VisualDensity.compact,
                label: const Text('Rendre'),
                onPressed: () => s.pilotage.liberer(t.id)),
        ]),
        if (mission != null)
          Text('Itinéraire en cours : ${mission.it.nom}. Le piloter à la main l\'arrête.',
              style: TextStyle(fontSize: 12, color: p.texteFaible)),
        if (auto && mission == null) Text('Conduit par le mode auto.', style: TextStyle(fontSize: 12, color: p.texteFaible)),
        if (avert != null)
          Text(avert, key: ValueKey('train-avert-${t.id}'), style: TextStyle(fontSize: 12, color: p.attention)),
      ]),
    );
  }

  void _piloterTrain(String id, {double? pct, bool? avant}) {
    final refus = s.pilotage.piloter(id, pct: pct, avant: avant);
    if (refus != null) {
      ScaffoldMessenger.maybeOf(context)
        ?..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(refus)));
    }
  }

  Widget _traction(Pal p, String id, String nom, SourceSection? source) {
    final etat = s.section(id);
    final ligne = s.ligneRelais(id);
    final toutOuRien = ligne != null || source?.type == TypeSortie.relais;
    // Garage : la tension est celle de la ligne.
    final origine = ligne == null ? source : materielDe(s.c).sections[ligne];
    final pct = ligne == null ? etat.pct : s.alimSection(id).pct;
    final isolee = s.c.ligneIsolee;
    final bloc = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (s.retenue(id))
        Text('Arrêtée : canton suivant occupé', style: TextStyle(fontSize: 12, color: p.attention)),
      if (ligne != null)
        Text(
            etat.pct > 0
                ? 'Garage alimenté par la section ${s.c.section(ligne)?.nom ?? ligne}'
                : 'Garage coupé (relais au repos)',
            key: ValueKey('garage-etat-$id'),
            style: TextStyle(fontSize: 12, color: etat.pct > 0 ? p.attention : p.texteDoux)),
      Row(children: [
        Expanded(
            child: InkWell(
                key: ValueKey('ligne-panneau-$id'),
                onTap: () => s.c.isolerLigne(id),
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: _nom(p, 'Section $nom', source != null)))),
        if (toutOuRien) ...[
          Text('${tensionRailV(origine, pct, railMax: s.c.layout.tensionRailMaxV, demarrage: s.c.layout.tensionDemarrageV).toStringAsFixed(1).replaceAll('.', ',')} V',
              key: ValueKey('traction-$id'), style: TextStyle(fontSize: 12, color: p.texteDoux)),
          Switch(
              key: ValueKey('relais-$id'),
              value: etat.pct > 0,
              onChanged: (v) => s.commanderSection(id, pct: v ? 100 : 0)),
        ]
        else ...[
          Text(
              '${etat.pct.round()} %${(s.consigne(id) - etat.pct).abs() >= 1 ? ' → ${s.consigne(id).round()} %' : ''} · ${tensionRailV(source, etat.pct, railMax: s.c.layout.tensionRailMaxV, demarrage: s.c.layout.tensionDemarrageV).toStringAsFixed(1).replaceAll('.', ',')} V',
              key: ValueKey('traction-$id'), style: TextStyle(fontSize: 12, color: p.texteDoux)),
          const SizedBox(width: 6),
          OutlinedButton(
              key: ValueKey('sens-$id'),
              onPressed: () => s.piloterSection(id, avant: !s.sensVoulu(id)),
              child: Text(s.sensVoulu(id) ? 'Avant ▶' : '◀ Arrière')),
        ],
      ]),
      if (!toutOuRien) ...[
        Slider(
          value: s.consigne(id).clamp(0, 100).toDouble(),
          max: 100,
          divisions: 20,
          onChanged: (v) => s.piloterSection(id, pct: v),
        ),
        _presets(p, id),
      ],
      if (!widget.invite)
        FilterChip(
          key: ValueKey('garage-$id'),
          label: const Text('Voie de garage', style: TextStyle(fontSize: 12)),
          visualDensity: VisualDensity.compact,
          selected: s.voieDeGarage(id),
          onSelected: (v) => setState(() => s.reglerVoieDeGarage(id, v)),
        ),
    ]);
    // V4 : les autres lignes sont estompées mais restent commandables.
    return Opacity(opacity: isolee == null || isolee == id ? 1 : 0.4, child: bloc);
  }

  /// Préréglages de vitesse du train posé dans la section (sinon valeurs par défaut).
  Widget _presets(Pal p, String id) {
    final t = s.trainDeSection(id);
    final valeurs = t?.presets ?? kPresetsDefaut;
    return Wrap(spacing: 6, runSpacing: 4, children: [
      ActionChip(
          key: ValueKey('preset-stop-$id'),
          visualDensity: VisualDensity.compact,
          label: const Text('Stop'),
          onPressed: () => s.piloterSection(id, pct: 0)),
      for (var i = 0; i < 3; i++)
        ActionChip(
            key: ValueKey('preset-$i-$id'),
            visualDensity: VisualDensity.compact,
            label: Text('${kNomsPresets[i]} ${valeurs[i].round()} %'),
            onPressed: () => s.piloterSection(id, pct: valeurs[i])),
    ]);
  }

  int _onglet = 0;

  Widget _carte(Pal p) => ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        _titre(p, 'Carte'),
        AncreTuto('pilotage-connexion', child: _connexion(p)),
        const SizedBox(height: 14),
        AncreTuto(
          'pilotage-test',
          child: TextButton.icon(
            key: const ValueKey('test-materiel'),
            onPressed: () => dialogueTestMateriel(context, s),
            icon: const IconeFine(Ic.coche),
            label: const Text('Test du matériel…'),
          ),
        ),
        TextButton.icon(
          key: const ValueKey('reglages-conduite'),
          onPressed: () => dialogueConduite(context, s),
          icon: const IconeFine(Ic.options),
          label: const Text('Conduite : progressivité, ralentissements…'),
        ),
        AncreTuto(
          'pilotage-croquis',
          child: TextButton.icon(
            onPressed: () => dialogueFirmware(context, s.c),
            icon: const IconeFine(Ic.puce),
            label: const Text('Croquis à téléverser sur la carte…'),
          ),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Material(
      color: p.surface.withAlpha(0xF2),
      elevation: 6,
      child: SizedBox(
        width: kLargeurPanneau,
        child: ListenableBuilder(
          listenable: Listenable.merge([s, liaison, s.c]),
          builder: (context, _) {
            final (conduire, reseau) = _commandes(p);
            final pages = <Widget>[
              ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: conduire),
              ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: sectionTrains(context, s)),
              ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: reseau),
              _carte(p),
            ];
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Row(children: [
                  Expanded(
                      child: Text('Pilotage',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFamily: kPoliceTitres))),
                  AncreTuto(
                    'pilotage-fermer',
                    child: IconButton(tooltip: 'Replier', onPressed: widget.onFermer, icon: const IconeFine(Ic.chevronG)),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: AncreTuto(
                  'pilotage-tout-arreter',
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: p.danger, padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: s.toutArreter,
                      icon: const IconeFine(Ic.arret, couleur: Colors.white),
                      label: const Text('TOUT ARRÊTER', style: TextStyle(color: Colors.white)),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: AncreTuto('onglets-pilotage', child: SegmentedButton<int>(
                  key: const ValueKey('onglets-pilotage'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 2))),
                  segments: [
                    const ButtonSegment(value: 0, label: Text('Conduire', style: TextStyle(fontSize: 12))),
                    if (!widget.invite) const ButtonSegment(value: 1, label: Text('Trains', style: TextStyle(fontSize: 12))),
                    const ButtonSegment(value: 2, label: Text('Réseau', style: TextStyle(fontSize: 12))),
                    if (!widget.invite) const ButtonSegment(value: 3, label: Text('Carte', style: TextStyle(fontSize: 12))),
                  ],
                  selected: {widget.invite && (_onglet == 1 || _onglet == 3) ? 0 : _onglet},
                  onSelectionChanged: (v) => setState(() {
                    _onglet = v.first;
                    tutoPilotage.value = _onglet;
                  }),
                )),
              ),
              Expanded(
                  child: IndexedStack(
                      index: widget.invite && (_onglet == 1 || _onglet == 3) ? 0 : _onglet, children: pages)),
            ]);
          },
        ),
      ),
    );
  }
}

/// Référence légère à un module relais.
class ComposantInstanceRef {
  final String id, nom;
  const ComposantInstanceRef(this.id, this.nom);
}
