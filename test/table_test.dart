// Table du réseau : réglage à la création, enregistrement avec le projet et
// utilisation en 3D.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/table.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/screens/table_screen.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/view3d/scene3d.dart';

void main() {
  test('C par défaut, contrôles, enregistrement et 3D', () {
    expect(tableParDefaut().length, 3);
    expect(erreurTable([]), isNotNull);
    expect(erreurTable([RectSupport(0, 0, 10, 600)]), isNotNull);
    expect(erreurTable([RectSupport(0, 0, double.nan, 600)]), isNotNull);
    expect(erreurTable(tableParDefaut()), isNull);

    expect(nouveauReseau('a', 'a', ResultatTable(tableParDefaut(), false)).supportAVerifier, isTrue);
    final l = nouveauReseau('b', 'b', ResultatTable([RectSupport(100, 200, 3000, 800)], false));
    expect(l.supportAVerifier, isFalse);
    final relu = Layout.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>);
    expect(memeTable(relu.support, l.support), isTrue);

    TrackDef resoudre(String id) => TrackDef.inconnu(id);
    final sc = Scene3D.construire(relu, resoudre, calculerTopologie(relu, resoudre), exag: 1);
    expect(sc.reperes.any((p) => p[0] == 3100 && p[2] == 1000), isTrue);
  });

  testWidgets('écran de table : modèle, dimensions, glissement aimanté, validation', (t) async {
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ResultatTable? res;
    await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () async {
                res = await TableScreen.ouvrir(context,
                    initial: tableParDefaut(), aVerifier: false, titre: 'Table', valider: 'Créer');
              },
              child: const Text('go'))),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Rectangle 3'), findsOneWidget);

    await t.tap(find.text('Un rectangle'));
    await t.pumpAndSettle();
    expect(find.text('Rectangle 2'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Largeur'), '1830');
    await t.pumpAndSettle();

    // Le rectangle est au centre de l'aperçu : le faire glisser le déplace.
    await t.drag(find.byKey(const ValueKey('apercu-table')), const Offset(80, 40));
    await t.pumpAndSettle();
    await t.tap(find.text('Créer'));
    await t.pumpAndSettle();

    final r = res!.rectangles.single;
    expect(r.largeur, 1830);
    expect(r.hauteur, 1200);
    expect(r.x, greaterThan(0));
    expect(r.y, greaterThan(0));
    expect(r.x % kPasTable, 0);
  });
}
