import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../blocs/blocs_view.dart';
import '../cablage/cablage_view.dart';
import '../editor/editor_canvas.dart';
import '../editor/vue_niveaux.dart';
import '../logic/niveaux_separes.dart';
import '../editor/editor_controller.dart';
import '../logic/sim_session.dart';
import '../model/layout.dart';
import '../services/reglages.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../view3d/vue3d.dart';
import 'auto_ui.dart';
import 'automatismes_ui.dart';
import 'barre_lignes.dart';
import 'incidents_ui.dart';
import 'invite_ui.dart';
import '../tutoriel/ancres.dart';
import 'panneau_pilotage.dart';
import 'trains_ui.dart';

enum ModeSimulation { plan, vue3d, cablage, blocs }

/// Onglet Simulation. Par défaut en plein écran (plan ou 3D seuls, trois
/// boutons flottants : 2D/3D, quitter le plein écran, pilotage). Hors plein
/// écran : colonne d'icônes à gauche (câblage et programmes compris).
/// Le moteur de programmes et les commandes vivent dans [SimSession].
class SimulationView extends StatefulWidget {
  const SimulationView(
      {super.key,
      required this.c,
      required this.plein,
      required this.onPlein,
      required this.onQuitter,
      this.onInvite,
      this.invite = false,
      this.onSortirInvite});
  final EditorController c;
  final bool plein;
  final ValueChanged<bool> onPlein;
  final VoidCallback onQuitter;

  /// V5.8 : passe en mode invité (conduite seule, réglages verrouillés).
  final VoidCallback? onInvite;

  /// V5.9 : mode invité = cette même simulation en plein écran, sans débogage,
  /// sans gestion des trains ni édition ; la sortie se fait par le menu
  /// (appui long de 3 s), via [onSortirInvite].
  final bool invite;
  final VoidCallback? onSortirInvite;

  @override
  State<SimulationView> createState() => _SimulationViewState();
}

class _SimulationViewState extends State<SimulationView> {
  final FocusNode _focus = FocusNode(debugLabel: 'simulation');
  late final SimSession _session = SimSession(widget.c);
  ModeSimulation _mode = ModeSimulation.plan;
  bool _panneau = false;
  final GlobalKey _cleZone = GlobalKey(debugLabel: 'zone-simulation');

  /// V5.7 : rectangle écran du premier aiguillage (visites guidées).
  Rect? _rectAiguillage() {
    if (_mode != ModeSimulation.plan) return null;
    final c = widget.c;
    RailInstance? r;
    for (final x in c.layout.rails) {
      if (c.estActif(x) && c.def(x.defId).estAiguillage) {
        r = x;
        break;
      }
    }
    if (r == null) return null;
    final b = c.bornesRails([r.id]);
    final zone = _cleZone.currentContext?.findRenderObject();
    if (b == null || zone is! RenderBox || !zone.attached || !zone.hasSize) return null;
    final o = zone.localToGlobal(Offset.zero);
    final res = Rect.fromPoints(o + c.versEcran(b.topLeft), o + c.versEcran(b.bottomRight));
    // Un petit aiguillage reste visible et touchable.
    final centre = res.center;
    return Rect.fromCenter(center: centre, width: math.max(res.width, 56), height: math.max(res.height, 56));
  }

  @override
  void initState() {
    super.initState();
    // Ouvert depuis un avertissement de câblage.
    final c = widget.c;
    if ((c.alerte?.surCablage ?? false) && c.serieAlerte != c.serieAlerteTraitee) _mode = ModeSimulation.cablage;
    // Prend le focus clavier à la conception (Échap = quitter).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    widget.c.placement.addListener(_surPlacement);
    if (widget.c.placement.value != null) _mode = ModeSimulation.plan;
    enregistrerAncreDyn('plan-aiguillage', _rectAiguillage);
    _cadrerPlan();
  }

  /// Un train attend d'être placé : retour au plan.
  void _surPlacement() {
    if (!mounted) return;
    setState(() {
      if (widget.c.placement.value != null) {
        _mode = ModeSimulation.plan;
        _panneau = false;
      }
    });
  }

  @override
  void didUpdateWidget(SimulationView old) {
    super.didUpdateWidget(old);
    if (old.plein != widget.plein) {
      if (widget.plein && (_mode == ModeSimulation.cablage || _mode == ModeSimulation.blocs)) {
        _mode = ModeSimulation.plan;
      }
      _cadrerPlan();
    }
  }

  /// Le plan 2D montre tout le réseau quand la zone de dessin change.
  void _cadrerPlan() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mode == ModeSimulation.plan) widget.c.ajusterVue();
    });
  }

  void _choisir(ModeSimulation m) {
    setState(() => _mode = m);
    _cadrerPlan();
  }

  void _basculerDebug() => debugVisible.value = !debugVisible.value;

  /// V6.6 : plan découpé, un dessin par niveau.
  bool _separes = false;

  void _basculerNiveaux() {
    final c = widget.c;
    if (!_separes && separerNiveaux(c.layout, c.def, c.topo).length < 2) {
      _message('Un seul niveau : toutes les voies sont à la même altitude', long: true);
      return;
    }
    final en3d = _mode != ModeSimulation.plan;
    if (en3d) _choisir(ModeSimulation.plan);
    setState(() => _separes = en3d || !_separes);
  }

  void _toucherNiveau(Offset monde, CoucheNiveau k) {
    final c = widget.c;
    if (_toucherPlan(monde, parmi: k.pleins)) return;
    c.isolerLigne(c.ligneSous(monde, parmi: k.pleins));
  }

  void _toucherLongNiveau(Offset monde, CoucheNiveau k) {
    if (_toucherLongPlan(monde, parmi: k.pleins)) return;
    final r = widget.c.appareilSous(monde, parmi: k.pleins);
    if (r != null) _surAppareilLong(r);
  }

  bool _toucherPlan(Offset monde, {Set<String>? parmi}) {
    final train = widget.c.placement.value;
    if (train != null) {
      dialoguePlacement(context, _session, train, monde, parmi: parmi);
      return true;
    }
    final pn = widget.c.passageSous(monde);
    if (pn != null && (parmi?.contains(pn.pos.rail) ?? true)) {
      _session.basculerPassage(pn.id);
      _message(widget.c.passagesFermes.contains(pn.id) ? '${pn.nom} : fermé' : '${pn.nom} : ouvert');
      return true;
    }
    var f = widget.c.feuSous(monde);
    if (f != null && !(parmi?.contains(f.pos.rail) ?? true)) f = null;
    if (f == null) {
      // Un invité ne simule pas de détecteur.
      if (widget.invite) return false;
      if (parmi != null && widget.c.pointVoieSous(monde, parmi: parmi) == null) return false;
      final d = widget.c.detecteurSous(monde);
      if (d == null) return false;
      _session.impulsionDetecteur(d);
      return true;
    }
    _session.forcerFeu(f.id);
    _message(_session.feuxForces.contains(f.id) ? '${f.nom} : rouge forcé' : '${f.nom} : automatique');
    return true;
  }

  bool _toucherLongPlan(Offset monde, {Set<String>? parmi}) {
    if (widget.invite) return false; // l'édition d'un feu est réservée au propriétaire
    final f = widget.c.feuSous(monde);
    if (f == null || !(parmi?.contains(f.pos.rail) ?? true)) return false;
    editerFeu(context, widget.c, feu: f);
    return true;
  }

  @override
  void dispose() {
    retirerAncreDyn('plan-aiguillage');
    widget.c.placement.removeListener(_surPlacement);
    _session.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _bouton(Pal p, Ic i, String aide, VoidCallback onTap, {bool actif = false, Color? couleur, String? ancre}) {
    final bouton = Tooltip(
      message: aide,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          margin: const EdgeInsets.only(bottom: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: actif ? p.accentDoux : p.surface.withAlpha(0xB0),
            shape: BoxShape.circle,
            border: Border.all(color: actif ? p.accent : p.bordure),
          ),
          child: IconeFine(i, taille: 18, couleur: couleur ?? (actif ? p.accent : p.texteDoux)),
        ),
      ),
    );
    return ancre == null ? bouton : AncreTuto(ancre, child: bouton);
  }

  Widget _flottant(Pal p, Key cle, Ic i, String aide, VoidCallback onTap, {bool actif = false}) => Tooltip(
        message: aide,
        child: Material(
          key: cle,
          color: actif ? p.accentDoux : p.surface.withAlpha(0xD0),
          shape: CircleBorder(side: BorderSide(color: actif ? p.accent : p.bordureForte)),
          elevation: 3,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 52,
              height: 52,
              child: Center(child: IconeFine(i, taille: 24, couleur: actif ? p.accent : p.texte)),
            ),
          ),
        ),
      );

  /// Appui long sur un aiguillage (position suivante) ou une plaque tournante
  /// (choix de la voie) : remplace les sélecteurs du panneau de pilotage.
  void _surAppareilLong(RailInstance r) {
    final d = widget.c.def(r.defId);
    HapticFeedback.mediumImpact();
    if (d.estPlaque) {
      final refus = _session.plaqueRefusee(r.id);
      if (refus != null) {
        _message(refus, long: true);
        return;
      }
      _choisirVoie(r);
      return;
    }
    if (!d.estAiguillage) return;
    final e = (_session.etatRail(r.id) + 1) % d.etats.length;
    final refus = _session.commanderAiguillageManuel(r.id, e);
    if (refus != null) {
      _message(refus, long: true);
      return;
    }
    final nom = e < d.nomsEtats.length ? d.nomsEtats[e] : 'Position ${e + 1}';
    // Sans carte prête, seul l'écran change : aucune impulsion n'est envoyée.
    _message(_session.liaison.prete
        ? 'Aiguillage ${r.id} : $nom'
        : 'Aiguillage ${r.id} : $nom — carte non connectée, rien n\'est envoyé au relais',
        long: !_session.liaison.prete);
  }

  void _message(String texte, {bool long = false}) {
    final m = ScaffoldMessenger.maybeOf(context);
    m?.clearSnackBars();
    m?.showSnackBar(SnackBar(
        content: Text(texte),
        duration: Duration(milliseconds: long ? 3200 : 1400),
        behavior: SnackBarBehavior.floating,
        width: long ? 420 : 280));
  }

  Future<void> _choisirVoie(RailInstance r) async {
    final d = widget.c.def(r.defId);
    final actuel = _session.etatRail(r.id);
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Plaque tournante ${r.id}'),
        children: [
          for (var i = 0; i < d.etats.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, i),
              child: Row(children: [
                Expanded(child: Text('Voie ${i + 1}')),
                if (i == actuel) const Icon(Icons.check, size: 18),
              ]),
            ),
        ],
      ),
    );
    if (v != null && v != actuel) _session.commanderPlaque(r.id, v);
  }

  /// Interrupteur général des lumières (plan et 3D).
  Widget _interrupteurLumieres(Pal p) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final aucune = _session.lampesCablees.isEmpty;
          final on = _session.toutesLumieresAllumees;
          return Tooltip(
            message: aucune
                ? (_session.lampes.isEmpty
                    ? 'Aucune lampe dans le câblage'
                    : 'Aucune lampe câblée à la carte : câble une lampe dans l\'onglet Câblage')
                : 'Allumer / éteindre toutes les lumières',
            child: Material(
              key: const ValueKey('interrupteur-lumieres'),
              color: p.surface.withAlpha(0xD0),
              shape: StadiumBorder(side: BorderSide(color: on ? p.accent : p.bordureForte)),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.only(left: 14, right: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Lumières', style: TextStyle(fontSize: 13, color: aucune ? p.texteFaible : p.texte)),
                  Switch(value: on, onChanged: aucune ? null : _session.commanderToutesLumieres),
                ]),
              ),
            ),
          );
        },
      );

  Widget _contenu() {
    final c = widget.c;
    switch (_mode) {
      case ModeSimulation.plan:
        if (_separes) {
          return VueNiveaux(
              c: c,
              trains: true,
              onFermer: () => setState(() => _separes = false),
              surToucher: _toucherNiveau,
              surToucherLong: _toucherLongNiveau);
        }
        // Le plan se redessine seul quand le contrôleur change : pas de
        // reconstruction à chaque pas d'un programme.
        return EditorCanvas(
            c: c,
            lectureSeule: true,
            surAppareilLong: _surAppareilLong,
            surToucher: _toucherPlan,
            surToucherLong: _toucherLongPlan);
      case ModeSimulation.vue3d:
        return Vue3D(c: c, session: _session, epuree: widget.plein, surAppareilLong: _surAppareilLong);
      case ModeSimulation.cablage:
        return CablageView(c: c, session: _session);
      case ModeSimulation.blocs:
        return BlocsView(c: c, session: _session);
    }
  }

  /// Bandeau du haut : placement en cours, ou train lu par le lecteur NFC.
  Widget _bandeau(Pal p) => ListenableBuilder(
        listenable: Listenable.merge([_session, widget.c.placement]),
        builder: (context, _) {
          final c = widget.c;
          final aPlacer = c.placement.value;
          final id = aPlacer ?? _session.tagLu;
          final t = c.layout.trains.where((x) => x.id == id).firstOrNull;
          if (t == null) return const SizedBox.shrink();
          return Material(
            key: const ValueKey('bandeau-train'),
            color: p.surface,
            elevation: 4,
            shape: StadiumBorder(side: BorderSide(color: p.accent)),
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(aPlacer != null ? 'Touchez un rail pour placer « ${t.nom} »' : '« ${t.nom} » lu',
                    style: const TextStyle(fontSize: 13)),
                if (aPlacer == null)
                  TextButton(
                      onPressed: () {
                        _session.oublierTagLu();
                        c.placement.value = t.id;
                      },
                      child: const Text('Placer')),
                IconButton(
                    tooltip: 'Fermer',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => aPlacer != null ? c.placement.value = null : _session.oublierTagLu()),
              ]),
            ),
          );
        },
      );

  Widget _zone() => Stack(children: [
        Positioned.fill(key: _cleZone, child: AncreTuto('sim-plan', child: ClipRect(child: _contenu()))),
        if (!widget.invite && (_mode == ModeSimulation.plan || _mode == ModeSimulation.vue3d))
          Positioned(top: 12, left: 70, right: 70, child: Center(child: _bandeau(Pal.of(context)))),
        // V5.8 : incidents (liaison coupée, ILS manqué, deux trains dans un canton…).
        Positioned(
          top: 64,
          left: _panneau ? kLargeurPanneau + 12 : 70,
          right: 70,
          child: Center(child: BandeauIncidents(session: _session)),
        ),
        if (_panneau)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: AncreTuto(
              'pilotage-panneau',
              child: PanneauPilotage(
                  session: _session,
                  invite: widget.invite,
                  onFermer: () => setState(() => _panneau = false)),
            ),
          ),
        if (_mode == ModeSimulation.plan || _mode == ModeSimulation.vue3d) ...[
          Positioned(
            left: _panneau ? kLargeurPanneau + 12 : 12,
            right: 170, // place de l'interrupteur des lumières
            // Hors plein écran, la 3D affiche son aide tout en bas.
            bottom: _mode == ModeSimulation.vue3d && !widget.plein ? 32 : 12,
            child: Align(alignment: Alignment.bottomLeft, child: AncreTuto('sim-lignes', child: BarreLignes(c: widget.c))),
          ),
          if (!widget.plein) Positioned(right: 12, bottom: 12, child: _interrupteurLumieres(Pal.of(context))),
        ],
      ]);

  bool _menu = false;

  /// Plein écran : un seul bouton, le reste se déplie dans un menu.
  Widget _pleinEcran(Pal p) {
    final en3d = _mode == ModeSimulation.vue3d;
    void puis(VoidCallback f) {
      setState(() => _menu = false);
      f();
    }

    Widget ligne(Key cle, Ic i, String texte, VoidCallback onTap, {bool actif = false, Widget? fin}) => AncreTuto(
          cle is ValueKey<String> ? cle.value : texte,
          child: ListTile(
            key: cle,
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: IconeFine(i, taille: 20, couleur: actif ? p.accent : p.texte),
            title: Text(texte, style: TextStyle(fontSize: 14, color: actif ? p.accent : p.texte)),
            trailing: fin,
            onTap: onTap,
          ),
        );

    return Stack(children: [
      Positioned.fill(child: _zone()),
      if (_menu) Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => setState(() => _menu = false))),
      Positioned(
        right: 12,
        top: 12,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          AncreTuto(
            'flottant-menu',
            child: _flottant(p, const ValueKey('flottant-menu'), _menu ? Ic.fermer : Ic.menu, 'Menu',
                () => setState(() => _menu = !_menu),
                actif: _menu),
          ),
          if (_menu)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: AncreTuto('menu-simulation', child: Material(
                key: const ValueKey('menu-simulation'),
                color: p.surface,
                elevation: 6,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.bordureForte)),
                child: SizedBox(
                  width: 260,
                  child: ListenableBuilder(
                    listenable: _session,
                    builder: (context, _) {
                      final aucune = _session.lampesCablees.isEmpty;
                      return Column(mainAxisSize: MainAxisSize.min, children: [
                        ligne(const ValueKey('menu-pilotage'), Ic.options, 'Pilotage des appareils',
                            () => puis(() => setState(() => _panneau = !_panneau)),
                            actif: _panneau),
                        ligne(const ValueKey('menu-vue'), en3d ? Ic.plan2d : Ic.cube, en3d ? 'Passer en 2D' : 'Passer en 3D',
                            () => puis(() => _choisir(en3d ? ModeSimulation.plan : ModeSimulation.vue3d))),
                        ligne(const ValueKey('menu-niveaux'), Ic.etages,
                            _separes ? 'Réunir les niveaux' : 'Séparer les niveaux', () => puis(_basculerNiveaux),
                            actif: _separes),
                        ligne(
                            const ValueKey('menu-auto'),
                            Ic.lecture,
                            'Mode auto',
                            () => puis(() => widget.invite ? dialogueAutoInvite(context, _session) : ouvrirAuto(context, _session)),
                            actif: _session.modeAuto),
                        ligne(
                          const ValueKey('menu-lumieres'),
                          Ic.eclair,
                          'Lumières',
                          aucune ? () {} : () => _session.commanderToutesLumieres(!_session.toutesLumieresAllumees),
                          fin: Switch(
                              value: _session.toutesLumieresAllumees,
                              onChanged: aucune ? null : _session.commanderToutesLumieres),
                        ),
                        // Invité : ni débogage, ni autre mode, ni sortie du plein écran.
                        if (!widget.invite)
                          ValueListenableBuilder<bool>(
                            valueListenable: debugVisible,
                            builder: (context, v, _) => ligne(const ValueKey('menu-debug'), Ic.debug, 'Débogage carte',
                                () => puis(_basculerDebug),
                                actif: v),
                          ),
                        if (!widget.invite && widget.onInvite != null)
                          ligne(const ValueKey('menu-invite'), Ic.options, 'Mode invité', () => puis(widget.onInvite!)),
                        const Divider(height: 1),
                        if (widget.invite)
                          LigneSortieInvite(onSortir: widget.onSortirInvite ?? () {})
                        else
                          ligne(const ValueKey('menu-quitter'), Ic.reduire, 'Quitter le plein écran', () => puis(() => widget.onPlein(false))),
                      ]);
                    },
                  ),
                ),
              )),
            ),
        ]),
      ),
    ]);
  }

  Widget _fenetre(Pal p) => Row(children: [
        Container(
          width: 54,
          color: p.fond,
          padding: const EdgeInsets.only(top: 10),
          child: SingleChildScrollView(
            child: Column(children: [
              _bouton(p, Ic.ajuster, 'Plein écran', () => widget.onPlein(true), ancre: 'sim-col-plein'),
              const SizedBox(height: 8),
              _bouton(p, Ic.plan2d, 'Plan (vue de dessus)', () => _choisir(ModeSimulation.plan),
                  actif: _mode == ModeSimulation.plan, ancre: 'sim-col-plan'),
              _bouton(p, Ic.etages, 'Séparer les niveaux', _basculerNiveaux,
                  actif: _separes && _mode == ModeSimulation.plan, ancre: 'sim-col-niveaux'),
              _bouton(p, Ic.cube, 'Vue 3D (altitudes, ponts, tunnels)', () => _choisir(ModeSimulation.vue3d),
                  actif: _mode == ModeSimulation.vue3d, ancre: 'sim-col-3d'),
              _bouton(p, Ic.fil, 'Câblage (vue de dessus)', () => _choisir(ModeSimulation.cablage),
                  actif: _mode == ModeSimulation.cablage, ancre: 'sim-col-cablage'),
              _bouton(p, Ic.blocs, 'Programmes par blocs', () => _choisir(ModeSimulation.blocs),
                  actif: _mode == ModeSimulation.blocs, ancre: 'sim-col-blocs'),
              const SizedBox(height: 8),
              _bouton(p, Ic.options, 'Pilotage des appareils', () => setState(() => _panneau = !_panneau),
                  actif: _panneau, ancre: 'sim-col-pilotage'),
              ListenableBuilder(
                listenable: _session,
                builder: (context, _) => _bouton(
                    p, Ic.lecture, 'Mode auto', () => ouvrirAuto(context, _session),
                    actif: _session.modeAuto, ancre: 'sim-col-auto'),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: debugVisible,
                builder: (context, v, _) =>
                    _bouton(p, Ic.debug, 'Débogage : échanges avec la carte', _basculerDebug,
                        actif: v, ancre: 'sim-col-debug'),
              ),
              ListenableBuilder(
                listenable: _session,
                builder: (context, _) => _session.actif
                    ? _bouton(p, Ic.arret, 'Arrêter le programme', _session.arreter, couleur: p.danger)
                    : const SizedBox.shrink(),
              ),
            ]),
          ),
        ),
        VerticalDivider(width: 1, color: p.bordure),
        Expanded(child: _zone()),
      ]);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (widget.invite) return; // un invité ne quitte ni le plein écran ni la simulation
          widget.plein ? widget.onPlein(false) : widget.onQuitter();
        },
      },
      child: Focus(
          focusNode: _focus,
          child: widget.plein ? _pleinEcran(p) : _fenetre(p)),
    );
  }
}
