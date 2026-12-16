// V5 : ILS, vitesses apprises, suivi et placement des trains.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/calibrage.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/protocole.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/theme/theme.dart';

/// Ligne droite de six rails (222 mm) ; ILS au milieu de R1, R3 et R5
/// (tous les 444 mm). [coupure] : deux cantons, R1-R3 et R4-R6.
EditorController ligne({bool coupure = false}) {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 6; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  if (coupure) {
    l.coupures.add(Coupure('C1', const Emplacement.surRail('R4', 0, 1)));
    l.alimentations.add(Alimentation('A2', const Emplacement.surRail('R5', 0, 20)));
  }
  for (final (i, r) in ['R1', 'R3', 'R5'].indexed) {
    l.automatismes.points.add(PointDetecteur('D${i + 1}', 'ILS ${i + 1}', Emplacement.surRail(r, 0, 111)));
  }
  l.trains.addAll([TrainSimple('T1', nom: 'Rouge'), TrainSimple('T2', nom: 'Bleu')]);
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

class Banc {
  Banc(this.c) {
    s = SimSession(c,
        liaison: Liaison(periode: const Duration(hours: 1)), horloge: () => temps);
    for (final id in {...c.topo.sectionsAlimentees}) {
      s.commanderSection(id, pct: 50, avant: true);
    }
  }
  final EditorController c;
  late final SimSession s;
  DateTime temps = DateTime(2026);

  void attendre(int ms) {
    temps = temps.add(Duration(milliseconds: ms));
    s.avancerTrains();
  }

  void ils(String id, int ms) {
    s.signalerDetecteur(id, true, ms: ms);
    s.signalerDetecteur(id, false, ms: ms + 20);
  }

  TrainSimple train(String id) => c.layout.trains.firstWhere((t) => t.id == id);
}

void main() {
  test('parcours : ILS suivant dans les deux sens, section', () {
    final c = ligne();
    final v = c.planVoie;
    final suite = v.prochains(const PointVoie('R1', 0, 111), (_) => 0, nombre: 3);
    expect([for (final r in suite) r.ils], ['D2', 'D3']);
    expect(suite.first.distance, closeTo(444, 0.5));
    expect(v.prochains(const PointVoie('R5', 0, 111, -1), (_) => 0).first.ils, 'D2');
    expect(v.section(const PointVoie('R2', 0, 10)), isNotNull);
    final p = v.avancer(const PointVoie('R1', 0, 111), 500, (_) => 0);
    expect(p.rail, 'R3');
    expect(p.t, closeTo(167, 0.5));
  });

  test('calibrage : palier mesuré, puis extrapolation avec le seuil de démarrage', () {
    final t = TrainSimple('T1');
    expect(vitesseEstimee(t, 'D1>D2', 50), isNull);
    apprendre(t, 'D1>D2', 40, 100);
    expect(vitesseEstimee(t, 'D1>D2', 40), closeTo(100, 0.1));
    apprendre(t, 'D1>D2', 80, 300);
    expect(seuilDemarrage(t), closeTo(20, 0.1));
    expect(vitesseEstimee(t, 'D1>D2', 60), closeTo(200, 0.1));
    expect(vitesseEstimee(t, 'D2>D1', 60), closeTo(200, 0.1)); // tronçon inverse
    final relu = TrainSimple.fromJson(t.toJson());
    expect(relu.mesures['D1>D2']![80], closeTo(300, 0.1));
  });

  test('passage daté par la carte : vitesse du tronçon, position estimée, attente à l\'ILS', () {
    final b = Banc(ligne());
    b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
    b.ils('D1', 1000);
    b.ils('D2', 3000);
    final t = b.train('T1');
    expect(t.mesures['D1>D2']![50], closeTo(222, 0.5));
    expect(b.c.suivi.inconnus, isEmpty);
    b.attendre(1000); // 222 mm après D2 (R3 111) : R4 111
    expect(t.position!.rail, 'R4');
    expect(t.position!.t, closeTo(111, 1));
    b.attendre(10000);
    expect(t.position!.rail, 'R5'); // bloqué juste avant D3
    expect(t.position!.t, closeTo(109, 1));
    expect(b.c.suivi.etats['T1']!.incertain, isTrue);
    b.s.dispose();
  });

  test('train non identifié : calibré à part, puis attribué', () {
    final b = Banc(ligne());
    b.ils('D1', 1000);
    expect(b.c.suivi.inconnus.length, 1);
    expect(b.c.suivi.etats['?1']!.sensConnu, isFalse);
    b.ils('D2', 3000);
    expect(b.c.suivi.inconnus.single.mesures['D1>D2']![50], closeTo(222, 0.5));
    b.s.identifierTrain('?1', 'T1');
    expect(b.c.suivi.inconnus, isEmpty);
    expect(b.train('T1').position!.rail, 'R3');
    expect(b.train('T1').mesures['D1>D2']![50], closeTo(222, 0.5));
    b.s.dispose();
  });

  test('deux cantons : chaque ILS revient au bon train', () {
    final b = Banc(ligne(coupure: true));
    expect(b.c.topo.sectionsAlimentees.length, 2);
    b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
    b.s.placerTrain('T2', const PointVoie('R4', 0, 100));
    b.ils('D3', 1000);
    expect(b.train('T2').position!.rail, 'R5');
    expect(b.train('T1').position!.rail, 'R1');
    b.ils('D1', 1500);
    b.ils('D2', 2000);
    expect(b.train('T1').position!.rail, 'R3');
    expect(b.c.suivi.inconnus, isEmpty);
    b.s.dispose();
  });

  test('inversion : le train repart en arrière, intervalle non mesuré', () {
    final b = Banc(ligne());
    b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
    b.ils('D1', 1000);
    b.ils('D2', 3000);
    b.attendre(500);
    for (final id in {...b.c.topo.sectionsAlimentees}) {
      b.s.commanderSection(id, avant: false);
    }
    b.attendre(500);
    b.ils('D2', 4000);
    b.ils('D1', 6000);
    final t = b.train('T1');
    expect(t.position!.rail, 'R1');
    expect(t.mesures.containsKey('D2>D1'), isTrue); // D2 -> D1 mesuré après le repassage
    expect(t.mesures['D2>D1']![50], closeTo(222, 1));
    expect(b.c.suivi.inconnus, isEmpty);
    b.s.dispose();
  });

  test('protocole et croquis : ILS lus par interruption et datés', () {
    final m = lireMessage('ETAT DET D1 1 12345');
    expect((m.type, m.id, m.valeur, m.instant), (TypeMessage.detecteur, 'D1', 1, 12345));
    expect(lireMessage('ETAT DET D1 0').instant, isNull);

    final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 300});
    TrackDef def(String id) => id == 'd' ? droit : TrackDef.inconnu(id);
    for (final (carte, broche) in [('arduino_mega', 'D22'), ('arduino_uno', 'D4'), ('esp32', 'D32')]) {
      final l = Layout(id: 't', nom: 't');
      l.rails.add(RailInstance(id: 'R1', defId: 'd'));
      l.automatismes.points.add(PointDetecteur('D1', 'ILS', const Emplacement.surRail('R1', 0, 100)));
      l.cablage.composants.addAll([
        ComposantInstance(id: 'M', type: carte, nom: 'Carte'),
        ComposantInstance(id: 'I', type: 'detecteur_point', nom: 'ILS', params: {'detecteur': 'D1'}),
      ]);
      l.cablage.fils.addAll([
        Fil('W1', Borne.composant('M', broche), Borne.composant('I', 'A')),
        Fil('W2', Borne.composant('M', 'GND'), Borne.composant('I', 'B')),
      ]);
      final code = genererFirmware(l, def, calculerTopologie(l, def)).code;
      expect(code, contains('const int NB_DET = 1;'));
      expect(code, contains(carte == 'esp32' ? 'minuterieDet.attach_ms(1, lireDetecteurs);' : 'ISR(TIMER0_COMPA_vect)'));
      final nom = '${carte.split('_').last}_ils';
      Directory('build/croquis/$nom').createSync(recursive: true);
      File('build/croquis/$nom/$nom.ino').writeAsStringSync(code);
    }
  });

  test('V5.1 : KY-035 câblé en analogique par « Auto » et lu avec un seuil', () {
    final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 300});
    TrackDef def(String id) => id == 'd' ? droit : TrackDef.inconnu(id);
    for (final (carte, analogique) in [('arduino_mega', 'A0'), ('arduino_uno', 'A0'), ('esp32', 'D32')]) {
      final l = Layout(id: 't', nom: 't');
      l.rails.add(RailInstance(id: 'R1', defId: 'd'));
      l.automatismes.points.addAll([
        PointDetecteur('D1', 'Hall', const Emplacement.surRail('R1', 0, 100), hall: true),
        PointDetecteur('D2', 'ILS', const Emplacement.surRail('R1', 0, 200)),
      ]);
      l.cablage.composants.add(ComposantInstance(id: 'M', type: carte, nom: 'Carte'));
      final topo = calculerTopologie(l, def);
      final cable = autocabler(l, def, topo).cablage; // copie de travail
      l.cablage.composants
        ..clear()
        ..addAll(cable.composants);
      l.cablage.fils
        ..clear()
        ..addAll(cable.fils);
      final k = l.cablage.composants.singleWhere((k) => k.type == 'ky035');
      expect(l.cablage.fils.any((f) => f.touche(Borne.composant('M', analogique)) && f.touche(Borne.composant(k.id, 'S'))),
          isTrue);
      final r = genererFirmware(l, def, topo, nfc: true);
      expect(r.incompatibilites, isEmpty);
      expect(r.code, contains('const bool DET_HALL[NB_DET] = {true, false};'));
      expect(r.code, contains('analogRead(BROCHE_DET[i])'));
      final nom = '${carte.split('_').last}_hall';
      Directory('build/croquis/$nom').createSync(recursive: true);
      File('build/croquis/$nom/$nom.ino').writeAsStringSync(r.code);
    }
  });

  testWidgets('placer un train en touchant un rail, puis le voir dans le pilotage', (t) async {
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ligne();
    await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(body: SimulationView(c: c, plein: true, onPlein: (_) {}, onQuitter: () {}))));
    await t.pumpAndSettle();
    c.placement.value = 'T1';
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('bandeau-train')), findsOneWidget);
    final point = c.planVoie.pose(const PointVoie('R3', 0, 40))!.offset;
    final origine = t.getTopLeft(find.byType(SimulationView));
    await t.tapAt(origine + c.versEcran(point));
    await t.pump(const Duration(milliseconds: 400)); // délai du double toucher
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('sens-1')));
    await t.pumpAndSettle();
    expect(c.layout.trains.first.position?.rail, 'R3');
    expect(c.placement.value, isNull);

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-pilotage')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const ValueKey('onglets-pilotage')), matching: find.text('Trains')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('train-T1')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
