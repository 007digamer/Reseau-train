// V6 : courbes retrouvées par la mesure, affichage à l'échelle 1:1.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/geometrie_rail.dart';
import 'package:reseaux/screens/echelle_reelle_screen.dart';
import 'package:reseaux/theme/theme.dart';

void main() {
  const r = 371.0, a = 22.5;

  test('corde et flèche redonnent le rayon et l\'angle', () {
    final c = courbeDepuisCorde(cordeDe(r, a), flecheDe(r, a))!;
    expect(c.rayon, closeTo(r, 0.01));
    expect(c.angle, closeTo(a, 0.01));
  });

  test('mesure sur le rail extérieur : rayon ramené au milieu de la voie', () {
    final dec = decalageRepere(Repere.interieurRailExterieur, 16.5);
    final c = courbeDepuisCorde(cordeDe(r + dec, a), flecheDe(r + dec, a), decalage: dec)!;
    expect(c.rayon, closeTo(r, 0.01));
    expect(c.angle, closeTo(a, 0.01));
  });

  test('cercle complet et trois points', () {
    expect(courbeDepuisCercle(16, 2 * r)!.angle, 22.5);
    Offset pt(double deg) => Offset.fromDirection(deg * 3.141592653589793 / 180, r);
    for (final pts in [
      [pt(-100), pt(-90), pt(-77.5)],
      [pt(-77.5), pt(-90), pt(-100)],
      [pt(170), pt(180), pt(-167.5)],
    ]) {
      final c = courbeDepuisPoints(pts[0], pts[1], pts[2])!;
      expect(c.rayon, closeTo(r, 0.01));
      expect(c.angle, closeTo(a, 0.01));
    }
    expect(courbeDepuisPoints(Offset.zero, const Offset(10, 0), const Offset(20, 0)), isNull);
    expect(courbeDepuisCorde(100, 80), isNull);
  });

  test('angle courant le plus proche', () {
    expect(angleStandard(23.1), 22.5);
    expect(angleStandard(29.2), 30);
    expect(angleStandard(70), isNull);
  });

  testWidgets('écran 1:1 : ajuster une cote', (t) async {
    await t.binding.setSurfaceSize(const Size(1100, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: const EchelleReelleScreen(
        pxParMm: 5,
        json: {'id': 'x', 'nom': 'C', 'marque': 'Jouef', 'gabarit': 'courbe', 'rayon': 371, 'angle': 22.5},
      ),
    ));
    expect(find.text('371 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Rayon +'));
    await t.pump();
    expect(find.text('373 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Tracer par 3 points'));
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
