// V5.9 : feux plus petits, découverte automatique de l'autre appareil (synchro),
// mode invité sobre, itinéraires gare à gare, pilotage par train, extensions Uno.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/services/synchro.dart';
import 'package:reseaux/theme/theme.dart';

/// Six rails droits alimentés, deux trains.
EditorController reseauTest() {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 6; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  l.trains.addAll([TrainSimple('T1', nom: 'Rouge'), TrainSimple('T2', nom: 'Bleu')]);
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

Future<void> afficherSim(WidgetTester t, EditorController c, {bool invite = false, VoidCallback? surSortie}) async {
  t.view.physicalSize = const Size(1280, 720);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Scaffold(
          body: SimulationView(
              c: c,
              plein: true,
              invite: invite,
              onPlein: (_) {},
              onQuitter: () {},
              onSortirInvite: surSortie))));
  await t.pumpAndSettle();
}

void main() {
  group('3. mode invité = simulation plein écran', () {
    testWidgets('menu : ni débogage, ni autre mode invité, ni sortie du plein écran', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-pilotage')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-vue')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-auto')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-lumieres')), findsOneWidget);
      for (final interdit in ['menu-debug', 'menu-invite', 'menu-quitter']) {
        expect(find.byKey(ValueKey(interdit)), findsNothing, reason: interdit);
      }
      expect(find.text('Quitter le mode invité'), findsOneWidget);
    });

    testWidgets('hors invité : le menu normal est inchangé', (t) async {
      await afficherSim(t, reseauTest());
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-debug')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-quitter')), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-sortie')), findsNothing);
    });

    testWidgets('sortie : appui long de 3 s, soulignement qui avance, appui court sans effet', (t) async {
      var sorti = false;
      await afficherSim(t, reseauTest(), invite: true, surSortie: () => sorti = true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      final centre = t.getCenter(find.byKey(const ValueKey('invite-sortie')));
      double souligne() => t.getSize(find.byKey(const ValueKey('invite-souligne'))).width;
      expect(souligne(), 0);
      // Simple toucher : rien.
      await t.tap(find.byKey(const ValueKey('invite-sortie')));
      await t.pump(const Duration(seconds: 1));
      expect(sorti, isFalse);
      expect(souligne(), 0);
      // Appui relâché avant 3 s : le soulignement avance puis repart de zéro.
      final court = await t.startGesture(centre);
      await t.pump(const Duration(milliseconds: 1500));
      final moitie = souligne();
      expect(moitie, greaterThan(0));
      await t.pump(const Duration(milliseconds: 700));
      expect(souligne(), greaterThan(moitie));
      await court.up();
      await t.pump(const Duration(seconds: 2));
      expect(sorti, isFalse);
      expect(souligne(), 0);
      // Appui de 3 s : sortie.
      final long = await t.startGesture(centre);
      await t.pump(const Duration(milliseconds: 2500));
      expect(sorti, isFalse);
      await t.pump(const Duration(milliseconds: 700));
      expect(sorti, isTrue);
      await long.up();
    });

    testWidgets('pilotage invité : plus d\'onglets Trains ni Carte', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-pilotage')));
      await t.pumpAndSettle();
      final onglets = find.byKey(const ValueKey('onglets-pilotage'));
      expect(find.descendant(of: onglets, matching: find.text('Conduire')), findsOneWidget);
      expect(find.descendant(of: onglets, matching: find.text('Réseau')), findsOneWidget);
      expect(find.descendant(of: onglets, matching: find.text('Trains')), findsNothing);
      expect(find.descendant(of: onglets, matching: find.text('Carte')), findsNothing);
      // Aucun moyen de supprimer un train ni d'ouvrir le croquis.
      expect(find.textContaining('Supprimer'), findsNothing);
      expect(find.textContaining('Croquis'), findsNothing);
    });

    testWidgets('mode auto invité : seulement marche / arrêt', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-auto')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('invite-auto')), findsOneWidget);
      expect(find.text('Gares'), findsNothing);
      expect(find.text('Sons'), findsNothing);
    });
  });

  group('4. découverte automatique de l\'autre appareil', () {
    test('lireReponseDecouverte : réponse de l\'appli', () {
      final a = lireReponseDecouverte(reponseDecouverte('PC-Antoine', 8765), '192.168.1.20');
      expect(a, isNotNull);
      expect(a!.hote, '192.168.1.20');
      expect(a.nom, 'PC-Antoine');
      expect(a.port, 8765);
    });

    test('lireReponseDecouverte : refuse tout le reste', () {
      expect(lireReponseDecouverte('bonjour', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"autre","port":1}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"reseaux","port":0}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"reseaux","port":70000}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('[1,2]', '10.0.0.2'), isNull);
    });

    test('nom absent : l\'adresse sert de nom, port absent : port par défaut', () {
      final a = lireReponseDecouverte('{"app":"reseaux"}', '10.0.0.7');
      expect(a!.nom, '10.0.0.7');
      expect(a.port, kPortSynchro);
    });

    test('un appareil qui attend est trouvé sans saisir son adresse (boucle locale)', () async {
      final srv = ServeurSynchro();
      await srv.demarrer(port: 0, portDecouverte: 48766);
      addTearDown(srv.arreter);
      expect(srv.decouvrable, isTrue);
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 900),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48766);
      expect(l, hasLength(1));
      expect(l.first.hote, '127.0.0.1');
      expect(l.first.port, srv.port);
    });

    test('personne n\'attend : liste vide, sans erreur', () async {
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 600),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48767);
      expect(l, isEmpty);
    });

    test('arrêter l\'attente coupe aussi la découverte', () async {
      final srv = ServeurSynchro();
      await srv.demarrer(port: 0, portDecouverte: 48768);
      await srv.arreter();
      expect(srv.decouvrable, isFalse);
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 600),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48768);
      expect(l, isEmpty);
    });
  });
}
