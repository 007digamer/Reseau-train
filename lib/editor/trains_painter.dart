// V5 : couche des trains, redessinée seule pendant qu'ils roulent (le plan
// n'est pas repeint).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/niveaux_separes.dart';
import '../logic/suivi_trains.dart';
import 'editor_controller.dart';
import 'etiquettes.dart';

class TrainsPainter extends CustomPainter {
  TrainsPainter(this.c, {this.couche, this.cadrage}) : super(repaint: Listenable.merge([c, c.trainsChange]));
  final EditorController c;

  /// V6.6 : niveaux séparés — seuls les trains de ce niveau (ou de ses rampes).
  final CoucheNiveau? couche;
  final Cadrage? cadrage;

  @override
  void paint(Canvas canvas, Size size) {
    final k = cadrage;
    k == null ? _peindre(canvas, size) : c.avecCadrage(k, () => _peindre(canvas, size));
  }

  void _peindre(Canvas canvas, Size size) {
    final trains = c.suivi.actifs(c.layout);
    if (trains.isEmpty) return;
    final voie = c.planVoie;
    for (final t in trains) {
      final nez = SuiviTrains.nez(t);
      if (nez == null) continue;
      final k = couche;
      if (k != null && !k.pleins.contains(nez.rail) && !k.pales.contains(nez.rail)) continue;
      final pts = voie.corps(nez, t.longueurMm, (id) => c.rail(id)?.etat ?? 0);
      if (pts.isEmpty) continue;
      final ecran = [for (final p in pts) c.versEcran(p)];
      final flou = SuiviTrains.estInconnu(t) || (c.suivi.etats[t.id]?.incertain ?? false);
      final largeur = math.max(t.estHoe ? 5.0 : 7.0, (t.estHoe ? 16 : 24) * c.scale);
      final chemin = Path()..addPolygon(ecran, false);
      canvas.drawPath(
          chemin,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = largeur
            ..color = Color(t.couleur).withAlpha(flou ? 0x90 : 0xF0));
      canvas.drawCircle(ecran.first, largeur * 0.28, Paint()..color = Colors.white); // aimant
      final taille = tailleEtiquette(c.scale);
      if (taille == null) continue;
      final texte = TextPainter(
        text: TextSpan(
            text: ' ${t.nom}${flou ? ' ?' : ''} ',
            style: TextStyle(
                color: c.pal.etiquetteTexte,
                fontSize: taille,
                fontWeight: FontWeight.w600,
                backgroundColor: c.pal.etiquetteFond)),
        textDirection: TextDirection.ltr,
      )..layout();
      texte.paint(canvas, ecran.first + Offset(8 * taille / 11, largeur / 2 + 2));
      texte.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant TrainsPainter old) => true;
}
