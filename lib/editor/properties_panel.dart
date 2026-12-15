import 'package:flutter/material.dart';

import '../logic/topology.dart';
import '../model/automatismes.dart';
import '../model/layout.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';
import '../screens/automatismes_ui.dart';
import 'dialogs.dart';
import 'editor_controller.dart';

/// Panneau flottant des propriétés (rail, groupe, coupure, alimentation).
/// Repliable ; position précise (X, Y, angle) avec pas fins.
class PanneauProprietes extends StatefulWidget {
  const PanneauProprietes({super.key, required this.c});
  final EditorController c;

  @override
  State<PanneauProprietes> createState() => _PanneauProprietesState();
}

class _PanneauProprietesState extends State<PanneauProprietes> {
  bool _replie = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        String? titre;
        Widget? contenu;
        final cp = c.coupureSelectionnee;
        final al = c.alimentationSelectionnee;
        if (cp != null) {
          titre = 'Coupure ${cp.id}';
          contenu = _Coupure(c: c, cp: cp, key: ValueKey(cp.id));
        } else if (al != null) {
          titre = 'Alimentation ${al.id}';
          contenu = _Alim(c: c, al: al, key: ValueKey(al.id));
        } else if (c.feuSelectionne != null) {
          final f = c.feuSelectionne!;
          titre = f.nom;
          contenu = _Auto(c: c, m: f, key: ValueKey(f.id));
        } else if (c.gareSelectionnee != null) {
          final g = c.gareSelectionnee!;
          titre = g.nom;
          contenu = _Auto(c: c, m: g, key: ValueKey(g.id));
        } else if (c.pointSelectionne != null) {
          final d = c.pointSelectionne!;
          titre = d.nom;
          contenu = _Auto(c: c, m: d, key: ValueKey(d.id));
        } else if (c.passageSelectionne != null) {
          final x = c.passageSelectionne!;
          titre = x.nom;
          contenu = _Passage(c: c, x: x, key: ValueKey(x.id));
        } else if (c.selection.length == 1) {
          final r = c.rail(c.selection.first);
          if (r != null) {
            titre = r.id;
            contenu = _Rail(c: c, r: r, key: ValueKey(r.id));
          }
        } else if (c.selection.length > 1) {
          titre = '${c.selection.length} rails';
          contenu = _Groupe(c: c);
        }
        if (contenu == null) return const SizedBox.shrink();
        final p = Pal.of(context);
        final h = MediaQuery.of(context).size.height;
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 320, maxHeight: h * 0.72),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(kRayon + 2),
              border: Border.all(color: p.bordure),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _EnTete(
                titre: titre!,
                multi: c.multiSelection,
                replie: _replie,
                onReplier: () => setState(() => _replie = !_replie),
                onFermer: c.toutDeselectionner,
              ),
              if (!_replie) ...[
                Divider(height: 1, color: p.bordure),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    child: contenu,
                  ),
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}

class _EnTete extends StatelessWidget {
  const _EnTete(
      {required this.titre,
      required this.multi,
      required this.replie,
      required this.onReplier,
      required this.onFermer});
  final String titre;
  final bool multi, replie;
  final VoidCallback onReplier, onFermer;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return InkWell(
      onTap: onReplier,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(children: [
          Expanded(
            child: Text(titre,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall),
          ),
          if (multi)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text('multi-sélection',
                  style: TextStyle(fontSize: 11, color: p.accent)),
            ),
          _BoutonIcone(replie ? Ic.chevronBas : Ic.chevronHaut,
              replie ? 'Déplier' : 'Replier', onReplier),
          _BoutonIcone(Ic.fermer, 'Désélectionner', onFermer),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------ éléments

class _BoutonIcone extends StatelessWidget {
  const _BoutonIcone(this.icone, this.aide, this.onPressed, {this.couleur});
  final Ic icone;
  final String aide;
  final VoidCallback? onPressed;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: aide,
        visualDensity: VisualDensity.compact,
        onPressed: onPressed,
        icon: IconeFine(icone, taille: 17, couleur: couleur),
      );
}

/// Bouton de pas fin (« −10 », « +1 »…).
class _Pas extends StatelessWidget {
  const _Pas(this.libelle, this.onPressed);
  final String libelle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(kRayon),
        onTap: onPressed,
        child: Container(
          height: 30,
          constraints: const BoxConstraints(minWidth: 34),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kRayon),
            border: Border.all(color: p.bordure),
          ),
          child: Text(libelle,
              style: TextStyle(
                  fontSize: 12,
                  color: p.texteDoux,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ),
    );
  }
}

Widget _rubrique(BuildContext context, String t) {
  final p = Pal.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(t.toUpperCase(),
        style: TextStyle(
            fontSize: 10.5, letterSpacing: 0.8, color: p.texteFaible, fontWeight: FontWeight.w600)),
  );
}

Widget _ligne(BuildContext context, String label, Widget w) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        SizedBox(
            width: 82,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: Pal.of(context).texteDoux))),
        Expanded(child: w),
      ]),
    );

Widget _liste<T>(BuildContext context,
    {required T? valeur,
    required List<(T?, String)> options,
    required ValueChanged<T?> onChanged,
    String? indice}) {
  final p = Pal.of(context);
  return DropdownButton<T?>(
    isExpanded: true,
    isDense: true,
    value: options.any((o) => o.$1 == valeur) ? valeur : null,
    hint: indice == null ? null : Text(indice, style: TextStyle(color: p.texteFaible, fontSize: 13)),
    underline: Container(height: 1, color: p.bordure),
    icon: IconeFine(Ic.chevronBas, taille: 14, couleur: p.texteFaible),
    style: TextStyle(fontSize: 13, color: p.texte),
    dropdownColor: p.surface,
    items: [
      for (final o in options)
        DropdownMenuItem<T?>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis)),
    ],
    onChanged: onChanged,
  );
}

Widget _puces<T>(
        {required List<(T, String)> options,
        required bool Function(T) choisi,
        required ValueChanged<T> onChoix}) =>
    Wrap(spacing: 4, runSpacing: 4, children: [
      for (final o in options)
        ChoiceChip(
          label: Text(o.$2),
          selected: choisi(o.$1),
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => onChoix(o.$1),
        ),
    ]);

Widget _interface(BuildContext context, EditorController c, String? valeur,
        ValueChanged<String?> onChanged) =>
    _liste<String>(context,
        valeur: valeur,
        options: [
          (null, '— aucune —'),
          for (final i in c.layout.interfaces) (i.id, '${i.nom} (${i.carte}, ${i.liaison})'),
        ],
        onChanged: onChanged);

const _ouvrages = [('aucun', 'aucun'), ('pont', 'pont'), ('tunnel', 'tunnel')];

// ------------------------------------------------------------ position

class _Position extends StatelessWidget {
  const _Position({required this.c});
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final pos = c.positionSelection();
    if (pos == null) return const SizedBox.shrink();
    final p = Pal.of(context);
    final seul = c.selection.length == 1;
    final cle = '${c.selection.join(',')}|${pos.centre}';
    Widget champ(String label, double v, String suffixe, ValueChanged<double> ok) =>
        NumField(
          key: ValueKey('$cle|$label'),
          label: label,
          suffixe: suffixe,
          largeur: 104,
          value: double.parse(v.toStringAsFixed(1)),
          onChanged: (x) {
            if (x != null) ok(x);
          },
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: _rubrique(context, 'Position')),
        if (seul)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _puces<bool>(
              options: const [(true, 'origine c0'), (false, 'centre')],
              choisi: (v) => v == c.repereOrigine,
              onChoix: (v) {
                if (v != c.repereOrigine) c.basculerRepere();
              },
            ),
          ),
      ]),
      Row(children: [
        champ('X', pos.x, 'mm', (x) => c.placerSelection(x: x)),
        const Spacer(),
        _Pas('−10', () => c.decalerSelection(-10, 0)),
        _Pas('−1', () => c.decalerSelection(-1, 0)),
        _Pas('+1', () => c.decalerSelection(1, 0)),
        _Pas('+10', () => c.decalerSelection(10, 0)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        champ('Y', pos.y, 'mm', (y) => c.placerSelection(y: y)),
        const Spacer(),
        _Pas('−10', () => c.decalerSelection(0, -10)),
        _Pas('−1', () => c.decalerSelection(0, -1)),
        _Pas('+1', () => c.decalerSelection(0, 1)),
        _Pas('+10', () => c.decalerSelection(0, 10)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        champ('Angle', pos.angle, '°', (a) => c.placerSelection(angle: a)),
        const Spacer(),
        _Pas('−15', () => c.tournerSelection(-15)),
        _Pas('−1', () => c.tournerSelection(-1)),
        _Pas('+1', () => c.tournerSelection(1)),
        _Pas('+15', () => c.tournerSelection(15)),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          pos.centre
              ? 'Repère : centre du ${seul ? 'rail' : 'groupe'} · angle de ${c.railAncre?.id}'
              : 'Repère : extrémité c0 du rail',
          style: TextStyle(fontSize: 11, color: p.texteFaible),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        TextButton.icon(
          onPressed: () => dialogueAllerA(context, c),
          icon: const IconeFine(Ic.cible, taille: 16),
          label: const Text('Aller à…'),
        ),
        const Spacer(),
        Text('Aimantation', style: TextStyle(fontSize: 12.5, color: p.texteDoux)),
        Transform.scale(
          scale: 0.8,
          child: Switch(value: c.snapActif, onChanged: (_) => c.basculerAimantation()),
        ),
      ]),
    ]);
  }
}

// ------------------------------------------------------------ rail seul

class _Rail extends StatelessWidget {
  const _Rail({super.key, required this.c, required this.r});
  final EditorController c;
  final RailInstance r;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final d = c.def(r.defId);
    final ids = [r.id];
    final etat = etatEffectif(r, d);
    final petit = TextStyle(fontSize: 12, color: p.texteDoux);
    final altSurchargee = r.altitudes.isNotEmpty;
    final cleAlt = '${r.id}|${r.altitudes.entries.map((e) => '${e.key}:${e.value}').join(',')}|${r.niveau}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(d.nom, style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 2),
      Text([d.marque, if (d.gamme != null) d.gamme!, if (d.reference != null) 'réf. ${d.reference}', d.description]
          .join(' · '), style: petit),
      if (d.aVerifier)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            IconeFine(Ic.attention, taille: 14, couleur: p.attention),
            const SizedBox(width: 6),
            Expanded(
                child: Text('Cotes à vérifier${d.note != null ? ' — ${d.note}' : ''}',
                    style: TextStyle(fontSize: 12, color: p.attention))),
          ]),
        ),
      if (d.capteur != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Capteur : ${d.capteur}', style: petit),
        ),
      _Position(c: c),
      _rubrique(context, 'Voie'),
      _ligne(
        context,
        'Niveau',
        _liste<int>(context,
            valeur: c.niveauDe(r.niveau).id,
            options: [
              for (final n in c.layout.niveaux)
                (n.id, '${n.nom} (${n.altitude.toStringAsFixed(0)} mm)'),
            ],
            onChanged: (v) {
              if (v != null) c.modifierRails(ids, (x) => x.niveau = v);
            }),
      ),
      const SizedBox(height: 8),
      Row(children: [
        NumField(
          key: ValueKey('alt|$cleAlt'),
          label: 'Altitude c0',
          suffixe: 'mm',
          nullable: true,
          indice: 'niveau',
          largeur: 132,
          value: altSurchargee ? c.altitudeRef(r) : null,
          onChanged: (v) => c.definirAltitudeRef(r.id, v),
        ),
        const SizedBox(width: 8),
        if (d.connecteurs.length >= 2 && !d.estPlaque)
          NumField(
            key: ValueKey('pente|$cleAlt'),
            label: 'Pente',
            suffixe: '%',
            decimales: 2,
            largeur: 104,
            value: double.parse(c.penteRail(r).toStringAsFixed(2)),
            onChanged: (v) {
              if (v != null) c.definirPente(r.id, v);
            },
          ),
      ]),
      _Depliable(
        titre: 'Altitude par extrémité',
        enfants: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final cn in d.connecteurs)
              NumField(
                key: ValueKey('c${cn.id}|$cleAlt'),
                label: 'c${cn.id}',
                suffixe: 'mm',
                nullable: true,
                indice: 'niveau',
                largeur: 92,
                value: r.altitudes[cn.id],
                onChanged: (v) => c.modifierRails(ids, (x) {
                  if (v == null) {
                    x.altitudes.remove(cn.id);
                  } else {
                    x.altitudes[cn.id] = v;
                  }
                }),
              ),
          ]),
          const SizedBox(height: 6),
          for (var pi = 0; pi < d.chemins.length; pi++)
            Builder(builder: (context) {
              final ch = d.chemins[pi];
              final len = ch.geom.length;
              final z0 = altitudeConnecteur(c.layout, r, ch.de);
              final z1 = ch.vers >= 0 ? altitudeConnecteur(c.layout, r, ch.vers) : z0;
              final pente = len > 0 ? (z1 - z0) / len * 100 : 0;
              return Text(
                  'Chemin $pi : ${len.toStringAsFixed(1)} mm, pente ${pente.toStringAsFixed(2)} %',
                  style: petit);
            }),
        ],
      ),
      _ligne(
        context,
        'Ouvrage',
        _puces<String>(
            options: _ouvrages,
            choisi: (o) => r.ouvrage == o,
            onChoix: (o) => c.modifierRails(ids, (x) => x.ouvrage = o)),
      ),
      if (d.estPlaque) ...[
        _rubrique(context, 'Plaque tournante'),
        Row(children: [
          _BoutonIcone(Ic.tournerG, 'Cran précédent', () => c.tournerPlaque(r.id, -1)),
          Expanded(
            child: Text(
              d.nomsEtats.isEmpty ? '—' : d.nomsEtats[etat],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          _BoutonIcone(Ic.tournerD, 'Cran suivant', () => c.tournerPlaque(r.id, 1)),
        ]),
        const SizedBox(height: 4),
        _puces<int>(
          options: [for (var e = 0; e < d.etats.length; e++) (e, '$e')],
          choisi: (e) => e == etat,
          onChoix: (e) => c.modifierRails(ids, (x) => x.etat = e),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Seule la voie alignée sur le pont est alimentée.', style: petit),
        ),
      ],
      if (d.estAiguillage) ...[
        _rubrique(context, 'Aiguillage'),
        _ligne(
          context,
          'Position',
          _puces<int>(
            options: [for (var e = 0; e < d.etats.length; e++) (e, d.nomsEtats[e])],
            choisi: (e) => e == etat,
            onChoix: (e) => c.modifierRails(ids, (x) => x.etat = e),
          ),
        ),
        _ligne(
          context,
          'Cœur',
          _liste<String>(context,
              valeur: r.coeur,
              options: [
                (null, 'catalogue (${d.coeur})'),
                ('isolant', 'plastique (isolant)'),
                ('metal', 'métallique'),
              ],
              onChanged: (v) => c.modifierRails(ids, (x) => x.coeur = v)),
        ),
        _ligne(
          context,
          'Moteur',
          _liste<String>(context,
              valeur: r.commande?.type ?? 'aucune',
              options: const [
                ('aucune', 'aucun (manuel)'),
                ('solenoide', 'électrique (solénoïde)'),
                ('servo', 'servo'),
              ],
              onChanged: (v) => c.modifierRails(ids, (x) {
                    x.commande ??= Commande();
                    x.commande!.type = v ?? 'aucune';
                  })),
        ),
        if ((r.commande?.type ?? 'aucune') != 'aucune') ...[
          _ligne(
            context,
            'Interface',
            _interface(context, c, r.commande?.interfaceId,
                (v) => c.modifierRails(ids, (x) => x.commande!.interfaceId = v)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NumField(
              label: 'Sortie',
              entier: true,
              nullable: true,
              value: r.commande?.sortie?.toDouble(),
              onChanged: (v) => c.modifierRails(ids, (x) => x.commande!.sortie = v?.round()),
            ),
          ),
        ],
      ],
      _rubrique(context, 'Notes'),
      _Notes(
        key: ValueKey('notes|${r.id}'),
        texte: r.notes,
        onValider: (t) {
          if (t != r.notes) c.modifierRails(ids, (x) => x.notes = t);
        },
      ),
      const SizedBox(height: 10),
      Row(children: [
        _BoutonIcone(Ic.retourner, 'Retourner (changer l\'extrémité accrochée)',
            () => c.retournerRail(r.id)),
        _BoutonIcone(Ic.regle, 'Raccorder les altitudes aux voisins (rampe)',
            () => c.raccorderAltitudes()),
        _BoutonIcone(Ic.dupliquer, 'Dupliquer (Ctrl+D)', c.dupliquerSelection),
        const Spacer(),
        _BoutonIcone(Ic.poubelle, 'Supprimer (Suppr)', c.supprimer, couleur: p.danger),
      ]),
    ]);
  }
}

class _Depliable extends StatefulWidget {
  const _Depliable({required this.titre, required this.enfants});
  final String titre;
  final List<Widget> enfants;

  @override
  State<_Depliable> createState() => _DepliableState();
}

class _DepliableState extends State<_Depliable> {
  bool _ouvert = false;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: () => setState(() => _ouvert = !_ouvert),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            IconeFine(_ouvert ? Ic.chevronBas : Ic.chevronD, taille: 14, couleur: p.texteFaible),
            const SizedBox(width: 4),
            Text(widget.titre, style: TextStyle(fontSize: 12.5, color: p.texteDoux)),
          ]),
        ),
      ),
      if (_ouvert) ...widget.enfants,
    ]);
  }
}

class _Notes extends StatefulWidget {
  const _Notes({super.key, required this.texte, required this.onValider});
  final String texte;
  final ValueChanged<String> onValider;

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  late final TextEditingController _ctl = TextEditingController(text: widget.texte);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) widget.onValider(_ctl.text);
    });
  }

  @override
  void didUpdateWidget(_Notes old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.texte != _ctl.text) _ctl.text = widget.texte;
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _ctl,
        focusNode: _focus,
        minLines: 2,
        maxLines: 5,
        style: const TextStyle(fontSize: 13),
        decoration: decoChamp(context, indice: 'Remarques sur ce rail…'),
        onTapOutside: (_) => _focus.unfocus(),
      );
}

// ------------------------------------------------------------ groupe

class _Groupe extends StatelessWidget {
  const _Groupe({required this.c});
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final ids = c.selection.toList();
    final rails = [for (final id in ids) c.rail(id)].whereType<RailInstance>().toList();
    final ouvrages = rails.map((r) => r.ouvrage).toSet();
    final niveaux = rails.map((r) => r.niveau).toSet();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        c.multiSelection
            ? 'Toucher un rail l\'ajoute ou le retire. Glisser la sélection la déplace ; deux doigts ou la poignée la font tourner autour de son centre.'
            : 'Maj/Ctrl + clic ou appui long : ajouter / retirer un rail.',
        style: TextStyle(fontSize: 12, color: p.texteDoux),
      ),
      _Position(c: c),
      _rubrique(context, 'Tous les rails'),
      _ligne(
        context,
        'Niveau',
        _liste<int>(context,
            valeur: niveaux.length == 1 ? niveaux.first : null,
            indice: 'plusieurs',
            options: [for (final n in c.layout.niveaux) (n.id, n.nom)],
            onChanged: (v) {
              if (v != null) c.modifierRails(ids, (x) => x.niveau = v);
            }),
      ),
      _ligne(
        context,
        'Ouvrage',
        _puces<String>(
            options: _ouvrages,
            choisi: (o) => ouvrages.length == 1 && ouvrages.first == o,
            onChoix: (o) => c.modifierRails(ids, (x) => x.ouvrage = o)),
      ),
      const SizedBox(height: 10),
      Row(children: [
        _BoutonIcone(Ic.retourner, 'Demi-tour (180°)', () => c.tournerSelection(180)),
        _BoutonIcone(Ic.regle, 'Raccorder les altitudes aux voisins (rampe)',
            () => c.raccorderAltitudes()),
        _BoutonIcone(Ic.dupliquer, 'Dupliquer (Ctrl+D)', c.dupliquerSelection),
        const Spacer(),
        _BoutonIcone(Ic.poubelle, 'Supprimer (Suppr)', c.supprimer, couleur: p.danger),
      ]),
      if (c.multiSelection)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
              onPressed: c.quitterMultiSelection,
              child: const Text('Terminer la multi-sélection')),
        ),
    ]);
  }
}

// ------------------------------------------------------------ marqueurs

/// V4.6 : feu, gare ou détecteur posé.
class _Auto extends StatelessWidget {
  const _Auto({super.key, required this.c, required this.m});
  final EditorController c;
  final Object m;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final feu = m is Feu ? m as Feu : null;
    final gare = m is Gare ? m as Gare : null;
    final point = m is PointDetecteur ? m as PointDetecteur : null;
    final nom = feu?.nom ?? gare?.nom ?? point!.nom;
    final id = feu?.id ?? gare?.id ?? point!.id;
    final e = feu?.pos ?? gare?.pos ?? point!.pos;
    void renommer(String v) => c.noter(() {
          if (feu != null) feu.nom = v;
          if (gare != null) gare.nom = v;
          if (point != null) point.nom = v;
        });
    final sid = c.sectionDe(e);
    final dets = c.detecteursDisponibles();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextFormField(
        key: ValueKey('auto-nom-$id'),
        initialValue: nom,
        decoration: const InputDecoration(labelText: 'Nom', isDense: true),
        onChanged: renommer,
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
            'Sur ${e.rail}${e.surJonction ? ' (jonction)' : ''} · '
            '${sid == null ? 'hors section alimentée' : 'section ${c.section(sid)?.nom ?? sid}'}',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ),
      if (feu != null) ...[
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('À gauche de la voie', style: TextStyle(fontSize: 13)),
          value: feu.aGauche,
          onChanged: (v) => c.modifierAutomatisme(() => feu.aGauche = v),
        ),
        FilledButton.tonal(
          key: const ValueKey('feu-conditions'),
          onPressed: () => editerFeu(context, c, feu: feu),
          child: const Text('Conditions (détecteurs, aiguillages…)'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Câblage : bouton « Auto » du câblage (broches de la carte ou extension 74HC595).',
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
        ),
      ],
      if (gare != null) ...[
        _ligne(
          context,
          'Arrêt auto',
          DropdownButton<String?>(
            key: const ValueKey('gare-detecteur'),
            value: dets.any((d) => d.$1 == gare.detecteur) ? gare.detecteur : null,
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('à la main')),
              for (final d in dets) DropdownMenuItem<String?>(value: d.$1, child: Text(d.$2)),
            ],
            onChanged: (v) => c.modifierAutomatisme(() => gare.detecteur = v),
          ),
        ),
        Text('Un seul train par section : l\'arrêt coupe toute la section (Pilotage → Gares).',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ],
      if (point != null) ...[
        _ligne(
          context,
          'Capteur',
          DropdownButton<bool>(
            key: const ValueKey('detecteur-capteur'),
            value: point.hall,
            items: const [
              DropdownMenuItem(value: false, child: Text('ILS / contact')),
              DropdownMenuItem(value: true, child: Text('Hall KY-035')),
            ],
            onChanged: (v) => c.choisirCapteur(point, v ?? false),
          ),
        ),
        Text(
            point.hall
                ? 'S sur une entrée analogique, + au 5 V (3V3 sur ESP32), − à la masse '
                    '(bouton « Auto » du câblage). Aucun aimant sur le capteur au démarrage de la carte.'
                : 'Câblé comme un bouton poussoir : une borne sur une E/S de la carte, l\'autre à la masse '
                    '(bouton « Auto » du câblage).',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ],
      const SizedBox(height: 6),
      TextButton(
        onPressed: () => c.retirerAutomatisme(id),
        child: Text('Supprimer', style: TextStyle(color: p.danger)),
      ),
    ]);
  }
}

/// V5.4 : réglages d'un passage à niveau.
class _Passage extends StatelessWidget {
  const _Passage({super.key, required this.c, required this.x});
  final EditorController c;
  final PassageNiveau x;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final dets = c.detecteursDisponibles();
    Widget cote(String titre, Set<String> choix, Set<String> autre, String cle) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _rubrique(context, titre),
          Wrap(spacing: 6, children: [
            for (final d in dets)
              FilterChip(
                  key: ValueKey('pn-$cle-${d.$1}'),
                  label: Text(d.$2),
                  selected: choix.contains(d.$1),
                  onSelected: (v) => c.modifierAutomatisme(() {
                        if (v) {
                          choix.add(d.$1);
                          autre.remove(d.$1);
                        } else {
                          choix.remove(d.$1);
                        }
                      })),
          ]),
        ]);
    Widget nombre(String label, int v, int max, String unite, void Function(int) ok) => TextFormField(
          key: ValueKey('pn-${x.id}-$label'),
          initialValue: '$v',
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, suffixText: unite, isDense: true),
          onChanged: (s) {
            final n = int.tryParse(s.trim());
            if (n != null && n >= 0 && n <= max) c.noter(() => ok(n));
          },
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextFormField(
        key: ValueKey('auto-nom-${x.id}'),
        initialValue: x.nom,
        decoration: const InputDecoration(labelText: 'Nom', isDense: true),
        onChanged: (v) => c.noter(() => x.nom = v),
      ),
      if (dets.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Poser d\'abord un détecteur de chaque côté du passage.',
              style: TextStyle(fontSize: 12, color: p.danger)),
        ),
      cote('Détecteurs côté A', x.coteA, x.coteB, 'a'),
      cote('Détecteurs côté B', x.coteB, x.coteA, 'b'),
      nombre('Réouverture après la sortie', x.delai, 600, 's', (n) => x.delai = n),
      nombre('Réouverture de secours (0 = jamais)', x.delaiMax, 3600, 's', (n) => x.delaiMax = n),
      nombre('Angle barrière levée', x.angleOuvert, 180, '°', (n) => x.angleOuvert = n),
      nombre('Angle barrière baissée', x.angleFerme, 180, '°', (n) => x.angleFerme = n),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('Câblage : bouton « Auto ». Angles : téléverser à nouveau le croquis après changement.',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ),
      TextButton(
        onPressed: () => c.retirerAutomatisme(x.id),
        child: Text('Supprimer', style: TextStyle(color: p.danger)),
      ),
    ]);
  }
}

class _Coupure extends StatelessWidget {
  const _Coupure({super.key, required this.c, required this.cp});
  final EditorController c;
  final Coupure cp;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final e = cp.pos;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          e.surJonction
              ? 'À la jonction ${e.rail}.c${e.connecteur}'
              : 'Sur ${e.rail}, chemin ${e.chemin}, à ${e.t?.toStringAsFixed(1)} mm',
          style: const TextStyle(fontSize: 13)),
      _ligne(
        context,
        'Type',
        _puces<String>(
            options: const [('double', 'double'), ('simple', 'simple')],
            choisi: (t) => cp.type == t,
            onChoix: (t) => c.modifierCoupure(cp, (x) => x.type = t)),
      ),
      if (cp.type == 'simple') ...[
        _ligne(
          context,
          'File coupée',
          _puces<String>(
              options: const [('gauche', 'gauche'), ('droite', 'droite')],
              choisi: (t) => cp.file == t,
              onChoix: (t) => c.modifierCoupure(cp, (x) => x.file = t)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              switch (c.courant.coupuresSimples[cp.id]?.continuePlus) {
                true => 'La file commune (qui continue) est le + (rouge).',
                false => 'La file commune (qui continue) est le − (bleu).',
                null => 'File commune : aucune alimentation ne la touche.',
              },
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
        ),
      ],
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Glisser le marqueur (mode Coupure) pour le déplacer.',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: _BoutonIcone(Ic.poubelle, 'Supprimer', c.supprimer, couleur: p.danger),
      ),
    ]);
  }
}

class _Alim extends StatelessWidget {
  const _Alim({super.key, required this.c, required this.al});
  final EditorController c;
  final Alimentation al;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final sid = c.topo.sectionParAlim[al.id];
    final s = sid == null ? null : c.section(sid);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
              color: c.couleurSection(sid), borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 8),
        Text(s == null ? 'hors section' : 'Section ${s.nom} (${s.rails.length} rails)',
            style: const TextStyle(fontSize: 13)),
      ]),
      _ligne(
        context,
        'Interface',
        _interface(context, c, al.interfaceId,
            (v) => c.modifierAlimentation(al, (x) => x.interfaceId = v)),
      ),
      _ligne(
        context,
        'Polarité',
        _puces<String>(
            options: const [('g', 'gauche +'), ('d', 'droite +')],
            choisi: (t) => al.polarite == t,
            onChoix: (t) => c.modifierAlimentation(al, (x) => x.polarite = t)),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text('Rail + en rouge, rail − en bleu (vu dans le sens du chemin).',
            style: TextStyle(fontSize: 12, color: p.texteDoux)),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: NumField(
          label: 'Sortie / canal',
          entier: true,
          nullable: true,
          value: al.sortie?.toDouble(),
          onChanged: (v) => c.modifierAlimentation(al, (x) => x.sortie = v?.round()),
        ),
      ),
      if (c.layout.interfaces.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Créer une interface : menu ⋮ › Interfaces Arduino.',
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: _BoutonIcone(Ic.poubelle, 'Supprimer', c.supprimer, couleur: p.danger),
      ),
    ]);
  }
}
