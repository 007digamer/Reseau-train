// V5.8 : mode invité (sœur, amis). Conduite seulement : trains, aiguillages,
// lumières, mode auto. Conception, gestion des trains, câblage, croquis,
// débogage et réglages sont inaccessibles ; le plan est en lecture seule et
// les contrôles sont grands. Sortie : appui long de 3 s sur le cadenas.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_canvas.dart';
import '../editor/editor_controller.dart';
import '../logic/conduite.dart';
import '../logic/reseau_electrique.dart';
import '../logic/sim_session.dart';
import '../services/liaison.dart';
import '../theme/theme.dart';
import 'incidents_ui.dart';

const Duration kDureeSortieInvite = Duration(seconds: 3);

class InviteView extends StatefulWidget {
  const InviteView({super.key, required this.c, required this.onSortir});
  final EditorController c;
  final VoidCallback onSortir;

  @override
  State<InviteView> createState() => _InviteViewState();
}

class _InviteViewState extends State<InviteView> with SingleTickerProviderStateMixin {
  late final SimSession _session = SimSession(widget.c);
  late final AnimationController _sortie = AnimationController(vsync: this, duration: kDureeSortieInvite)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onSortir();
      }
    });
  String? _choix;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.c.ajusterVue();
    });
  }

  @override
  void dispose() {
    _sortie.dispose();
    _session.dispose();
    super.dispose();
  }

  void _message(String texte) {
    final m = ScaffoldMessenger.maybeOf(context);
    m?.clearSnackBars();
    m?.showSnackBar(SnackBar(
        content: Text(texte, style: const TextStyle(fontSize: 16)),
        duration: const Duration(milliseconds: 1800),
        behavior: SnackBarBehavior.floating,
        width: 360));
  }

  /// Toucher sur le plan : un aiguillage change de position. Les plaques
  /// tournantes et tout le reste sont réservés au propriétaire.
  bool _toucher(Offset monde) {
    final r = widget.c.appareilSous(monde);
    if (r == null) return false;
    final d = widget.c.def(r.defId);
    if (!d.estAiguillage) return true;
    final e = (_session.etatRail(r.id) + 1) % d.etats.length;
    final refus = _session.commanderAiguillageManuel(r.id, e);
    HapticFeedback.mediumImpact();
    final nom = e < d.nomsEtats.length ? d.nomsEtats[e] : 'Position ${e + 1}';
    _message(refus ?? 'Aiguillage ${r.id} : $nom');
    return true;
  }

  Widget _cadenas(Pal p) => Listener(
        key: const ValueKey('invite-cadenas'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _sortie.forward(from: 0),
        onPointerUp: (_) => _sortie.reset(),
        onPointerCancel: (_) => _sortie.reset(),
        child: AnimatedBuilder(
          animation: _sortie,
          builder: (context, _) => Tooltip(
            message: 'Maintenir 3 secondes pour quitter le mode invité',
            child: SizedBox(
              width: 56,
              height: 56,
              child: Stack(alignment: Alignment.center, children: [
                if (_sortie.value > 0)
                  SizedBox(
                      width: 52,
                      height: 52,
                      child: CircularProgressIndicator(value: _sortie.value, strokeWidth: 4, color: p.accent)),
                Icon(_sortie.value > 0 ? Icons.lock_open : Icons.lock_outline, size: 28, color: p.texteDoux),
              ]),
            ),
          ),
        ),
      );

  Widget _liaison(Pal p) => ListenableBuilder(
        listenable: _session.liaison,
        builder: (context, _) {
          final l = _session.liaison;
          if (l.prete) {
            return Row(children: [
              Icon(Icons.check_circle, color: p.succes, size: 22),
              const SizedBox(width: 8),
              Text('Réseau connecté', style: TextStyle(fontSize: 16, color: p.texteDoux)),
            ]);
          }
          final enCours = l.etat == EtatLiaison.connexion;
          return Row(children: [
            Icon(Icons.link_off, color: p.attention, size: 22),
            const SizedBox(width: 8),
            Expanded(
                child: Text(enCours ? 'Connexion…' : 'Non connecté : les trains ne roulent pas',
                    style: TextStyle(fontSize: 15, color: p.texteDoux))),
            if (!enCours)
              FilledButton.tonal(
                  key: const ValueKey('invite-connecter'),
                  onPressed: l.connecter,
                  child: const Text('Connecter')),
          ]);
        },
      );

  Widget _arretUrgence(Pal p) => SizedBox(
        height: 72,
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('invite-arret-urgence'),
          style: FilledButton.styleFrom(backgroundColor: p.danger, foregroundColor: Colors.white),
          onPressed: () {
            HapticFeedback.heavyImpact();
            _session.toutArreter();
          },
          icon: const Icon(Icons.front_hand, size: 30),
          label: const Text('ARRÊT D\'URGENCE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ),
      );

  /// Commande d'une voie : curseur large, préréglages du train et sens.
  Widget _commande(Pal p, String id, String nom, SourceSection? source) {
    final toutOuRien = source?.type == TypeSortie.relais;
    final t = _session.trainDeSection(id);
    final valeurs = t?.presets ?? kPresetsDefaut;
    final etat = _session.section(id);
    final cible = _session.consigne(id);
    final avant = _session.sensVoulu(id);
    final titre = t == null ? 'Voie $nom' : '${t.nom}  ·  voie $nom';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(titre, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: p.texte)),
      const SizedBox(height: 6),
      if (toutOuRien)
        SizedBox(
          height: 72,
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('invite-marche'),
            onPressed: () => _session.commanderSection(id, pct: etat.pct > 0 ? 0 : 100),
            child: Text(etat.pct > 0 ? 'Arrêter' : 'Démarrer', style: const TextStyle(fontSize: 22)),
          ),
        )
      else ...[
        Text(
            etat.pct <= 0
                ? 'À l\'arrêt'
                : 'Vitesse ${etat.pct.round()} %${(cible - etat.pct).abs() >= 1 ? '  →  ${cible.round()} %' : ''}',
            key: const ValueKey('invite-vitesse'),
            style: TextStyle(fontSize: 18, color: p.texteDoux)),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
              trackHeight: 16, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 22)),
          child: Slider(
            key: const ValueKey('invite-curseur'),
            value: cible.clamp(0, 100).toDouble(),
            max: 100,
            divisions: 20,
            onChanged: (v) => _session.piloterSection(id, pct: v),
          ),
        ),
        Row(children: [
          for (final e in [(-1, 'Stop', 0.0), (0, kNomsPresets[0], valeurs[0]), (1, kNomsPresets[1], valeurs[1]), (2, kNomsPresets[2], valeurs[2])])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SizedBox(
                  height: 60,
                  child: FilledButton.tonal(
                    key: ValueKey('invite-preset-${e.$1}'),
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => _session.piloterSection(id, pct: e.$3),
                    child: Text(e.$2, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            key: const ValueKey('invite-sens'),
            style: SegmentedButton.styleFrom(minimumSize: const Size(0, 56), textStyle: const TextStyle(fontSize: 18)),
            segments: const [
              ButtonSegment(value: false, label: Text('◀ Arrière')),
              ButtonSegment(value: true, label: Text('Avant ▶')),
            ],
            selected: {avant},
            onSelectionChanged: (v) => _session.piloterSection(id, avant: v.first),
          ),
        ),
      ],
    ]);
  }

  Widget _panneau(Pal p) {
    final c = widget.c;
    final m = materielDe(c);
    final sections = [
      for (final x in c.layout.sections)
        if (c.topo.sectionsAlimentees.contains(x.id) && m.sections.containsKey(x.id)) x
    ];
    final choix = sections.any((x) => x.id == _choix) ? _choix : (sections.isEmpty ? null : sections.first.id);
    return Material(
      color: p.surface,
      child: ListenableBuilder(
        listenable: _session,
        builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          Row(children: [
            _cadenas(p),
            const SizedBox(width: 6),
            Expanded(child: Text('Mode invité', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: p.texte))),
          ]),
          const SizedBox(height: 4),
          _liaison(p),
          const SizedBox(height: 12),
          _arretUrgence(p),
          const SizedBox(height: 14),
          if (sections.isEmpty)
            Text('Aucune voie n\'est reliée à la carte : demande au propriétaire du réseau.',
                style: TextStyle(fontSize: 16, color: p.texteDoux))
          else ...[
            if (sections.length > 1) ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final x in sections)
                  ChoiceChip(
                    key: ValueKey('invite-voie-${x.id}'),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    label: Text(
                        _session.trainDeSection(x.id) == null ? x.nom : '${x.nom} · ${_session.trainDeSection(x.id)!.nom}',
                        style: const TextStyle(fontSize: 16)),
                    selected: x.id == choix,
                    onSelected: (_) => setState(() => _choix = x.id),
                  ),
              ]),
              const SizedBox(height: 14),
            ],
            _commande(p, choix!, sections.firstWhere((x) => x.id == choix).nom, m.sections[choix]),
          ],
          const Divider(height: 32),
          Row(children: [
            Expanded(child: Text('Lumières', style: TextStyle(fontSize: 18, color: p.texte))),
            Transform.scale(
              scale: 1.3,
              child: Switch(
                  key: const ValueKey('invite-lumieres'),
                  value: _session.toutesLumieresAllumees,
                  onChanged: _session.lampesCablees.isEmpty ? null : _session.commanderToutesLumieres),
            ),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 60,
            child: FilledButton.tonal(
              key: const ValueKey('invite-auto'),
              onPressed: () {
                if (_session.modeAuto) {
                  _session.arreterAuto();
                } else {
                  final r = _session.demarrerAuto();
                  if (r != null) _message(r);
                }
              },
              child: Text(_session.modeAuto ? 'Arrêter le mode auto' : 'Lancer le mode auto (trains automatiques)',
                  style: const TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(height: 12),
          Text('Touche un aiguillage sur le plan pour le changer de direction.',
              style: TextStyle(fontSize: 14, color: p.texteFaible)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Row(children: [
      Expanded(
        child: Stack(children: [
          Positioned.fill(child: ClipRect(child: EditorCanvas(c: widget.c, lectureSeule: true, surToucher: _toucher))),
          Positioned(top: 12, left: 12, right: 12, child: Center(child: BandeauIncidents(session: _session, grand: true))),
        ]),
      ),
      VerticalDivider(width: 1, color: p.bordure),
      SizedBox(width: 400, child: _panneau(p)),
    ]);
  }
}
