// V5.7 : tutoriel « Prise en main » — pas à pas, pour conduire le circuit
// (proches, amis). Boîte de dialogue plein cadre, une étape par page.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/icones.dart';
import '../theme/theme.dart';
import 'contenu_tutoriel.dart';
import 'tutoriel_widgets.dart';

Future<void> ouvrirTutorielBase(BuildContext context) =>
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const TutorielBase());

class TutorielBase extends StatefulWidget {
  const TutorielBase({super.key, this.etapes = kEtapesBase});
  final List<EtapeBase> etapes;

  @override
  State<TutorielBase> createState() => _TutorielBaseState();
}

class _TutorielBaseState extends State<TutorielBase> {
  int _i = 0;

  List<EtapeBase> get _e => widget.etapes;
  bool get _derniere => _i >= _e.length - 1;

  void _aller(int i) => setState(() => _i = i.clamp(0, _e.length - 1));
  void _suivant() => _derniere ? Navigator.of(context).pop() : _aller(_i + 1);
  void _precedent() => _aller(_i - 1);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final mq = MediaQuery.sizeOf(context);
    final etroit = mq.width < 620;
    final e = _e[_i];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): _suivant,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (_i > 0) _precedent();
        },
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          key: const ValueKey('tuto-base'),
          backgroundColor: p.surface,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.bordureForte)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 780, maxHeight: mq.height * 0.92),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _entete(p),
              Flexible(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: KeyedSubtree(
                    key: ValueKey('etape-$_i'),
                    child: etroit ? _pageEtroite(p, e) : _pageLarge(p, e),
                  ),
                ),
              ),
              Divider(height: 1, color: p.bordure),
              _pied(p),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _entete(Pal p) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 6, 0),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: Text('Prise en main · étape ${_i + 1} sur ${_e.length}',
                  style: TextStyle(fontSize: 12.5, letterSpacing: 0.3, color: p.texteDoux)),
            ),
            IconButton(
              key: const ValueKey('tuto-fermer'),
              tooltip: 'Quitter le tutoriel',
              onPressed: () => Navigator.of(context).pop(),
              icon: const IconeFine(Ic.fermer),
            ),
          ]),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: (_i + 1) / _e.length,
              minHeight: 3,
              backgroundColor: p.bordure,
              color: p.accent,
            ),
          ),
          const SizedBox(height: 4),
        ]),
      );

  /// Tablette en paysage : repères à gauche, explications à droite.
  Widget _pageLarge(Pal p, EtapeBase e) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 230,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 8, 12),
            child: SingleChildScrollView(child: _repere(p, e)),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 18, 24, 12),
            child: _texte(p, e),
          ),
        ),
      ]);

  Widget _pageEtroite(Pal p, EtapeBase e) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _repere(p, e),
          const SizedBox(height: 14),
          _texte(p, e),
        ]),
      );

  Widget _repere(Pal p, EtapeBase e) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 84,
          height: 84,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: p.accentDoux, shape: BoxShape.circle, border: Border.all(color: p.accent)),
          child: IconeFine(e.icone, taille: 40, couleur: p.accent, epaisseur: 1.6),
        ),
        if (e.boutons.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('À REPÉRER',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: p.texteFaible)),
          const SizedBox(height: 8),
          for (final (icone, nom) in e.boutons)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: PastilleBouton(icone, nom)),
        ],
      ]);

  Widget _texte(Pal p, EtapeBase e) {
    final style = TextStyle(fontSize: 14.5, height: 1.45, color: p.texte);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(e.titre, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 24, height: 1.2, color: p.texte)),
      const SizedBox(height: 10),
      texteRiche(e.texte, style),
      const SizedBox(height: 12),
      if (e.points.isNotEmpty) construireBloc(context, etapes(e.points), taille: 14.5),
      if (e.astuce != null) construireBloc(context, astuce(e.astuce!), taille: 14),
    ]);
  }

  Widget _pied(Pal p) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
        child: Row(children: [
          TextButton(
            key: const ValueKey('tuto-precedent'),
            onPressed: _i == 0 ? null : _precedent,
            child: const Text('Précédent'),
          ),
          Expanded(
            child: Center(
              child: Wrap(spacing: 6, children: [
                for (var k = 0; k < _e.length; k++)
                  GestureDetector(
                    onTap: () => _aller(k),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: k == _i ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: k == _i ? p.accent : (k < _i ? p.accent.withAlpha(0x80) : p.bordureForte),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          FilledButton(
            key: const ValueKey('tuto-suivant'),
            onPressed: _suivant,
            child: Text(_derniere ? 'Terminer' : 'Suivant'),
          ),
        ]),
      );
}
