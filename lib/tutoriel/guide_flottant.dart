// V5.7 : « Guide complet » — fenêtre flottante à arborescence (comme la fenêtre
// de débogage) : déplaçable par son en-tête, redimensionnable par le coin,
// réductible en pastille. Elle reste au-dessus de tous les écrans, pour lire un
// chapitre tout en essayant la fonction décrite.
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../theme/icones.dart';
import '../theme/theme.dart';
import 'contenu_tutoriel.dart';
import 'tutoriel_widgets.dart';
import 'visite.dart';
import 'visites_contenu.dart';

/// Fenêtre du guide affichée.
final ValueNotifier<bool> guideVisible = ValueNotifier(false);

/// Chapitre affiché (identifiant dans [kGuide]).
final ValueNotifier<String> guideChapitre = ValueNotifier('demarrer');

/// Ouvre le guide, éventuellement directement sur un chapitre.
void ouvrirGuide([String? chapitre]) {
  if (chapitre != null && trouverChapitre(kGuide, chapitre) != null) {
    guideChapitre.value = chapitre;
  }
  guideVisible.value = true;
}

/// Couche à ajouter dans `MaterialApp.builder` (voir `coucheDebug`).
Widget coucheGuide() => ValueListenableBuilder<bool>(
      valueListenable: guideVisible,
      // Pendant une visite guidée, la fenêtre est masquée (état conservé) : elle
      // ne doit pas cacher l'élément éclairé ; elle revient à la fin.
      builder: (context, visible, _) => !visible
          ? const SizedBox.shrink()
          : ValueListenableBuilder<Visite?>(
              valueListenable: visiteActive,
              builder: (context, v, _) => Offstage(offstage: v != null, child: const GuideFlottant()),
            ),
    );

class GuideFlottant extends StatefulWidget {
  const GuideFlottant({super.key});
  @override
  State<GuideFlottant> createState() => _GuideFlottantState();
}

class _GuideFlottantState extends State<GuideFlottant> {
  // Conservés d'une ouverture à l'autre.
  static Offset? _position;
  static Size _taille = const Size(700, 440);
  bool _reduite = false;

  // Les infobulles exigent un Overlay.
  late final OverlayEntry _entree = OverlayEntry(builder: _contenu);

  void _maj(VoidCallback f) {
    f();
    _entree.markNeedsBuild();
  }

  Widget _contenu(BuildContext context) {
    final p = Pal.of(context);
    final mq = MediaQuery.of(context);
    final ecran = Size(mq.size.width, mq.size.height - mq.viewInsets.bottom);
    final l = _taille.width.clamp(320.0, (ecran.width - 8).clamp(320.0, double.infinity));
    final h = _taille.height.clamp(240.0, (ecran.height - 8).clamp(240.0, double.infinity));
    final largeur = _reduite ? 130.0 : l;
    final hauteur = _reduite ? 44.0 : h;
    final voulue = _position ?? Offset(40, ecran.height - h - 60);
    final x = voulue.dx.clamp(0.0, (ecran.width - largeur).clamp(0.0, double.infinity));
    final y = voulue.dy.clamp(0.0, (ecran.height - hauteur).clamp(0.0, double.infinity));
    void glisser(Offset d) => _maj(() => _position = (_position ?? Offset(x, y)) + d);
    return Stack(children: [
      Positioned(
        left: x,
        top: y,
        width: largeur,
        height: hauteur,
        child: _reduite
            ? GestureDetector(
                dragStartBehavior: DragStartBehavior.down,
                onPanUpdate: (d) => glisser(d.delta),
                child: FilledButton(
                    key: const ValueKey('guide-agrandir'),
                    onPressed: () => _maj(() => _reduite = false),
                    child: const Text('Guide')),
              )
            : Stack(children: [
                Positioned.fill(
                  child: GuideCorps(
                    largeur: l,
                    onGlisser: glisser,
                    onReduire: () => _maj(() => _reduite = true),
                    onFermer: () => guideVisible.value = false,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    key: const ValueKey('guide-redimensionner'),
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onPanUpdate: (d) => _maj(() {
                      _position ??= Offset(x, y);
                      _taille = Size(_taille.width + d.delta.dx, _taille.height + d.delta.dy);
                    }),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.south_east, size: 18, color: p.texteFaible),
                    ),
                  ),
                ),
              ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entree]);
}

/// Contenu de la fenêtre : en-tête, arborescence, chapitre, navigation.
class GuideCorps extends StatefulWidget {
  const GuideCorps({
    super.key,
    required this.largeur,
    this.onGlisser,
    this.onReduire,
    this.onFermer,
    this.racine,
  });

  /// Largeur de la fenêtre : en dessous de [kLargeurDeuxVolets], un seul volet à la fois.
  final double largeur;
  final ValueChanged<Offset>? onGlisser;
  final VoidCallback? onReduire;
  final VoidCallback? onFermer;
  final Chapitre? racine;

  static const double kLargeurDeuxVolets = 540;

  @override
  State<GuideCorps> createState() => _GuideCorpsState();
}

class _GuideCorpsState extends State<GuideCorps> {
  // Chapitres dépliés, conservés d'une ouverture à l'autre.
  static final Set<String> _ouverts = <String>{};

  /// Volet de l'arborescence affiché (fenêtre étroite seulement).
  bool _arbre = false;

  /// Nœud du chapitre affiché : l'arborescence défile jusqu'à lui.
  final GlobalKey _cleActif = GlobalKey();

  Chapitre get _racine => widget.racine ?? kGuide;
  bool get _etroit => widget.largeur < GuideCorps.kLargeurDeuxVolets;

  @override
  void initState() {
    super.initState();
    guideChapitre.addListener(_surChapitre);
    _deplierJusqua(guideChapitre.value);
    _montrerActif();
  }

  @override
  void dispose() {
    guideChapitre.removeListener(_surChapitre);
    super.dispose();
  }

  void _surChapitre() {
    _deplierJusqua(guideChapitre.value);
    if (mounted) setState(() {});
    _montrerActif();
  }

  /// Fait défiler l'arborescence pour que le chapitre affiché soit visible.
  void _montrerActif() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _cleActif.currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 180));
    });
  }

  void _deplierJusqua(String id) {
    _ouverts.addAll(ancetres(_racine, id));
    final c = trouverChapitre(_racine, id);
    if (c != null && !c.estFeuille) _ouverts.add(id);
  }

  void _choisir(Chapitre c) {
    guideChapitre.value = c.id;
    if (_etroit) setState(() => _arbre = false);
  }

  void _basculer(Chapitre c) => setState(() {
        if (!_ouverts.add(c.id)) _ouverts.remove(c.id);
      });

  Chapitre get _courant => trouverChapitre(_racine, guideChapitre.value) ?? _racine.enfants.first;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Material(
      key: const ValueKey('guide-fenetre'),
      color: p.surface.withAlpha(0xF8),
      elevation: 8,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(side: BorderSide(color: p.bordureForte), borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        _entete(p),
        Divider(height: 1, color: p.bordure),
        Expanded(
          child: _etroit
              ? (_arbre ? _voletArbre(p) : _voletPage(p))
              : Row(children: [
                  SizedBox(width: 230, child: _voletArbre(p)),
                  VerticalDivider(width: 1, color: p.bordure),
                  Expanded(child: _voletPage(p)),
                ]),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ en-tête

  Widget _entete(Pal p) => GestureDetector(
        key: const ValueKey('guide-entete'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanUpdate: widget.onGlisser == null ? null : (d) => widget.onGlisser!(d.delta),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(children: [
            IconeFine(Ic.livre, taille: 18, couleur: p.texteDoux),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Guide complet',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: kPoliceTitres, fontSize: 15, color: p.texte)),
            ),
            if (_etroit)
              IconButton(
                key: const ValueKey('guide-arbre'),
                tooltip: _arbre ? 'Retour au chapitre' : 'Arborescence des chapitres',
                onPressed: () {
                  setState(() => _arbre = !_arbre);
                  _montrerActif();
                },
                icon: IconeFine(_arbre ? Ic.retour : Ic.menu, couleur: _arbre ? p.accent : null),
              ),
            if (widget.onReduire != null)
              IconButton(
                  key: const ValueKey('guide-reduire'),
                  tooltip: 'Réduire',
                  onPressed: widget.onReduire,
                  icon: const Icon(Icons.minimize, size: 20)),
            if (widget.onFermer != null)
              IconButton(
                  key: const ValueKey('guide-fermer'),
                  tooltip: 'Fermer',
                  onPressed: widget.onFermer,
                  icon: const Icon(Icons.close, size: 20)),
          ]),
        ),
      );

  // ------------------------------------------------------------ arborescence

  Widget _voletArbre(Pal p) => ValueListenableBuilder<String>(
        valueListenable: guideChapitre,
        // Pas de ListView paresseux : tous les nœuds existent, pour que
        // `Scrollable.ensureVisible` retrouve le chapitre actif.
        builder: (context, courant, _) => SingleChildScrollView(
          key: const ValueKey('guide-arbre-liste'),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final c in _racine.enfants) ..._noeud(p, c, 0, courant)],
          ),
        ),
      );

  List<Widget> _noeud(Pal p, Chapitre c, int profondeur, String courant) {
    final actif = c.id == courant;
    final ouvert = _ouverts.contains(c.id);
    return [
      Material(
        key: actif ? _cleActif : null,
        color: actif ? p.accentDoux : Colors.transparent,
        child: InkWell(
          key: ValueKey('guide-noeud-${c.id}'),
          onTap: () {
            _choisir(c);
            if (!c.estFeuille && !_ouverts.contains(c.id)) setState(() => _ouverts.add(c.id));
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(6.0 + profondeur * 14, 0, 6, 0),
            child: Row(children: [
              // Zone de la flèche : déplie / replie sans changer de chapitre.
              GestureDetector(
                key: ValueKey('guide-fleche-${c.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: c.estFeuille ? null : () => _basculer(c),
                child: SizedBox(
                  width: 26,
                  height: 34,
                  child: c.estFeuille
                      ? Center(
                          child: Container(
                              width: 4, height: 4, decoration: BoxDecoration(color: p.texteFaible, shape: BoxShape.circle)))
                      : Center(child: IconeFine(ouvert ? Ic.chevronBas : Ic.chevronD, taille: 15, couleur: p.texteDoux)),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(c.titre,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: actif || profondeur == 0 ? FontWeight.w600 : FontWeight.w400,
                        color: actif ? p.accent : p.texte,
                      )),
                ),
              ),
            ]),
          ),
        ),
      ),
      if (ouvert) for (final e in c.enfants) ..._noeud(p, e, profondeur + 1, courant),
    ];
  }

  // ------------------------------------------------------------ chapitre

  Widget _voletPage(Pal p) => ValueListenableBuilder<String>(
        valueListenable: guideChapitre,
        builder: (context, id, _) {
          final c = _courant;
          final liste = aplatir(_racine);
          final i = liste.indexWhere((x) => x.id == c.id);
          final fil = [
            for (final a in ancetres(_racine, c.id)) trouverChapitre(_racine, a)?.titre ?? a,
          ];
          return Column(children: [
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey('guide-page-${c.id}'),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (fil.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(fil.join('  ›  '), style: TextStyle(fontSize: 11.5, color: p.texteFaible)),
                    ),
                  Text(c.titre,
                      key: const ValueKey('guide-titre'),
                      style: TextStyle(fontFamily: kPoliceTitres, fontSize: 21, height: 1.2, color: p.texte)),
                  const SizedBox(height: 12),
                  if (kVisitesChapitre.containsKey(c.id))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('guide-montrer'),
                          onPressed: () => lancerVisite(kVisitesChapitre[c.id]!()),
                          icon: const Icon(Icons.ads_click, size: 18),
                          label: const Text('Me montrer à l\'écran'),
                        ),
                      ),
                    ),
                  for (final b in c.blocs) construireBloc(context, b),
                  if (!c.estFeuille) ...[
                    Text('DANS CE CHAPITRE',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: p.texteFaible)),
                    const SizedBox(height: 4),
                    for (final e in c.enfants)
                      InkWell(
                        key: ValueKey('guide-sous-${e.id}'),
                        onTap: () => _choisir(e),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(children: [
                            IconeFine(Ic.chevronD, taille: 14, couleur: p.accent),
                            const SizedBox(width: 8),
                            Expanded(child: Text(e.titre, style: TextStyle(fontSize: 13.5, color: p.accent))),
                          ]),
                        ),
                      ),
                  ],
                ]),
              ),
            ),
            Divider(height: 1, color: p.bordure),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Row(children: [
                TextButton(
                  key: const ValueKey('guide-precedent'),
                  onPressed: i > 0 ? () => _choisir(liste[i - 1]) : null,
                  child: const Text('‹ Précédent'),
                ),
                Expanded(
                  child: Center(
                    child: Text('${i + 1} / ${liste.length}', style: TextStyle(fontSize: 11.5, color: p.texteFaible)),
                  ),
                ),
                TextButton(
                  key: const ValueKey('guide-suivant'),
                  onPressed: i >= 0 && i < liste.length - 1 ? () => _choisir(liste[i + 1]) : null,
                  child: const Text('Suivant ›'),
                ),
              ]),
            ),
          ]);
        },
      );
}
