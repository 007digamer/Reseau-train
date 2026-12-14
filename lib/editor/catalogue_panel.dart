import 'package:flutter/material.dart';

import '../model/track_def.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'editor_controller.dart';
import 'layout_painter.dart';

const kOrdreCategories = [
  'droit',
  'courbe',
  'aiguillage',
  'croisement',
  'detection',
  'alimentation',
  'coupure',
  'butoir',
  'plaque_tournante',
  'autre',
];

const kLibellesCategories = {
  'droit': 'Droits',
  'courbe': 'Courbes',
  'aiguillage': 'Aiguillages',
  'croisement': 'Croisements',
  'detection': 'Détection / contact',
  'alimentation': 'Alimentation',
  'coupure': 'Coupure',
  'butoir': 'Butoirs',
  'plaque_tournante': 'Plaques tournantes',
  'autre': 'Autres',
};

int rangCategorie(String c) {
  final k = kOrdreCategories.indexOf(c);
  return k < 0 ? 99 : k;
}

/// Pastille discrète (« à vérifier », « modifié », « perso »).
class Pastille extends StatelessWidget {
  const Pastille(this.texte, {super.key, this.couleur});
  final String texte;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final c = couleur ?? p.texteFaible;
    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.withAlpha(0x80)),
      ),
      child: Text(texte, style: TextStyle(fontSize: 10, color: c)),
    );
  }
}

/// Panneau latéral : catalogue (défaut + modifications utilisateur) et
/// pièces perso. Toucher = ajouter (accroché au rail sélectionné s'il a une
/// extrémité libre), glisser vers le plan = déposer.
class CataloguePanel extends StatefulWidget {
  const CataloguePanel({super.key, required this.c, required this.onEditeur, this.onFermer});
  final EditorController c;
  final VoidCallback onEditeur;
  final VoidCallback? onFermer;

  @override
  State<CataloguePanel> createState() => _CataloguePanelState();
}

class _CataloguePanelState extends State<CataloguePanel> {
  String _marque = 'Tous';
  String _recherche = '';
  String _voie = 'Tous'; // V5.3 : Tous | HO | HOe

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = Pal.of(context);
    final perso = c.piecesPerso();
    bool voieOk(TrackDef d) => _voie == 'Tous' || d.ecartement == _voie;
    final marques = <String>{
      for (final d in c.catalogue.rails)
        if (!d.custom && voieOk(d)) d.marque
    }.toList()
      ..sort();
    if (!['Tous', ...marques, 'Perso'].contains(_marque)) _marque = 'Tous';
    final List<TrackDef> base;
    if (_marque == 'Perso') {
      base = perso;
    } else if (_marque == 'Tous') {
      base = [...c.catalogue.rails.where((d) => !d.custom), ...perso];
    } else {
      base = c.catalogue.rails.where((d) => d.marque == _marque && !d.custom).toList();
    }
    final q = _recherche.trim().toLowerCase();
    final filtrees = base.where(voieOk).toList();
    final pieces = q.isEmpty
        ? filtrees
        : filtrees
            .where((d) => '${d.nom} ${d.reference ?? ''} ${d.gamme ?? ''} ${d.id}'
                .toLowerCase()
                .contains(q))
            .toList();
    final groupes = <String, List<TrackDef>>{};
    for (final d in pieces) {
      groupes.putIfAbsent(d.categorie, () => []).add(d);
    }
    final cats = groupes.keys.toList()
      ..sort((a, b) => rangCategorie(a).compareTo(rangCategorie(b)));
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(left: BorderSide(color: p.bordure)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 4),
            child: Row(children: [
              Expanded(
                child: Text('Catalogue',
                    style: theme.textTheme.titleMedium?.copyWith(fontFamily: kPoliceTitres)),
              ),
              IconButton(
                tooltip: 'Éditeur du catalogue',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onEditeur,
                icon: const IconeFine(Ic.crayon, taille: 17),
              ),
              if (widget.onFermer != null)
                IconButton(
                  tooltip: 'Fermer',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onFermer,
                  icon: const IconeFine(Ic.fermer, taille: 17),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: TextField(
              style: const TextStyle(fontSize: 13),
              decoration: decoChamp(context, indice: 'Rechercher (nom, référence)…').copyWith(
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(9),
                  child: IconeFine(Ic.recherche, taille: 15, couleur: p.texteFaible),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 30),
              ),
              onChanged: (v) => setState(() => _recherche = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: SegmentedButton<String>(
              key: const ValueKey('filtre-ecartement'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: 'Tous', label: Text('Tous')),
                ButtonSegment(value: 'HO', label: Text('HO')),
                ButtonSegment(value: 'HOe', label: Text('HOe')),
              ],
              selected: {_voie},
              onSelectionChanged: (v) => setState(() => _voie = v.first),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final m in ['Tous', ...marques, 'Perso'])
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      label: Text(m),
                      selected: _marque == m,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _marque = m),
                    ),
                  ),
              ],
            ),
          ),
          if (c.catalogue.erreurs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('${c.catalogue.erreurs.length} entrée(s) ignorée(s) — voir l\'éditeur',
                  style: TextStyle(color: p.attention, fontSize: 12)),
            ),
          const SizedBox(height: 4),
          Divider(height: 1, color: p.bordure),
          Expanded(
            child: pieces.isEmpty
                ? Center(
                    child: Text('Aucune pièce', style: TextStyle(color: p.texteFaible)))
                : ListView(
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      for (final cat in cats) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Text((kLibellesCategories[cat] ?? cat).toUpperCase(),
                              style: TextStyle(
                                  fontSize: 10.5,
                                  letterSpacing: 0.8,
                                  fontWeight: FontWeight.w600,
                                  color: p.texteFaible)),
                        ),
                        for (final d in groupes[cat]!) _Piece(d: d, c: c),
                      ],
                    ],
                  ),
          ),
          Divider(height: 1, color: p.bordure),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              'Toucher : ajouter (accroché au rail sélectionné). Glisser vers le plan : déposer.',
              style: TextStyle(fontSize: 11.5, color: p.texteFaible),
            ),
          ),
        ],
      ),
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({required this.d, required this.c});
  final TrackDef d;
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final cat = c.catalogue;
    final apercu = SizedBox(
        width: 48, height: 36, child: CustomPaint(painter: PiecePreview(d, p)));
    final sous = [
      d.marque,
      if (d.reference != null) d.reference!,
      if (d.gamme != null) d.gamme!,
      d.description,
    ].join(' · ');
    return Draggable<TrackDef>(
      data: d,
      affinity: Axis.horizontal,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.85,
          child: SizedBox(
              width: 90, height: 70, child: CustomPaint(painter: PiecePreview(d, p))),
        ),
      ),
      child: InkWell(
        onTap: () => c.ajouterPiece(d),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(children: [
            apercu,
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text(d.nom,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.texte)),
                  ),
                  if (cat.estModifie(d.id)) const Pastille('modifié'),
                  if (d.custom || cat.estPerso(d.id)) const Pastille('perso'),
                ]),
                const SizedBox(height: 1),
                Text(sous,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.texteDoux)),
              ]),
            ),
            if (d.aVerifier)
              Tooltip(
                message: d.note == null ? 'Cotes à vérifier' : 'À vérifier : ${d.note}',
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: IconeFine(Ic.regle, taille: 15, couleur: p.attention),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
