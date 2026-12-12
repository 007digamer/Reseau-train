// Avertissements : gravités et éléments visés, liste groupée, et saut vers
// l'onglet concerné avec mise en évidence.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/cablage/cablage_view.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/alertes.dart';
import 'package:reseaux/logic/alertes_collecte.dart';
import 'package:reseaux/logic/cablage_validation.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/screens/alertes_ui.dart';
import 'package:reseaux/screens/projet_screen.dart';
import 'package:reseaux/theme/theme.dart';

Catalogue catalogue() => Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);

Layout plan() {
  final l = Layout(id: 't', nom: 't');
  l.rails.add(RailInstance(id: 'R1', defId: 'type_disparu', x: 300, y: 300, cap: 0, niveau: 0));
  l.cablage.composants.add(ComposantInstance(id: 'K1', type: 'arduino_mega', nom: 'Mega'));
  return l;
}

void main() {
  test('message de câblage : élément cité retrouvé sans confusion d\'identifiants', () {
    final l = plan()..rails.add(RailInstance(id: 'R12', defId: 'type_disparu', x: 0, y: 0, cap: 0, niveau: 0));
    final a = alerteCablage(l, const Probleme(Gravite.info, 'Aiguillage R12 : non câblé (non pilotable)'));
    expect(a.rails, ['R12']);
    expect(a.surCablage, isTrue);
    expect(alerteCablage(l, const Probleme(Gravite.info, 'Mega : aucun fil')).composant, 'K1');
  });

  test('collecte : erreurs d\'abord, section non alimentée rattachée à ses rails', () {
    final c = EditorController(catalogue: catalogue(), layout: plan());
    final a = collecterAlertes(c.layout, c.def, c.topo, c.courant);
    expect(a.first.gravite, Gravite.erreur);
    expect(a.first.rails, ['R1']);
    for (var i = 1; i < a.length; i++) {
      expect(a[i].gravite.index, greaterThanOrEqualTo(a[i - 1].gravite.index));
    }
    expect(a.any((x) => x.groupe == GroupeAlerte.cablage && x.composant == 'K1'), isTrue);
  });

  testWidgets('toucher un avertissement : bon onglet, élément mis en évidence', (t) async {
    t.view.physicalSize = const Size(1280, 960); // la barre d'outils compte 3 outils de plus (V4.6)
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final l = plan();
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light), home: ProjetScreen(layout: l, catalogue: catalogue())));
    await t.pumpAndSettle();

    Future<void> ouvrirListe() async {
      await t.tap(find.byType(IconeAlertes).first);
      await t.pumpAndSettle();
      expect(find.byType(ListeAlertes), findsOneWidget);
    }

    await ouvrirListe();
    final liste = t.widget<ListeAlertes>(find.byType(ListeAlertes)).alertes;
    expect(liste.first.gravite, Gravite.erreur);
    expect(liste.map((a) => a.groupe).toSet(), containsAll([GroupeAlerte.voie, GroupeAlerte.cablage]));
    expect(find.textContaining('Voie ('), findsOneWidget);

    // Câblage : on arrive dans la vue câblage.
    final cible = find.text('Mega : aucun fil');
    await t.scrollUntilVisible(cible, 80, scrollable: find.descendant(of: find.byType(ListeAlertes), matching: find.byType(Scrollable)));
    await t.tap(cible);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CablageView), findsOneWidget);
    expect(find.byKey(const ValueKey('bandeau-alerte')), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('bandeau-alerte')), findsNothing);

    // Voie : retour à la conception.
    await ouvrirListe();
    await t.tap(find.textContaining('introuvable'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CablageView), findsNothing);
    expect(find.byKey(const ValueKey('bandeau-alerte')), findsOneWidget);
    await t.pumpAndSettle();
  });

  testWidgets('V3.2 : ongletInitial = 1 ouvre directement la Simulation', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: ProjetScreen(layout: plan(), catalogue: catalogue(), ongletInitial: 1)));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.widgetList<IndexedStack>(find.byType(IndexedStack)).any((w) => w.index == 1 && w.children.length == 3), isTrue);
  });
}
