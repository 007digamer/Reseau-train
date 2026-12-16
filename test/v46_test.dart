// V4.6 : feux, cantons, itinéraires, montage, matériel, PING, surlignage.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/cablage_validation.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/montage.dart';
import 'package:reseaux/logic/protocole.dart';
import 'package:reseaux/logic/signalisation.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/screens/debug_flottant.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/screens/test_materiel.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/nfc.dart';
import 'package:reseaux/services/reglages.dart';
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

/// Deux voies (rails de contact R1 et R2) et [aiguillages] aiguillages.
EditorController plan({int aiguillages = 2, int feux = 0}) {
  final l = Layout.nouveau('t', 't');
  l.rails
    ..add(RailInstance(id: 'R1', defId: 'jouef_contact', x: 100, y: 100))
    ..add(RailInstance(id: 'R2', defId: 'jouef_contact', x: 100, y: 300));
  for (var i = 0; i < aiguillages; i++) {
    l.rails.add(RailInstance(id: 'R${i + 3}', defId: 'jouef_aig_g', x: 100.0 + 300 * i, y: 600));
  }
  l.alimentations
    ..add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)))
    ..add(Alimentation('A2', const Emplacement.surRail('R2', 0, 20)));
  for (var i = 1; i <= feux; i++) {
    l.automatismes.feux.add(Feu('F$i', 'Feu $i', const Emplacement.surRail('R1', 0, 50)));
  }
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

void cabler(EditorController c) {
  final r = autocabler(c.layout, c.def, c.topo);
  expect(r.impossibles, isEmpty);
  c.appliquer(() {
    c.layout.cablage.composants
      ..clear()
      ..addAll(r.cablage.composants);
    c.layout.cablage.fils
      ..clear()
      ..addAll(r.cablage.fils);
  });
}

(String, String) lignes(EditorController c) =>
    (c.topo.sectionParAlim['A1']!, c.topo.sectionParAlim['A2']!);

Future<(Faux, Liaison)> connectee() async {
  final faux = Faux();
  final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
  await l.connecter();
  faux.ctl.add('PRET Reseaux 3\n');
  return (faux, l);
}

void main() {
  test('feux : rouge, orange, vert', () {
    final a = Automatismes(feux: [
      Feu('F1', 'F1', const Emplacement.surRail('R1', 0, 0), detecteurs: {'R1'}, ralentir: {'R3': 1}, suivant: 'F2'),
      Feu('F2', 'F2', const Emplacement.surRail('R2', 0, 0), exige: {'R4': 0}),
    ]);
    final etats = {'R3': 0, 'R4': 0};
    final o = Occupation();
    CouleurFeu f1() => couleurFeu(a, a.feux.first, etatAig: (r) => etats[r] ?? 0, occupation: o);
    expect(f1(), CouleurFeu.vert);
    etats['R3'] = 1;
    expect(f1(), CouleurFeu.orange);
    etats['R3'] = 0;
    etats['R4'] = 1; // le feu suivant passe au rouge
    expect(f1(), CouleurFeu.orange);
    o.detecteurs.add('R1');
    expect(f1(), CouleurFeu.rouge);
  });

  test('anti-collision : section coupée puis rétablie, détecteurs de la carte', () async {
    final c = plan();
    final (a, b) = lignes(c);
    c.layout.automatismes
      ..antiCollision = true
      ..cantons.addAll([
        Canton(a, detecteurs: {'R1'}, suites: [Suite(b)]),
        Canton(b, detecteurs: {'R2'}, parImpulsion: false),
      ]);
    final (faux, liaison) = await connectee();
    final s = SimSession(c, liaison: liaison);
    s.commanderSection(a, pct: 50);
    expect(faux.envoye.last, 'SEC $a 50 A');
    faux.ctl.add('ETAT DET R2 1\n');
    await Future<void>.delayed(Duration.zero);
    expect(s.retenue(a), isTrue);
    expect(faux.envoye.last, 'SEC $a 0 A');
    s.commanderSection(a, pct: 60); // consigne gardée, pas envoyée
    expect(faux.envoye.last, 'SEC $a 0 A');
    faux.ctl.add('ETAT DET R2 0\n');
    await Future<void>.delayed(Duration.zero);
    expect(s.retenue(a), isFalse);
    expect(faux.envoye.last, 'SEC $a 60 A');
    s.dispose();
    await liaison.deconnecter();
  });

  test('canton à impulsion : libéré au passage dans le suivant', () {
    final a = Automatismes(cantons: [
      Canton('S1', detecteurs: {'R1'}, suites: [Suite('S2', {'R3': 0})]),
      Canton('S2', detecteurs: {'R2'}),
    ]);
    final o = Occupation();
    o.detecteur(a, 'R1', true, (_) => 0);
    o.detecteur(a, 'R1', false, (_) => 0);
    expect(o.occupe(a, 'S1'), isTrue);
    o.detecteur(a, 'R2', true, (_) => 0);
    expect(o.occupe(a, 'S1'), isFalse);
    expect(o.occupe(a, 'S2'), isTrue);
    expect(cantonSuivant(a, 'S1', (_) => 1), isNull);
    expect(cantonSuivant(a, 'S2', (_) => 0, avant: false), 'S1');
  });

  test('itinéraire : aiguillages commandés dans l\'ordre, refus si non câblé', () async {
    final c = plan();
    cabler(c);
    final (faux, liaison) = await connectee();
    final s = SimSession(c, liaison: liaison);
    final it = Itineraire('I1', 'Gare', {'R3': 1, 'R4': 1, 'R99': 0});
    final refus = await s.lancerItineraire(it, pause: Duration.zero);
    expect(refus.single, contains('R99'));
    expect(faux.envoye.where((x) => x.startsWith('AIG')), ['AIG R3 1', 'AIG R4 1']);
    expect(s.itineraireEnCours, isNull);
    s.dispose();
    await liaison.deconnecter();
  });

  test('câblage auto des feux, croquis, montage, matériel, enregistrement', () {
    for (final (nb, extension) in [(1, false), (12, true)]) {
      final c = plan(aiguillages: 0, feux: nb);
      cabler(c);
      final m = c.materiel;
      expect(m.feux.length, nb);
      expect(m.feux.values.every((v) => v.every((x) => x != null)), isTrue);
      expect(c.layout.cablage.composants.any((k) => k.type == 'ext_74hc595'), extension);
      expect(validerCablage(c.layout, c.def, c.topo).where((p) => p.niveau == Gravite.erreur), isEmpty);
      final code = genererFirmware(c.layout, c.def, c.topo, nfc: true, pont: true).code;
      expect(code, contains('const int NB_FEU = $nb;'));
      expect(code, contains('const int NB_DET = 2;'));
      expect(code.contains('ecrireRegistres'), extension);
      final carte = c.layout.cablage.composants.firstWhere((k) => k.def?.estCarte ?? false).type;
      final prefixe = carte == 'arduino_uno' ? 'uno' : 'mega';
      Directory('build/croquis/${prefixe}_feux$nb').createSync(recursive: true);
      File('build/croquis/${prefixe}_feux$nb/${prefixe}_feux$nb.ino').writeAsStringSync(code);

      final etapes = etapesMontage(c.layout, c.def);
      expect(etapes.length, c.layout.cablage.fils.length);
      etapes.first.fil.monte = true;
      final relu = Layout.fromJson(c.layout.toJson());
      expect(relu.cablage.fils.where((f) => f.monte).length, 1);
      expect(relu.automatismes.feux.length, nb);
      final blocs = listeMateriel(c.layout, c.def, c.topo,
          (b) => positionBorneMontage(c.layout, c.def, b, c.poseEmplacement));
      expect(blocs.map((b) => b.titre).join(), contains('Fil'));
    }
  });

  test('détecteur annoncé par la carte', () {
    final m = lireMessage('ETAT DET R1 1');
    expect((m.type, m.id, m.valeur), (TypeMessage.detecteur, 'R1', 1));
  });

  test('PING : espacé au repos, régulier quand un train roule', () async {
    final faux = Faux();
    final l = Liaison(fabrique: (_) => faux, periode: const Duration(milliseconds: 20));
    await l.connecter();
    faux.ctl.add('PRET Reseaux 3\n');
    Future<int> pings() async {
      faux.envoye.clear();
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        faux.ctl.add('OK\n');
      }
      return faux.envoye.where((x) => x == 'PING').length;
    }

    final repos = await pings();
    l.envoyer('SEC S1 40 A');
    final roule = await pings();
    expect(repos, lessThan(7));
    expect(roule, greaterThan(repos * 2));
    await l.deconnecter();
  });

  testWidgets('surlignage désactivable et panneau des automatismes', (t) async {
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(() => selectionLignes.value = true);
    final c = plan(feux: 1);
    cabler(c);
    final (a, _) = lignes(c);
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(body: SimulationView(c: c, plein: true, onPlein: (_) {}, onQuitter: () {}))));
    await t.pumpAndSettle();
    c.isolerLigne(a);
    await t.tap(find.byKey(const ValueKey('ligne-selection')));
    await t.pumpAndSettle();
    expect(c.ligneIsolee, isNull);
    c.isolerLigne(a);
    expect(c.ligneIsolee, isNull);
    expect(find.byKey(const ValueKey('ligne-toutes')), findsNothing);

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-pilotage')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const ValueKey('onglets-pilotage')), matching: find.text('Réseau')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('anti-collision')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('onglets-pilotage')), matching: find.text('Carte')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('test-materiel')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('test-materiel')));
    await t.pumpAndSettle();
    expect(find.byType(TestMateriel), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ko-aig:R3:0')));
    await t.pumpAndSettle();
    expect(c.layout.automatismes.tests['aig:R3:0'], 'ko');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  test('Conception : poser un feu, une gare et un détecteur, puis les retirer', () {
    final c = plan(aiguillages: 0);
    // Endroits distants des marqueurs existants (alimentations comprises) : un marqueur
    // proche serait sélectionné au lieu d'en poser un autre.
    for (final (m, x, y) in [
      (ModeEdition.feu, 184.0, 300.0),
      (ModeEdition.gare, 184.0, 100.0),
      (ModeEdition.detecteur, 243.0, 100.0)
    ]) {
      c.changerMode(m);
      c.tap(c.versEcran(Offset(x, y)));
    }
    final a = c.layout.automatismes;
    expect((a.feux.length, a.gares.length, a.points.length), (1, 1, 1));
    expect(c.sectionDe(a.gares.first.pos), lignes(c).$1);
    final relu = Layout.fromJson(c.layout.toJson()).automatismes;
    expect((relu.feux.length, relu.gares.length, relu.points.length), (1, 1, 1));
    expect(relu.points.first.id, a.points.first.id);
    // Les rails retirés emportent leurs marqueurs.
    c.changerMode(ModeEdition.selection);
    c.selection.addAll(['R1', 'R2']);
    c.supprimer();
    expect((a.feux.length, a.gares.length, a.points.length), (0, 0, 0));
  });

  test('détecteur posé : câblé comme un bouton, annoncé au croquis, arrête la gare', () async {
    final c = plan(aiguillages: 0);
    final (a, _) = lignes(c);
    c.layout.automatismes
      ..points.add(PointDetecteur('D1', 'Entrée gare', const Emplacement.surRail('R1', 0, 100)))
      ..gares.add(Gare('G1', 'Gare', const Emplacement.surRail('R1', 0, 20), detecteur: 'D1'));
    cabler(c);
    expect(c.materiel.detecteurs.keys, contains('D1'));
    final code = genererFirmware(c.layout, c.def, c.topo).code;
    expect(code, contains('"D1"'));
    // Annotation du câblage en tête du croquis.
    expect(code, contains('===== CÂBLAGE'));
    expect(code.indexOf('===== CÂBLAGE'), lessThan(code.indexOf('#include <Arduino.h>')));
    expect(RegExp(r'^//   .* → .*$', multiLine: true).allMatches(code).length, c.layout.cablage.fils.length);

    final (faux, liaison) = await connectee();
    final s = SimSession(c, liaison: liaison);
    s.commanderSection(a, pct: 50);
    expect(faux.envoye.last, 'SEC $a 50 A');
    faux.ctl.add('ETAT DET D1 1\n');
    await Future<void>.delayed(Duration.zero);
    expect(faux.envoye.last, 'SEC $a 0 A');
    s.dispose();
    await liaison.deconnecter();
  });

  testWidgets('débogage flottant : suit le doigt sans retard', (t) async {
    addTearDown(() => debugVisible.value = false);
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light), builder: coucheDebug, home: const Scaffold(body: SizedBox())));
    debugVisible.value = true;
    await t.pumpAndSettle();
    final avant = t.getTopLeft(find.byKey(const ValueKey('debug-liaison')));
    final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('debug-entete'))) - const Offset(150, 0));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-6, -4)); // plusieurs événements entre deux rendus
    }
    await g.up();
    await t.pumpAndSettle();
    final apres = t.getTopLeft(find.byKey(const ValueKey('debug-liaison')));
    expect(apres - avant, const Offset(-60, -40));
  });
}
