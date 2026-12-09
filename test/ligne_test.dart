// V4 : mise en avant d'une ligne en simulation (plan, 3D, panneau) et cache du
// matériel déduit du câblage.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/editor/layout_painter.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/view3d/scene3d.dart';
import 'package:reseaux/view3d/vue3d.dart';

/// Deux voies parallèles, chacune avec son alimentation.
EditorController deuxLignes() {
  final l = Layout(id: 't', nom: 't');
  for (var i = 0; i < 3; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: i * 222.0, y: 100));
    l.rails.add(RailInstance(id: 'R${i + 11}', defId: 'jouef_droit', x: i * 222.0, y: 250));
  }
  l.alimentations
    ..add(Alimentation('A1', const Emplacement.surRail('R1', 0, 50)))
    ..add(Alimentation('A2', const Emplacement.surRail('R11', 0, 50)));
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

Offset milieu(EditorController c, String rail) {
  final r = c.rail(rail)!;
  final g = c.def(r.defId).chemins.first.geom;
  return g.poseAt(g.length * 0.6).toWorld(r.pose).offset;
}

String ligneDe(EditorController c, String alim) => c.topo.sectionParAlim[alim]!;

Future<void> afficher(WidgetTester t, EditorController c) async {
  t.view.physicalSize = const Size(1100, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Scaffold(body: SimulationView(c: c, plein: true, onPlein: (_) {}, onQuitter: () {}))));
  await t.pumpAndSettle();
}

Future<void> toucher(WidgetTester t, Offset p) async {
  await t.tapAt(p);
  await t.pump(const Duration(milliseconds: 400)); // délai du double toucher
  await t.pumpAndSettle();
}

void main() {
  test('ligne sous un point, bascule, section non alimentée refusée', () {
    final c = deuxLignes();
    final a = ligneDe(c, 'A1'), b = ligneDe(c, 'A2');
    expect(a, isNot(b));
    expect(c.ligneSous(milieu(c, 'R2')), a);
    expect(c.ligneSous(milieu(c, 'R12')), b);
    expect(c.ligneSous(const Offset(300, 700)), isNull);
    c.isolerLigne(a);
    expect(c.ligneIsolee, a);
    expect(c.segmentEstompe('R2/0/0'), isFalse);
    expect(c.segmentEstompe('R12/0/0'), isTrue);
    c.isolerLigne(a);
    expect(c.ligneIsolee, isNull);
    c.isolerLigne('inconnue');
    expect(c.ligneIsolee, isNull);
    // Alimentation retirée : la mise en avant tombe d'elle-même.
    c.isolerLigne(b);
    c.appliquer(() => c.layout.alimentations.removeWhere((x) => x.id == 'A2'));
    expect(c.ligneIsolee, isNull);
  });

  test('matériel : mis en cache, recalculé après une modification', () {
    final c = deuxLignes();
    final m = c.materiel;
    expect(identical(c.materiel, m), isTrue);
    c.appliquer(() => c.layout.cablage.composants.add(ComposantInstance(id: 'M1', type: 'arduino_mega', nom: 'Mega')));
    expect(identical(c.materiel, m), isFalse);
    final m2 = c.materiel;
    c.annuler();
    expect(identical(c.materiel, m2), isFalse);
  });

  testWidgets('pastilles et toucher sur le plan', (t) async {
    final c = deuxLignes();
    await afficher(t, c);
    final a = ligneDe(c, 'A1'), b = ligneDe(c, 'A2');
    expect(find.byKey(const ValueKey('ligne-toutes')), findsOneWidget);
    await t.tap(find.byKey(ValueKey('ligne-$a')));
    await t.pumpAndSettle();
    expect(c.ligneIsolee, a);
    await toucher(t, c.versEcran(milieu(c, 'R12')));
    expect(c.ligneIsolee, b);
    await toucher(t, const Offset(550, 120));
    expect(c.ligneIsolee, isNull);

    // Panneau : toucher le nom d'une section la met en avant.
    await t.tap(find.byKey(const ValueKey('flottant-pilotage')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('ligne-panneau-$a')));
    await t.pumpAndSettle();
    expect(c.ligneIsolee, a);

    // 3D : la sélection est conservée et le dessin ne lève rien.
    await t.tap(find.byKey(const ValueKey('flottant-vue')));
    await t.pumpAndSettle();
    expect(find.byType(Vue3D), findsOneWidget);
    expect(c.ligneIsolee, a);
    await t.tap(find.byKey(const ValueKey('ligne-toutes')));
    await t.pumpAndSettle();
    expect(c.ligneIsolee, isNull);
    expect(t.takeException(), isNull);

    // En quittant la simulation, la mise en avant est oubliée.
    c.isolerLigne(a);
    await t.pumpWidget(const SizedBox());
    expect(c.ligneIsolee, isNull);
  });

  test('plan : seule l\'autre ligne est estompée', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = deuxLignes()
      ..scale = 1
      ..pan = const Offset(20, 20);
    Future<ui.Image> dessiner() {
      final rec = ui.PictureRecorder();
      LayoutPainter(c, lectureSeule: true).paint(Canvas(rec), const Size(720, 360));
      return rec.endRecording().toImage(720, 360);
    }

    Future<int> pixel(ui.Image im, Offset monde) async {
      final d = (await im.toByteData())!;
      final e = c.versEcran(monde);
      return d.getUint32((e.dy.round() * im.width + e.dx.round()) * 4);
    }

    final p1 = milieu(c, 'R2'), p2 = milieu(c, 'R12');
    final avant = await dessiner();
    c.isolerLigne(ligneDe(c, 'A1'));
    final apres = await dessiner();
    expect(await pixel(apres, p1), await pixel(avant, p1));
    expect(await pixel(apres, p2), isNot(await pixel(avant, p2)));
    final png = (await apres.toByteData(format: ui.ImageByteFormat.png))!;
    _journal('plan', png.buffer.asUint8List());
  });

  test('3D : estomper change les couleurs, pas la géométrie', () {
    final c = deuxLignes();
    final sc = Scene3D.construire(c.layout, c.def, c.topo);
    final cam = Camera3D()..cadrer(sc.reperes, const Size(900, 600));
    c.isolerLigne(ligneDe(c, 'A1'));
    final normal = projeterMaillages([sc.statique], cam, const Size(900, 600));
    final estompe = projeterMaillages(
        [sc.statique], cam, const Size(900, 600), null, [for (final k in sc.segCles) c.segmentEstompe(k)]);
    expect(estompe.nbTriangles, normal.nbTriangles);
    var differents = 0;
    for (var i = 0; i < normal.couleurs.length; i++) {
      if (normal.couleurs[i] != estompe.couleurs[i]) differents++;
    }
    expect(differents, greaterThan(0));
    expect(differents, lessThan(normal.couleurs.length));
    final g = ligneSousEcran(c.layout, c.def, c.topo, cam, const Size(900, 600),
        cam.projeter(milieu(c, 'R12').dx, 0, milieu(c, 'R12').dy, const Size(900, 600))!);
    expect(g, ligneDe(c, 'A2'));
  });
}

// TEMPORAIRE : image dans le journal CI, pour contrôle visuel.
void _journal(String nom, List<int> octets) {
  final b = base64Encode(octets);
  for (var i = 0; i < b.length; i += 900) {
    // ignore: avoid_print
    print('IMG $nom ${b.substring(i, i + 900 > b.length ? b.length : i + 900)}');
  }
}
