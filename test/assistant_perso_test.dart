// B10 (V3.2) : assistant « Composant personnalisé ».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/cablage/assistant_perso.dart';
import 'package:reseaux/model/composants.dart';
import 'package:reseaux/theme/theme.dart';

Future<void> ouvrir(WidgetTester t, void Function(Map<String, dynamic>?) fin, [Map<String, dynamic>? ex]) async {
  t.view.physicalSize = const Size(1280, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: construireTheme(Brightness.light),
    home: Builder(
      builder: (ctx) => TextButton(
        onPressed: () async => fin(await assistantComposantPerso(ctx, ex)),
        child: const Text('ouvrir'),
      ),
    ),
  ));
  await t.tap(find.text('ouvrir'));
  await t.pumpAndSettle();
}

void main() {
  test('validation : vide, nom manquant, doublon', () {
    expect(validerBrochesPerso([]), isNotEmpty);
    expect(validerBrochesPerso([BrocheEdit('', 'gpio', true)]).single, contains('pas de nom'));
    expect(validerBrochesPerso([BrocheEdit('A', 'gpio', true), BrocheEdit('A', 'gnd', false)]).single, contains('deux fois'));
    expect(validerBrochesPerso([BrocheEdit('A', 'gpio', true), BrocheEdit('B', 'gnd', false)]), isEmpty);
  });

  test('côtés par défaut : alimentations à gauche, signaux à droite', () {
    expect(coteParDefaut('vcc'), isFalse);
    expect(coteParDefaut('gnd'), isFalse);
    expect(coteParDefaut('logique'), isTrue);
  });

  testWidgets('parcours par défaut : modèle capteur, 3 étapes, résultat prêt à l\'emploi', (t) async {
    Map<String, dynamic>? r;
    await ouvrir(t, (x) => r = x);
    // Aperçu en direct dès la première étape : modèle capteur 3 fils.
    expect(find.byKey(const ValueKey('apercu-perso')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('apercu-perso')), matching: find.text('VCC')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('perso-suivant')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ajouter-broche')));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('apercu-perso')), matching: find.text('P')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('perso-suivant')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('perso-terminer')));
    await t.pumpAndSettle();
    expect(r!['nom'], 'Mon composant');
    final d = composantPerso(r!);
    expect(d.broches.map((b) => b.id), ['VCC', 'GND', 'OUT', 'P']);
    expect(d.broche('VCC')!.droite, isFalse);
    expect(d.broche('OUT')!.droite, isTrue);
  });

  testWidgets('doublon de nom : le bouton Suivant est bloqué', (t) async {
    await ouvrir(t, (_) {});
    await t.tap(find.byKey(const ValueKey('perso-suivant')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('broche-nom-1')), 'VCC');
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('perso-suivant'))).onPressed, isNull);
  });

  testWidgets('modification d\'un composant existant : démarre à l\'étape Broches', (t) async {
    Map<String, dynamic>? r;
    await ouvrir(t, (x) => r = x, {
      'nom': 'Capteur X',
      'broches': [
        {'id': 'A', 'nom': 'A', 'type': 'gpio', 'droite': true},
      ],
    });
    expect(find.textContaining('2. Broches'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('perso-suivant')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('perso-terminer')));
    await t.pumpAndSettle();
    expect(r!['nom'], 'Capteur X');
    expect((r!['broches'] as List).length, 1);
  });
}
