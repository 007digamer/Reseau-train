// V5.7 : éléments d'affichage partagés par les deux tutoriels.
import 'package:flutter/material.dart';

import '../theme/icones.dart';
import '../theme/theme.dart';
import 'contenu_tutoriel.dart';

/// Texte dont les passages entre `**` sont en gras.
TextSpan spanRiche(String t, TextStyle base) {
  final morceaux = t.split('**');
  return TextSpan(style: base, children: [
    for (var i = 0; i < morceaux.length; i++)
      TextSpan(text: morceaux[i], style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
  ]);
}

Widget texteRiche(String t, TextStyle style) => Text.rich(spanRiche(t, style));

/// Pastille ronde « bouton à repérer » : icône + nom.
class PastilleBouton extends StatelessWidget {
  const PastilleBouton(this.icone, this.nom, {super.key});
  final Ic icone;
  final String nom;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.accentDoux,
          shape: BoxShape.circle,
          border: Border.all(color: p.accent),
        ),
        child: IconeFine(icone, taille: 18, couleur: p.accent),
      ),
      const SizedBox(width: 8),
      Flexible(child: Text(nom, style: TextStyle(fontSize: 13, color: p.texte))),
    ]);
  }
}

/// Rendu d'un bloc de contenu (paragraphe, puces, étapes, encadrés…).
Widget construireBloc(BuildContext context, Bloc b, {double taille = 13.5}) {
  final p = Pal.of(context);
  final style = TextStyle(fontSize: taille, height: 1.45, color: p.texte);
  switch (b.type) {
    case TypeBloc.paragraphe:
      return Padding(padding: const EdgeInsets.only(bottom: 10), child: texteRiche(b.texte, style));
    case TypeBloc.puces:
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final t in b.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: 9, left: 2),
                  child: Container(width: 5, height: 5, decoration: BoxDecoration(color: p.texteDoux, shape: BoxShape.circle)),
                ),
                Expanded(child: texteRiche(t, style)),
              ]),
            ),
        ]),
      );
    case TypeBloc.etapes:
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < b.items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(right: 9, top: 1),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.accentDoux, shape: BoxShape.circle, border: Border.all(color: p.accent)),
                  child: Text('${i + 1}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.accent)),
                ),
                Expanded(child: texteRiche(b.items[i], style)),
              ]),
            ),
        ]),
      );
    case TypeBloc.astuce:
      return _Encadre(
        couleur: p.accent,
        fond: p.accentDoux,
        icone: Ic.info,
        titre: 'Astuce',
        child: texteRiche(b.texte, style.copyWith(fontSize: taille - 0.5)),
      );
    case TypeBloc.attention:
      return _Encadre(
        couleur: p.attention,
        fond: p.attention.withAlpha(0x22),
        icone: Ic.attention,
        titre: 'Attention',
        child: texteRiche(b.texte, style.copyWith(fontSize: taille - 0.5)),
      );
    case TypeBloc.chemin:
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: p.surfaceAlt,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.bordure),
          ),
          child: Row(children: [
            IconeFine(Ic.cible, taille: 16, couleur: p.texteDoux),
            const SizedBox(width: 8),
            Expanded(
              child: texteRiche('**Où ?**  ${b.texte}', style.copyWith(fontSize: taille - 0.5, color: p.texteDoux)),
            ),
          ]),
        ),
      );
  }
}

class _Encadre extends StatelessWidget {
  const _Encadre({required this.couleur, required this.fond, required this.icone, required this.titre, required this.child});
  final Color couleur;
  final Color fond;
  final Ic icone;
  final String titre;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 9),
        decoration: BoxDecoration(
          color: fond,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: couleur, width: 3)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 9),
            child: IconeFine(icone, taille: 17, couleur: couleur),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titre, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: couleur)),
              const SizedBox(height: 2),
              child,
            ]),
          ),
        ]),
      ),
    );
  }
}
