import 'package:flutter/material.dart';

import '../addons/elements.dart';
import '../addons/registre.dart';
import '../services/reglages.dart';
import 'sons_ui.dart';
import '../editor/catalogue_panel.dart';
import '../editor/dialogs.dart';
import '../editor/editor_canvas.dart';
import '../editor/editor_controller.dart';
import '../editor/properties_panel.dart';
import '../logic/alertes_collecte.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import 'alertes_ui.dart';
import '../editor/vue_niveaux.dart';
import '../logic/niveaux_separes.dart';

class ConceptionView extends StatefulWidget {
  const ConceptionView({super.key, required this.c, required this.onEditeurCatalogue});
  final EditorController c;
  final VoidCallback onEditeurCatalogue;

  @override
  State<ConceptionView> createState() => _ConceptionViewState();
}

class _ConceptionViewState extends State<ConceptionView> {
  bool _catalogueOuvert = true;
  static const double _largeurPanneau = 300;

  /// V6.6 : plan découpé, un dessin par niveau (consultation).
  bool _separes = false;

  void _basculerNiveaux() {
    final c = widget.c;
    if (!_separes && separerNiveaux(c.layout, c.def, c.topo).length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Un seul niveau : toutes les voies sont à la même altitude')));
      return;
    }
    setState(() => _separes = !_separes);
  }

  /// Toucher un rail dans un dessin : retour au plan, rail sélectionné.
  void _ouvrirRail(Offset monde, CoucheNiveau k) {
    final c = widget.c;
    final p = c.pointVoieSous(monde, parmi: k.pleins) ?? c.pointVoieSous(monde, parmi: k.pales);
    if (p == null) return;
    setState(() => _separes = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      c.changerMode(ModeEdition.selection);
      c.changerNiveauActif(null);
      c.selection
        ..clear()
        ..add(p.rail);
      c.centrerVue(monde);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = Pal.of(context);
    return Row(children: [
      _BarreOutils(
        c: c,
        catalogueOuvert: _catalogueOuvert,
        onCatalogue: () => setState(() => _catalogueOuvert = !_catalogueOuvert),
        separes: _separes,
        onSeparer: _basculerNiveaux,
      ),
      VerticalDivider(width: 1, color: p.bordure),
      if (_separes)
        Expanded(child: VueNiveaux(c: c, onFermer: () => setState(() => _separes = false), surToucher: _ouvrirRail))
      else
      Expanded(
        child: Stack(children: [
          Positioned.fill(child: AncreTuto('conception-plan', child: EditorCanvas(c: c))),
          Positioned.fill(
              child: SurbrillanceAlerte(
                  c: c,
                  cablage: false,
                  zones: c.zonesAlerte,
                  cadrer: (z, t) {
                    c.definirTaille(t);
                    c.cadrerZone(z);
                  },
                  versEcran: c.versEcran)),
          Positioned(
            left: 0,
            right: 0,
            top: 12,
            child: ListenableBuilder(
              listenable: c,
              builder: (context, _) => c.mode != ModeEdition.mesure || c.mesures.isEmpty
                  ? const SizedBox.shrink()
                  : Center(
                      child: FilledButton.tonal(
                          onPressed: c.effacerMesures, child: const Text('Effacer les mesures'))),
            ),
          ),
          Positioned(left: 12, top: 12, child: AncreTuto('conception-proprietes', child: PanneauProprietes(c: c))),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            left: 0,
            right: _catalogueOuvert ? _largeurPanneau : 0,
            bottom: 0,
            child: AncreTuto('conception-etat', child: _BarreEtat(c: c)),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            top: 0,
            bottom: 0,
            width: _largeurPanneau,
            right: _catalogueOuvert ? 0 : -_largeurPanneau - 1,
            child: AncreTuto(
              'conception-catalogue',
              child: CataloguePanel(
                key: ValueKey(c.versionCatalogue),
                c: c,
                onEditeur: widget.onEditeurCatalogue,
                onFermer: () => setState(() => _catalogueOuvert = false),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _BarreOutils extends StatelessWidget {
  const _BarreOutils(
      {required this.c,
      required this.catalogueOuvert,
      required this.onCatalogue,
      required this.separes,
      required this.onSeparer});
  final EditorController c;
  final bool catalogueOuvert;
  final VoidCallback onCatalogue;
  final bool separes;
  final VoidCallback onSeparer;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        Widget outil(Ic i, String aide, VoidCallback? f, {bool actif = false, Widget? enfant}) =>
            AncreTuto('outil-${i.name}', child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Tooltip(
                message: aide,
                waitDuration: const Duration(milliseconds: 400),
                child: InkWell(
                  borderRadius: BorderRadius.circular(kRayon),
                  onTap: f,
                  child: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: actif ? p.surfaceAlt : null,
                      borderRadius: BorderRadius.circular(kRayon),
                      border: Border.all(color: actif ? p.bordure : Colors.transparent),
                    ),
                    child: enfant ??
                        IconeFine(i,
                            taille: 19,
                            couleur: f == null
                                ? p.texteFaible.withAlpha(0x70)
                                : (actif ? p.accent : p.texteDoux)),
                  ),
                ),
              ),
            ));
        Widget mode(ModeEdition m, Ic i, String t) =>
            outil(i, t, () => c.changerMode(m), actif: c.mode == m);
        Widget separateur() => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SizedBox(width: 22, child: Divider(height: 1, color: p.bordure)),
            );
        final sel = c.selection.isNotEmpty || c.elementSelectionne != null;
        final alertes = collecterAlertes(c.layout, c.def, c.topo, c.courant);
        final nivLabel = c.niveauActif == null ? 'Tous' : c.niveauDe(c.niveauActif!).nom;
        return Container(
          width: 52,
          color: p.surface,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              mode(ModeEdition.selection, Ic.selection, 'Sélection / déplacement'),
              mode(ModeEdition.vue, Ic.deplacer, 'Déplacer la vue'),
              mode(ModeEdition.coupure, Ic.ciseaux, 'Placer une coupure'),
              mode(ModeEdition.alimentation, Ic.eclair, 'Placer une alimentation'),
              mode(ModeEdition.feu, Ic.feu, 'Placer un feu 3 couleurs'),
              mode(ModeEdition.gare, Ic.gare, 'Placer une gare (point d\'arrêt)'),
              mode(ModeEdition.detecteur, Ic.detecteur, 'Placer un détecteur'),
              mode(ModeEdition.passage, Ic.passage, 'Placer un passage à niveau'),
              mode(ModeEdition.mesure, Ic.regle, 'Mètre ruban (mesurer)'),
              ValueListenableBuilder<bool>(
                valueListenable: selectionLignes,
                builder: (context, v, _) => KeyedSubtree(
                  key: const ValueKey('conception-surlignage'),
                  child: outil(Ic.surlignage, v ? 'Masquer surlignage et polarité' : 'Afficher surlignage et polarité', () {
                    reglerSelectionLignes(!v);
                    if (v) c.isolerLigne(null);
                  }, actif: v),
                ),
              ),
              outil(Ic.son, 'Sons et annonces', () => ouvrirSons(context, c)),
              separateur(),
              outil(
                Ic.aimant,
                c.snapActif
                    ? (c.snapSuspendu ? 'Aimantation suspendue (Alt)' : 'Aimantation active')
                    : 'Aimantation désactivée',
                c.basculerAimantation,
                actif: c.aimantation,
              ),
              outil(Ic.tournerG, 'Rotation −15° (Maj+R)',
                  sel ? () => c.tournerSelection(-15.0) : null),
              outil(Ic.tournerD, 'Rotation +15° (R)', sel ? () => c.tournerSelection(15.0) : null),
              outil(Ic.dupliquer, 'Dupliquer (Ctrl+D)', sel ? c.dupliquerSelection : null),
              outil(Ic.poubelle, 'Supprimer (Suppr)',
                  sel || c.marqueurSelectionne != null || (c.mode == ModeEdition.mesure && c.mesureChoisie != null)
                      ? c.supprimer
                      : null),
              separateur(),
              outil(Ic.ajuster, 'Ajuster la vue', c.ajusterVue),
              outil(Ic.cible, 'Aller à…', () => dialogueAllerA(context, c)),
              AncreTuto('outil-calques', child: PopupMenuButton<int>(
                tooltip: 'Niveau affiché : $nivLabel',
                padding: EdgeInsets.zero,
                onSelected: (v) {
                  if (v == -2) {
                    dialogueNiveaux(context, c);
                  } else if (v == -3) {
                    onSeparer();
                  } else {
                    c.changerNiveauActif(v == -1 ? null : v);
                  }
                },
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                      value: -1,
                      checked: c.niveauActif == null,
                      child: const Text('Tous les niveaux')),
                  for (final n in c.layout.niveaux)
                    CheckedPopupMenuItem(
                        value: n.id,
                        checked: c.niveauActif == n.id,
                        child: Text('${n.nom} (${n.altitude.toStringAsFixed(0)} mm)')),
                  const PopupMenuDivider(),
                  CheckedPopupMenuItem(value: -3, checked: separes, child: const Text('Séparer les niveaux')),
                  const PopupMenuItem(value: -2, child: Text('Gérer les niveaux…')),
                ],
                child: SizedBox(
                  width: 46,
                  child: Column(children: [
                    const SizedBox(height: 8),
                    IconeFine(Ic.calques,
                        taille: 19, couleur: c.niveauActif == null ? p.texteDoux : p.accent),
                    const SizedBox(height: 2),
                    Text(nivLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9.5, color: p.texteFaible)),
                    const SizedBox(height: 4),
                  ]),
                ),
              )),
              outil(Ic.nuancier, 'Sections', () => dialogueSections(context, c)),
              outil(
                Ic.polarite,
                c.afficherCourant ? 'Masquer le courant (+ / −)' : 'Afficher le courant (+ / −)',
                c.basculerCourant,
                actif: c.afficherCourant,
              ),
              outil(
                Ic.attention,
                resumeAlertes(alertes),
                () => dialogueAlertes(context, c),
                enfant: IconeAlertes(alertes),
              ),
              separateur(),
              outil(Ic.livre, catalogueOuvert ? 'Masquer le catalogue' : 'Afficher le catalogue',
                  onCatalogue,
                  actif: catalogueOuvert),
              // V7.2 : éléments apportés par les extensions installées.
              if (Registre.addons.any((a) => a.elements.isNotEmpty))
                PopupMenuButton<VoidCallback>(
                  key: const ValueKey('outil-extensions'),
                  tooltip: 'Poser un élément d\'extension',
                  icon: Icon(Icons.extension_outlined, size: 19, color: p.texteDoux),
                  onSelected: (f) => f(),
                  itemBuilder: (_) => [
                    for (final a in Registre.addons)
                      for (final t in a.elements)
                        PopupMenuItem(value: () => c.ajouterElement(a, t), child: Text('${a.nom} · ${t.nom}')),
                  ],
                ),
            ]),
          ),
        );
      },
    );
  }
}

class _BarreEtat extends StatelessWidget {
  const _BarreEtat({required this.c});
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final aide = switch (c.mode) {
          ModeEdition.selection when c.multiSelection =>
            'Multi-sélection : toucher = ajouter / retirer · glisser = déplacer le groupe · Échap = terminer',
          ModeEdition.selection =>
            'Toucher : sélectionner · glisser dans le vide : rectangle (→ contenus, ← touchés) · appui long : multi-sélection · Alt : sans aimantation',
          ModeEdition.vue => 'Glisser : déplacer la vue · pincer ou molette : zoomer',
          ModeEdition.coupure =>
            'Toucher une jonction ou un rail pour poser une coupure · glisser pour la déplacer',
          ModeEdition.alimentation =>
            'Toucher une jonction ou un rail pour poser une alimentation · glisser pour la déplacer',
          ModeEdition.feu => 'Toucher un rail pour poser un feu · glisser pour le déplacer · réglages dans le panneau',
          ModeEdition.gare => 'Toucher un rail pour poser une gare (point d\'arrêt de la section) · glisser pour la déplacer',
          ModeEdition.detecteur =>
            'Toucher un rail pour poser un détecteur (câblé comme un bouton poussoir) · glisser pour le déplacer',
          ModeEdition.mesure =>
            'Glisser d\'un point à l\'autre (ou toucher les deux) · tirer une extrémité pour ajuster · corbeille : effacer',
          ModeEdition.passage =>
            'Toucher un rail pour poser un passage à niveau · détecteurs de chaque côté dans le panneau',
        };
        final style = TextStyle(fontSize: 11.5, color: p.texteFaible);
        return Container(
          height: 26,
          decoration: BoxDecoration(
            color: p.surface.withAlpha(0xE6),
            border: Border(top: BorderSide(color: p.bordure)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Text(
                '${c.layout.rails.length} rails · ${c.layout.sections.length} sections · '
                '${(c.longueurTotale() / 1000).toStringAsFixed(2)} m · '
                '1 px = ${(1 / c.scale).toStringAsFixed(1)} mm'
                '${c.selection.length > 1 ? ' · ${c.selection.length} sélectionnés' : ''}'
                '${elementsMasques(c.layout.addons) > 0 ? ' · ${elementsMasques(c.layout.addons)} élément(s) d\'extension masqué(s)' : ''}',
                style: style.copyWith(color: p.texteDoux)),
            const SizedBox(width: 16),
            Expanded(child: Text(aide, style: style, overflow: TextOverflow.ellipsis)),
          ]),
        );
      },
    );
  }
}
