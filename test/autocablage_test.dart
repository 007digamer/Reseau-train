// V4.5 : câblage automatique (moteur et bouton).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/cablage/cablage_view.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/cablage_validation.dart';
import 'package:reseaux/logic/reseau_electrique.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/theme/theme.dart';

EditorController controleur(Layout l) => EditorController(
    catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
    layout: l);

/// Plan : un rail de contact alimenté, [aiguillages] aiguillages et, si
/// [complet], une plaque, des lampes et un bouton.
EditorController plan({int aiguillages = 1, bool complet = false}) {
  final l = Layout.nouveau('t', 't');
  l.rails.add(RailInstance(id: 'R1', defId: 'jouef_contact', x: 100, y: 100));
  for (var i = 0; i < aiguillages; i++) {
    l.rails.add(RailInstance(id: 'R${i + 2}', defId: 'jouef_aig_g', x: 100.0 + 300 * i, y: 500));
  }
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  if (complet) {
    l.rails.add(RailInstance(id: 'R90', defId: 'jouef_r070', x: 900, y: 900));
    l.cablage.composants.addAll([
      ComposantInstance(id: 'K1', type: 'led', nom: 'LED'),
      ComposantInstance(id: 'K2', type: 'ampoule', nom: 'Ampoule', x: 200),
      ComposantInstance(id: 'K3', type: 'bouton', nom: 'Bouton', x: 400),
    ]);
  }
  return controleur(l);
}

ResultatAutocablage auto(EditorController c, {bool tout = false}) =>
    autocabler(c.layout, c.def, c.topo, toutRecabler: tout);

void appliquer(EditorController c, ResultatAutocablage r) => c.appliquer(() {
      c.layout.cablage.composants
        ..clear()
        ..addAll(r.cablage.composants);
      c.layout.cablage.fils
        ..clear()
        ..addAll(r.cablage.fils);
    });

Materiel materiel(EditorController c) => deduireMateriel(c.layout, c.def, c.topo);

List<String> defauts(EditorController c) => [
      for (final p in validerCablage(c.layout, c.def, c.topo))
        if (p.niveau != Gravite.info) p.texte
    ];

List<ComposantInstance> deType(EditorController c, String type) =>
    c.layout.cablage.composants.where((k) => k.type == type).toList();

void main() {
  test('plan complet : tout est commandé, sans erreur, puis plus rien à faire', () {
    final c = plan(aiguillages: 2, complet: true);
    final r = auto(c);
    expect(c.layout.cablage.fils, isEmpty, reason: 'le plan n\'est pas modifié avant application');
    expect(r.impossibles, isEmpty);
    appliquer(c, r);
    final m = materiel(c);
    expect(m.sections.length, 1);
    expect(m.aiguillages.keys, containsAll(['R2', 'R3']));
    expect(m.aiguillages['R2']!.every((s) => s?.pin != null), isTrue);
    expect(m.plaques.keys, ['R90']);
    expect(m.detecteurs.keys, ['R1']);
    expect(m.lumieres.keys, containsAll(['K1', 'K2']));
    expect(m.boutons.keys, ['K3']);
    expect(defauts(c), isEmpty);
    expect(deType(c, 'alim_12v').length, 1);
    expect(deType(c, 'alim_16vac').length, 1);
    expect(auto(c).rienAFaire, isTrue);
  });

  test('Uno si tout y tient, Mega sinon', () {
    final petit = plan();
    appliquer(petit, auto(petit));
    expect(deType(petit, 'arduino_uno').length, 1);
    final grand = plan(aiguillages: 10);
    final r = auto(grand);
    expect(r.impossibles, isEmpty);
    appliquer(grand, r);
    expect(deType(grand, 'arduino_mega').length, 1);
    expect(deType(grand, 'arduino_uno'), isEmpty);
    expect(materiel(grand).aiguillages.length, 10);
    expect(defauts(grand), isEmpty);
  });

  test('Uno déjà posé et trop petit : aucun aiguillage câblé à moitié', () {
    final c = plan(aiguillages: 10);
    c.layout.cablage.composants.add(ComposantInstance(id: 'K1', type: 'arduino_uno', nom: 'Uno'));
    final r = auto(c);
    expect(r.impossibles.any((t) => t.contains('plus de broche')), isTrue);
    appliquer(c, r);
    for (final etats in materiel(c).aiguillages.values) {
      expect(etats.every((s) => s?.pin != null), isTrue);
    }
    // Broches du lecteur NFC et de la liaison série laissées libres.
    for (final b in ['D0', 'D1', 'D2', 'D3', 'A4', 'A5']) {
      expect(c.layout.cablage.filsDe(Borne.composant('K1', b)), isEmpty);
    }
  });

  test('ESP32 : relais sur 3V3, pas de GPIO12', () {
    final c = plan();
    c.layout.carteCible = 'esp32';
    appliquer(c, auto(c));
    final esp = deType(c, 'esp32').single;
    expect(c.layout.cablage.filsDe(Borne.composant(esp.id, 'D12')), isEmpty);
    expect(c.layout.cablage.filsDe(Borne.composant(esp.id, '3V3')), isNotEmpty);
    expect(materiel(c).aiguillages.length, 1);
    expect(validerCablage(c.layout, c.def, c.topo).where((p) => p.niveau == Gravite.erreur), isEmpty);
  });

  test('compléter garde les fils posés ; tout recâbler les remplace', () {
    final c = plan();
    c.layout.cablage.composants.add(ComposantInstance(id: 'K9', type: 'l298n', nom: 'Pont'));
    // Posé à la main : voie sur le canal B, polarité à respecter.
    c.layout.cablage.fils.addAll([
      Fil('W1', const Borne.alimentation('A1', 'g'), const Borne.composant('K9', 'OUT3')),
      Fil('W2', const Borne.alimentation('A1', 'd'), const Borne.composant('K9', 'OUT4')),
    ]);
    appliquer(c, auto(c));
    expect(c.layout.cablage.fils.where((f) => f.id == 'W1' || f.id == 'W2').length, 2);
    expect(deType(c, 'l298n').length, 1);
    expect(materiel(c).sections.length, 1);
    expect(defauts(c), isEmpty);

    final n = c.layout.cablage.fils.length;
    final r = auto(c, tout: true);
    expect(r.filsRetires, n);
    appliquer(c, r);
    expect(deType(c, 'l298n').length, 1);
    expect(materiel(c).sections.length, 1);
    expect(defauts(c), isEmpty);
  });

  testWidgets('bouton Auto : aperçu, appliquer, annuler', (t) async {
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = plan();
    await t.pumpWidget(
        MaterialApp(theme: construireTheme(Brightness.light), home: Scaffold(body: CablageView(c: c))));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('cablage-auto')));
    await t.pumpAndSettle();
    expect(find.text('Aperçu du câblage automatique'), findsOneWidget);
    await t.tap(find.text('Appliquer'));
    await t.pumpAndSettle();
    expect(c.layout.cablage.fils, isNotEmpty);

    // Des fils existent : le choix est demandé.
    await t.tap(find.byKey(const ValueKey('cablage-auto')));
    await t.pumpAndSettle();
    expect(find.text('Garder et compléter'), findsOneWidget);
    expect(find.text('Tout recâbler'), findsOneWidget);
    await t.tap(find.text('Annuler').last);
    await t.pumpAndSettle();

    c.annuler();
    await t.pumpAndSettle();
    expect(c.layout.cablage.fils, isEmpty);
    expect(c.layout.cablage.composants, isEmpty);
    expect(t.takeException(), isNull);
  });
}
