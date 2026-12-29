// V6.7 : images de contrôle (câblage rangé, niveaux séparés), écrites si
// RENDU3D_OUT est défini.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/cablage/cablage_view.dart';
import 'package:reseaux/editor/vue_niveaux.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/theme/theme.dart';

import 'v67_test.dart' show controleur, montee;

Future<void> polices() async {
  final racine = Platform.environment['FLUTTER_ROOT'];
  final f = File('$racine/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
  if (racine == null || !f.existsSync()) return;
  final octets = ByteData.sublistView(f.readAsBytesSync());
  for (final nom in ['Roboto', 'FlutterTest', 'Ahem']) {
    await (FontLoader(nom)..addFont(Future.value(octets))).load();
  }
}

void main() {
  final sortie = Platform.environment['RENDU3D_OUT'];
  const cadre = ValueKey('cadre');

  Future<void> afficher(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
        key: cadre,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: construireTheme(Brightness.light),
            home: Scaffold(body: w))));
    await t.pumpAndSettle();
  }

  Future<void> photo(WidgetTester t, String nom) async {
    if (sortie == null) return;
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(cadre));
    await t.runAsync(() async {
      final image = await b.toImage();
      final d = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(sortie).createSync(recursive: true);
      File('$sortie/$nom.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  testWidgets('câblage avant et après rangement', (t) async {
    await t.runAsync(polices);
    final l = Layout.nouveau('t', 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'jouef_contact', x: 200, y: 150));
    l.rails.add(RailInstance(id: 'R2', defId: 'jouef_contact', x: 1500, y: 2000));
    for (var i = 0; i < 4; i++) {
      l.rails.add(RailInstance(id: 'R${i + 3}', defId: 'jouef_aig_g', x: 400.0 + 450 * i, y: 450));
    }
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
    final c = controleur(l);
    final r = autocabler(c.layout, c.def, c.topo);
    c.appliquer(() {
      c.layout.cablage.composants
        ..clear()
        ..addAll(r.cablage.composants);
      c.layout.cablage.fils
        ..clear()
        ..addAll(r.cablage.fils);
    });
    await afficher(t, CablageView(c: c));
    await photo(t, 'v67_cablage_avant');
    await t.tap(find.byKey(const ValueKey('cablage-ranger')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('rangement-ok')));
    await t.pumpAndSettle();
    await photo(t, 'v67_cablage_apres');
    expect(t.takeException(), isNull);
  });

  testWidgets('niveaux séparés', (t) async {
    await t.runAsync(polices);
    final c = montee();
    c.appliquer(() => c.layout.support.add(RectSupport(-150, -150, 1200, 500)));
    await afficher(t, VueNiveaux(c: c, onFermer: () {}));
    await photo(t, 'v67_niveaux');
    expect(t.takeException(), isNull);
  });
}
