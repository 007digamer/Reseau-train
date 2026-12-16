// V4.0.2 : trace des échanges avec la carte et fenêtre de débogage.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/screens/debug_flottant.dart';
import 'package:reseaux/screens/debug_liaison.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/nfc.dart';
import 'package:reseaux/services/reglages.dart';
import 'package:reseaux/services/trace.dart';
import 'package:reseaux/theme/theme.dart';

class Faux implements TransportSerie {
  final envoye = <String>[];
  final ctl = StreamController<String>.broadcast(sync: true);
  @override
  Future<List<PortSerie>> lister() async => const [PortSerie('0', 'Carte test')];
  @override
  Future<void> ouvrir(PortSerie p, int baud) async {}
  @override
  Stream<String> get texte => ctl.stream;
  @override
  Future<void> ecrire(String t) async => envoye.add(t.trim());
  @override
  Future<void> fermer() async {}
}

List<String> lignes(Liaison l, [SensTrace? sens]) =>
    [for (final e in l.trace.entrees) if (sens == null || e.sens == sens) e.texte];

void main() {
  test('trace : TX, RX, alertes, envoi brut, borne', () async {
    final faux = Faux();
    final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));

    // Pas connecté : la commande n'est pas envoyée, et ça se voit.
    expect(l.envoyer('AIG R1 1'), isFalse);
    expect(lignes(l, SensTrace.alerte).single, contains('NON ENVOYÉ'));
    expect(lignes(l, SensTrace.alerte).single, contains('AIG R1 1'));
    expect(l.envoyerBrut('PING'), isFalse);

    await l.connecter();
    faux.ctl.add('PRET Reseaux 3\n');
    expect(l.prete, isTrue);
    expect(lignes(l, SensTrace.rx), contains('PRET Reseaux 3'));
    expect(lignes(l, SensTrace.tx), contains('STOP'));

    expect(l.envoyer('AIG R1 1'), isTrue);
    faux.ctl.add('OK\nDBG BOBINE ON R1 1 pendant 200 ms\nETAT AIG R1 1\n');
    faux.ctl.add('ERR:position non cablee R1\n');
    expect(lignes(l, SensTrace.tx), contains('AIG R1 1'));
    expect(lignes(l, SensTrace.rx), containsAll(['OK', 'DBG BOBINE ON R1 1 pendant 200 ms', 'ETAT AIG R1 1']));
    expect(lignes(l, SensTrace.alerte).last, 'ERR:position non cablee R1');
    expect(l.trace.entrees.where((e) => e.bruit).map((e) => e.texte), ['OK']);

    // Envoi manuel (même avant « PRET »).
    expect(l.envoyerBrut('  sec s1 40 f '), isTrue);
    expect(faux.envoye.last, 'sec s1 40 f');
    expect(l.trace.exporter(sansBruit: true), isNot(contains('  OK')));
    expect(l.trace.exporter(), contains('TX →'));

    // Mémoire bornée.
    for (var i = 0; i < Trace.max + 50; i++) {
      l.trace.ajouter(SensTrace.info, 'x$i');
    }
    expect(l.trace.entrees.length, Trace.max);
    expect(l.trace.entrees.last.texte, 'x${Trace.max + 49}');
    l.trace.vider();
    expect(l.trace.entrees, isEmpty);
    await l.deconnecter();
  });

  testWidgets('fenêtre : lignes affichées, filtre, envoi manuel', (t) async {
    final faux = Faux();
    final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
    await l.connecter();
    faux.ctl.add('PRET Reseaux 3\n');
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var ferme = false;
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: DebugLiaison(liaison: l, onFermer: () => ferme = true)))));
    await t.pumpAndSettle();
    expect(find.textContaining('Liaison PRÊTE'), findsOneWidget);
    expect(find.textContaining('PRET Reseaux 3', findRichText: true), findsWidgets);

    l.envoyer('AIG R1 1');
    faux.ctl.add('OK\nETAT AIG R1 1\n');
    await t.pumpAndSettle();
    expect(find.textContaining('AIG R1 1', findRichText: true), findsWidgets);
    expect(find.textContaining('ETAT AIG R1 1', findRichText: true), findsOneWidget);

    // Envoi à la main.
    await t.enterText(find.byKey(const ValueKey('debug-saisie')), 'ping');
    await t.tap(find.byKey(const ValueKey('debug-envoyer')));
    await t.pumpAndSettle();
    expect(faux.envoye.last, 'ping');

    // Filtre « Sans PING / OK » : l'accusé OK disparaît.
    int ok() => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().trim().endsWith('RX ←  OK')).evaluate().length;
    expect(ok(), greaterThan(0));
    await t.tap(find.byKey(const ValueKey('debug-f-bruit')));
    await t.pumpAndSettle();
    expect(ok(), 0);

    await t.tap(find.byKey(const ValueKey('debug-vider')));
    await t.pumpAndSettle();
    expect(find.textContaining('Rien à afficher'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('debug-fermer')));
    expect(ferme, isTrue);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(l.deconnecter); // arrête le minuteur de la liaison
  });

  testWidgets('Simulation : bouton de débogage ouvre la fenêtre', (t) async {
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: Layout(id: 't', nom: 't'));
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        builder: coucheDebug,
        home: Scaffold(body: SimulationView(c: c, plein: true, onPlein: (_) {}, onQuitter: () {}))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('debug-liaison')), findsNothing);
    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-debug')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('debug-liaison')), findsOneWidget);
    // Elle reste là quand on change d'écran, se réduit et se rouvre.
    Navigator.of(t.element(find.byType(SimulationView)))
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('ailleurs'))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('debug-liaison')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('debug-reduire')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('debug-liaison')), findsNothing);
    await t.tap(find.byKey(const ValueKey('debug-agrandir')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('debug-fermer')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('debug-liaison')), findsNothing);
    expect(t.takeException(), isNull);
    debugVisible.value = false;
  });
}
