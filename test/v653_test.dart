// V6.5.3 : dans les blocs, les éléments se situent sur le plan.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/blocs/choix_sur_plan.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/programme.dart';
import 'package:reseaux/theme/theme.dart';

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);

  testWidgets('choix sur le plan : repères, affichage à la demande, validation', (t) async {
    final l = Layout.nouveau('t', 't');
    final c = EditorController(catalogue: cat, layout: l);
    final defId = cat.rails.firstWhere((d) => d.estAiguillage).id;
    l.rails.addAll([
      RailInstance(id: 'R1', defId: defId, x: 200, y: 200),
      RailInstance(id: 'R2', defId: defId, x: 900, y: 500),
    ]);
    final opts = <(dynamic, String)>[('R1', 'R1 — a'), ('R2', 'R2 — b')];
    final b = Bloc.nouveau('aiguillage')..p['aig'] = 'R1';
    final plan = reperesPlan(c, GenreParam.aiguillage, b, opts)!;
    expect(plan.elements.map((e) => e.nom), ['R1', 'R2']);
    final etats = c.def(defId).etats.length;
    final positions = reperesPlan(c, GenreParam.etatAiguillage, b, [for (var i = 0; i < etats; i++) (i, '$i')])!;
    expect(positions.elements.length, etats);
    expect(positions.cadrage, isNotNull);

    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    int? choix;
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async => choix = await choisirSurPlan(context,
                        titre: 'Quel aiguillage ?',
                        libelles: [for (final o in opts) o.$2],
                        plan: plan,
                        couleur: Colors.purple),
                    child: const Text('ouvrir'))))));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    expect(find.byType(VuePlanReperes), findsNothing);
    await t.tap(find.byKey(const ValueKey('choix-plan')));
    await t.pumpAndSettle();
    expect(find.byType(VuePlanReperes), findsOneWidget);
    await t.tap(find.text('R2 — b'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choisir'));
    await t.pumpAndSettle();
    expect(choix, 1);
    expect(t.takeException(), isNull);
  });
}
