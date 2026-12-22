// V6.1 : mètre ruban. Les mesures sont en mm réels, non enregistrées dans le
// projet (elles restent tant que le projet est ouvert).
import 'package:flutter/material.dart';

import 'editor_controller.dart';

class Mesure {
  Mesure(this.a, this.b);
  Offset a, b;
  double get longueur => (b - a).distance;
}

/// « 37,1 cm », « 1,250 m » ou « 8 mm ».
String texteDistance(double mm) {
  String v(double x, int n) => x.toStringAsFixed(n).replaceAll('.', ',');
  if (mm >= 1000) return '${v(mm / 1000, 3)} m';
  if (mm >= 10) return '${v(mm / 10, 1)} cm';
  return '${v(mm, 0)} mm';
}

void peindreMesures(Canvas canvas, EditorController c) {
  final col = c.pal.accent;
  for (final m in c.mesures) {
    final a = c.versEcran(m.a), b = c.versEcran(m.b);
    final choisie = identical(m, c.mesureChoisie);
    final trait = Paint()
      ..color = col
      ..strokeWidth = choisie ? 2.4 : 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(a, b, trait);
    final v = b - a;
    final n = v.distance < 1 ? const Offset(0, 1) : Offset(-v.dy, v.dx) / v.distance;
    for (final p in [a, b]) {
      canvas.drawLine(p - n * 8, p + n * 8, trait);
      canvas.drawCircle(p, choisie ? 5 : 3, Paint()..color = col);
    }
    if (m.longueur < 0.5) continue;
    final tp = TextPainter(
      text: TextSpan(
          text: ' ${texteDistance(m.longueur)} ',
          style: TextStyle(
              color: c.pal.etiquetteTexte,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              backgroundColor: c.pal.etiquetteFond)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, (a + b) / 2 - Offset(tp.width / 2, tp.height + 6));
    tp.dispose();
  }
}
