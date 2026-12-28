// Icônes fines dessinées au trait (grille 24 × 24, trait 1,4 px), sans police
// d'icônes : rendu identique sur Android et Windows, adapté au thème.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

enum Ic {
  selection, deplacer, ciseaux, eclair, tournerG, tournerD, poubelle, ajuster,
  calques, nuancier, attention, annuler, retablir, plus, moins, dupliquer,
  fermer, retour, chevronD, chevronG, chevronBas, chevronHaut, options, aimant,
  cible, retourner, contraste, nfc, train, reduire, crayon, reinitialiser,
  importer, exporter, livre, recherche, info, coche, rectangle, regle,
  polarite, cube, fil, blocs, lecture, arret, puce, plan2d, debug, baguette, feu, gare, detecteur, passage, surlignage, son, menu, etages,
}

class IconeFine extends StatelessWidget {
  const IconeFine(this.icone, {super.key, this.taille = 18, this.couleur, this.epaisseur = 1.4});
  final Ic icone;
  final double taille;
  final Color? couleur;
  final double epaisseur;

  @override
  Widget build(BuildContext context) {
    final c = couleur ?? IconTheme.of(context).color ?? Pal.of(context).texteDoux;
    return SizedBox(
      width: taille,
      height: taille,
      child: CustomPaint(painter: _IconePainter(icone, c, epaisseur)),
    );
  }
}

class _IconePainter extends CustomPainter {
  _IconePainter(this.i, this.c, this.e);
  final Ic i;
  final Color c;
  final double e;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.scale(s);
    final p = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = e / s * (size.width / 18).clamp(0.85, 1.4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final plein = Paint()
      ..color = c
      ..style = PaintingStyle.fill;
    void l(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p);
    void poly(List<double> pts, {bool ferme = false}) {
      final path = Path()..moveTo(pts[0], pts[1]);
      for (var k = 2; k < pts.length; k += 2) {
        path.lineTo(pts[k], pts[k + 1]);
      }
      if (ferme) path.close();
      canvas.drawPath(path, p);
    }

    void cercle(double x, double y, double r, [bool remplir = false]) =>
        canvas.drawCircle(Offset(x, y), r, remplir ? plein : p);
    void arc(double x, double y, double r, double debut, double balayage) =>
        canvas.drawArc(Rect.fromCircle(center: Offset(x, y), radius: r), debut,
            balayage, false, p);
    void rect(double x, double y, double w, double h, [double r = 2]) =>
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), p);

    const pi = math.pi;
    switch (i) {
      case Ic.selection:
        poly([6, 4, 6, 19, 10, 15, 13, 21, 15.5, 20, 12.5, 14, 18, 14], ferme: true);
      case Ic.deplacer:
        l(12, 3, 12, 21);
        l(3, 12, 21, 12);
        poly([9.5, 5.5, 12, 3, 14.5, 5.5]);
        poly([9.5, 18.5, 12, 21, 14.5, 18.5]);
        poly([5.5, 9.5, 3, 12, 5.5, 14.5]);
        poly([18.5, 9.5, 21, 12, 18.5, 14.5]);
      case Ic.ciseaux:
        cercle(6.5, 17.5, 2.6);
        cercle(17.5, 17.5, 2.6);
        l(8.4, 15.6, 18, 4);
        l(15.6, 15.6, 6, 4);
      case Ic.eclair:
        poly([13.5, 3, 6, 13.5, 11.5, 13.5, 10.5, 21, 18, 10.5, 12.5, 10.5], ferme: true);
      case Ic.tournerG:
        arc(12, 12, 7.5, -pi * 0.85, pi * 1.6);
        poly([4.2, 5.5, 4.6, 9.6, 8.6, 9]);
      case Ic.tournerD:
        arc(12, 12, 7.5, -pi * 0.15, -pi * 1.6);
        poly([19.8, 5.5, 19.4, 9.6, 15.4, 9]);
      case Ic.poubelle:
        l(4, 6.5, 20, 6.5);
        poly([9, 6.5, 9.5, 3.8, 14.5, 3.8, 15, 6.5]);
        poly([6, 6.5, 7, 20, 17, 20, 18, 6.5]);
        l(10.2, 10, 10.4, 16.5);
        l(13.8, 10, 13.6, 16.5);
      case Ic.ajuster:
        poly([4, 9, 4, 4, 9, 4]);
        poly([15, 4, 20, 4, 20, 9]);
        poly([20, 15, 20, 20, 15, 20]);
        poly([9, 20, 4, 20, 4, 15]);
        rect(8.5, 8.5, 7, 7, 1.5);
      case Ic.calques:
        poly([12, 4, 21, 9, 12, 14, 3, 9], ferme: true);
        poly([3, 13, 12, 18, 21, 13]);
        poly([3, 16.8, 12, 21.5, 21, 16.8]);
      case Ic.etages:
        rect(4, 3.5, 16, 6.5, 1.5);
        rect(4, 14, 16, 6.5, 1.5);
      case Ic.nuancier:
        cercle(12, 12, 8.5);
        cercle(8.5, 9.5, 1.3, true);
        cercle(12.5, 7.5, 1.3, true);
        cercle(15.8, 10.5, 1.3, true);
        cercle(9.5, 14.8, 1.3, true);
      case Ic.attention:
        poly([12, 3.5, 21, 19.5, 3, 19.5], ferme: true);
        l(12, 9.5, 12, 13.8);
        cercle(12, 16.6, 0.9, true);
      case Ic.annuler:
        poly([8, 5, 4, 9, 8, 13]);
        final chA = Path()
          ..moveTo(4, 9)
          ..lineTo(14, 9)
          ..arcToPoint(const Offset(14, 19), radius: const Radius.circular(5))
          ..lineTo(10, 19);
        canvas.drawPath(chA, p);
      case Ic.retablir:
        poly([16, 5, 20, 9, 16, 13]);
        final chR = Path()
          ..moveTo(20, 9)
          ..lineTo(10, 9)
          ..arcToPoint(const Offset(10, 19), radius: const Radius.circular(5), clockwise: false)
          ..lineTo(14, 19);
        canvas.drawPath(chR, p);
      case Ic.plus:
        l(12, 5, 12, 19);
        l(5, 12, 19, 12);
      case Ic.moins:
        l(5, 12, 19, 12);
      case Ic.dupliquer:
        rect(8.5, 8.5, 11.5, 11.5);
        poly([15.5, 8.5, 15.5, 4, 4, 4, 4, 15.5, 8.5, 15.5]);
      case Ic.fermer:
        l(6, 6, 18, 18);
        l(18, 6, 6, 18);
      case Ic.retour:
        poly([15, 5, 8, 12, 15, 19]);
      case Ic.chevronG:
        poly([14.5, 6, 8.5, 12, 14.5, 18]);
      case Ic.chevronD:
        poly([9.5, 6, 15.5, 12, 9.5, 18]);
      case Ic.chevronBas:
        poly([6, 9.5, 12, 15.5, 18, 9.5]);
      case Ic.chevronHaut:
        poly([6, 14.5, 12, 8.5, 18, 14.5]);
      case Ic.options:
        cercle(6, 12, 1.2, true);
        cercle(12, 12, 1.2, true);
        cercle(18, 12, 1.2, true);
      case Ic.aimant:
        final chM = Path()
          ..moveTo(6, 4)
          ..lineTo(6, 12)
          ..arcToPoint(const Offset(18, 12), radius: const Radius.circular(6), clockwise: false)
          ..lineTo(18, 4);
        canvas.drawPath(chM, p);
        l(6, 8, 9.5, 8);
        l(14.5, 8, 18, 8);
        poly([9.5, 4, 9.5, 12]);
        poly([14.5, 4, 14.5, 12]);
      case Ic.cible:
        cercle(12, 12, 6.5);
        cercle(12, 12, 1.4, true);
        l(12, 2.5, 12, 5.5);
        l(12, 18.5, 12, 21.5);
        l(2.5, 12, 5.5, 12);
        l(18.5, 12, 21.5, 12);
      case Ic.retourner:
        l(4, 8.5, 19, 8.5);
        poly([15.5, 5, 19, 8.5, 15.5, 12]);
        l(20, 15.5, 5, 15.5);
        poly([8.5, 12, 5, 15.5, 8.5, 19]);
      case Ic.contraste:
        cercle(12, 12, 8.5);
        canvas.drawArc(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5),
            -pi / 2, pi, true, plein);
      case Ic.nfc:
        rect(4, 4, 16, 16, 3.5);
        arc(9, 12, 2.5, -pi / 3, 2 * pi / 3);
        arc(9, 12, 5, -pi / 3, 2 * pi / 3);
        arc(9, 12, 7.5, -pi / 3.4, 2 * pi / 3.4);
      case Ic.train:
        rect(6, 3.5, 12, 14, 3);
        l(6, 10.5, 18, 10.5);
        cercle(9, 14, 0.9, true);
        cercle(15, 14, 0.9, true);
        l(8.5, 17.5, 6, 21);
        l(15.5, 17.5, 18, 21);
      case Ic.reduire:
        poly([4, 9, 9, 9, 9, 4]);
        poly([15, 4, 15, 9, 20, 9]);
        poly([20, 15, 15, 15, 15, 20]);
        poly([9, 20, 9, 15, 4, 15]);
      case Ic.crayon:
        poly([4, 20, 5, 15.5, 15.5, 5, 19, 8.5, 8.5, 19], ferme: true);
        l(13, 7.5, 16.5, 11);
      case Ic.reinitialiser:
        arc(12, 12, 7.5, -pi * 0.6, pi * 1.75);
        poly([7.7, 3.2, 9.6, 5.1, 7.3, 7.4]);
      case Ic.importer:
        l(12, 3.5, 12, 14.5);
        poly([7.5, 10, 12, 14.5, 16.5, 10]);
        poly([4, 15, 4, 20, 20, 20, 20, 15]);
      case Ic.exporter:
        l(12, 14.5, 12, 3.5);
        poly([7.5, 8, 12, 3.5, 16.5, 8]);
        poly([4, 15, 4, 20, 20, 20, 20, 15]);
      case Ic.livre:
        poly([12, 6.5, 12, 20]);
        poly([12, 6.5, 8.5, 5, 3.5, 5, 3.5, 18.5, 8.5, 18.5, 12, 20]);
        poly([12, 6.5, 15.5, 5, 20.5, 5, 20.5, 18.5, 15.5, 18.5, 12, 20]);
      case Ic.recherche:
        cercle(10.5, 10.5, 6);
        l(15, 15, 20, 20);
      case Ic.info:
        cercle(12, 12, 8.5);
        l(12, 11, 12, 16.5);
        cercle(12, 7.8, 0.9, true);
      case Ic.coche:
        poly([5, 12.5, 10, 17.5, 19.5, 7]);
      case Ic.rectangle:
        canvas.drawRect(const Rect.fromLTWH(4, 6, 16, 12),
            p..strokeWidth = p.strokeWidth * 0.9);
        cercle(4, 6, 1.3, true);
        cercle(20, 18, 1.3, true);
      case Ic.regle:
        poly([3, 15, 15, 3, 21, 9, 9, 21], ferme: true);
        l(7, 11, 9, 13);
        l(10, 8, 12.5, 10.5);
        l(13, 5, 15, 7);
      case Ic.polarite:
        l(6, 8, 14, 8);
        l(10, 4, 10, 12);
        l(6, 17, 14, 17);
        l(17, 5, 17, 20);
      case Ic.cube:
        poly([12, 3, 20, 7.5, 20, 16.5, 12, 21, 4, 16.5, 4, 7.5], ferme: true);
        poly([4, 7.5, 12, 12, 20, 7.5]);
        l(12, 12, 12, 21);
      case Ic.fil:
        cercle(5, 7, 2);
        cercle(19, 17, 2);
        poly([7, 7, 13, 7, 11, 17, 17, 17]);
      case Ic.baguette:
        l(4, 20, 15, 9);
        l(16.5, 3.5, 16.5, 7.5);
        l(14.5, 5.5, 18.5, 5.5);
        l(20, 10, 20, 14);
        l(18, 12, 22, 12);
        cercle(8, 6, 0.8);
      case Ic.feu:
        rect(7.5, 2.5, 9, 19, 4.5);
        cercle(12, 7, 1.7, true);
        cercle(12, 12, 1.7, true);
        cercle(12, 17, 1.7, true);
      case Ic.gare:
        l(5, 21, 5, 3);
        poly([5, 4, 19, 4, 15.5, 8.5, 19, 13, 5, 13]);
      case Ic.detecteur:
        l(2.5, 17, 21.5, 17);
        l(2.5, 20.5, 21.5, 20.5);
        arc(12, 14, 3, pi, pi);
        arc(12, 14, 6.5, pi * 1.15, pi * 0.7);
        arc(12, 14, 10, pi * 1.2, pi * 0.6);
      case Ic.passage:
        l(4, 21, 4, 10);
        l(4, 11, 20, 4);
        l(9, 8.8, 10.5, 12);
        l(14, 6.6, 15.5, 10);
        l(2, 21, 22, 21);
      case Ic.surlignage:
        poly([5, 15, 14, 4, 19, 8, 10, 19, 5, 19], ferme: true);
        l(3, 22, 21, 22);
      case Ic.son:
        poly([4, 9, 8, 9, 14, 4, 14, 20, 8, 15, 4, 15], ferme: true);
        arc(14, 12, 4, -pi / 3, pi * 2 / 3);
        arc(14, 12, 7.5, -pi / 3, pi * 2 / 3);
      case Ic.menu:
        l(4, 6.5, 20, 6.5);
        l(4, 12, 20, 12);
        l(4, 17.5, 20, 17.5);
      case Ic.debug:
        rect(3, 4.5, 18, 15, 2);
        poly([7, 9.5, 10.5, 12, 7, 14.5]);
        l(12.5, 15, 17, 15);
      case Ic.blocs:
        rect(3.5, 4, 10, 5.5, 1.5);
        rect(7.5, 10.5, 13, 5.5, 1.5);
        rect(3.5, 17, 10, 4, 1.5);
      case Ic.lecture:
        poly([7, 4.5, 19, 12, 7, 19.5], ferme: true);
      case Ic.arret:
        rect(6, 6, 12, 12, 1.5);
      case Ic.puce:
        rect(7, 7, 10, 10, 1.5);
        for (final k in [9.5, 12.0, 14.5]) {
          l(k, 3.5, k, 7);
          l(k, 17, k, 20.5);
          l(3.5, k, 7, k);
          l(17, k, 20.5, k);
        }
      case Ic.plan2d:
        rect(4, 4, 16, 16, 1.5);
        l(4, 12, 20, 12);
        l(12, 4, 12, 20);
    }
  }

  @override
  bool shouldRepaint(covariant _IconePainter o) => o.i != i || o.c != c || o.e != e;
}
