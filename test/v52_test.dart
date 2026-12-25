// V5.2 : mode auto, sons et profil en long.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/auto_trains.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/auto_ui.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/sons.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/view3d/profil.dart';

class FauxSonneur implements Sonneur {
  final List<Son> joues = [];
  @override
  void jouer(List<Son> sons, ReglagesSons r) => joues.addAll(sons);
  @override
  void taire() {}
  @override
  void dispose() {}
}

EditorController ligne({double montee = 0}) {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 6; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  if (montee != 0) l.rails[2].altitudes.addAll({0: 0, 1: montee});
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  for (final (i, r) in ['R1', 'R3', 'R5'].indexed) {
    l.automatismes.points.add(PointDetecteur('D${i + 1}', 'ILS ${i + 1}', Emplacement.surRail(r, 0, 111)));
  }
  l.automatismes.gares.add(Gare('G1', 'Lyon', const Emplacement.surRail('R5', 0, 111), detecteur: 'D3'));
  l.trains.add(TrainSimple('T1', nom: 'Rouge'));
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

void main() {
  test('pilote : arrêt, attente, redépart ; gare sautée ignorée', () {
    final r = ReglagesAuto()
      ..hasard = false // sinon l'arrêt en gare est tiré au sort (test instable)
      ..attente = 3
      ..accel = 50
      ..frein = 50;
    final p = PiloteAuto(r);
    p.etat('T1', puissanceActuelle: 40);
    r.train('T1').sauter.add('G2');
    expect(p.arriveDetecteur('T1', 'G2'), isFalse);
    expect(p.arriveDetecteur('T1', 'G1'), isTrue);
    const g = [GareVue('G1', avecDetecteur: true)];
    String? tic() => p.avancer('T1', 1, gares: g, distance: (_) => null);
    expect(tic(), 'arrivee');
    expect(p.etats['T1']!.pct, 0);
    expect(tic(), isNull);
    expect(tic(), isNull);
    expect(tic(), 'depart');
    tic();
    expect(p.etats['T1']!.pct, 40);
    expect(p.arriveDetecteur('T1', 'G1'), isFalse); // vient de partir
  });

  test('pilote : arrêt par position estimée', () {
    final p = PiloteAuto(ReglagesAuto()
      ..hasard = false
      ..frein = 20);
    p.etat('T1', puissanceActuelle: 40);
    const g = [GareVue('G1', avecDetecteur: false)];
    // Freinage : 100 mm/s × 2 s / 2 = 100 mm, plus 30 mm de marge.
    p.avancer('T1', 0.1, gares: g, distance: (_) => 500, vitesse: 100);
    expect(p.etats['T1']!.phase, PhaseAuto.roule);
    p.avancer('T1', 0.1, gares: g, distance: (_) => 120, vitesse: 100);
    expect(p.etats['T1']!.phase, PhaseAuto.freine);
  });

  test('horaires : heure fixe, par train, cadence', () {
    final r = ReglagesAuto();
    r.gare('G1')
      ..departs.addAll([const Depart(500), const Depart(490, 'T2')])
      ..cadence = 60
      ..decalage = 15;
    final p = PiloteAuto(r);
    expect(p.prochainDepart('T1', 'G1', 480), 495); // cadence 08:15
    expect(p.prochainDepart('T1', 'G1', 496), 500);
    expect(p.prochainDepart('T2', 'G1', 476), 490);
    expect(lireHeure('8:05'), 485);
    expect(ecrireHeure(1445), '00:05');
  });

  test('réglages enregistrés dans le plan', () {
    final a = Automatismes();
    a.auto
      ..horloge = true
      ..gare('G1').departs.add(const Depart(600, 'T1'));
    a.auto.train('T1').sauter.add('G1');
    a.sons
      ..modeleDepart = 'Départ {train}'
      ..libres.add(AnnonceLibre('x', 'y'));
    final b = Automatismes.fromJson(a.toJson());
    expect(b.auto.gares['G1']!.departs.single.minute, 600);
    expect(b.auto.trains['T1']!.sauter, {'G1'});
    expect(b.sons.modeleDepart, 'Départ {train}');
    expect(b.sons.libres.single.texte, 'y');
    expect(remplirAnnonce('{train} à {gare}', train: 'A', gare: 'B'), 'A à B');
  });

  test('carillon synthétisé : fichier WAV', () {
    for (final k in ['carillon']) {
      final w = synthetiser(k);
      expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
      expect(w.length, greaterThan(4000));
    }
  });

  test('session : arrêt en gare sur détecteur, annonce, redépart, reprise à la main', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = ligne();
    c.layout.automatismes.auto.hasard = false; // sinon l'arrêt en gare est tiré au sort
    final sons = FauxSonneur();
    var temps = DateTime(2026);
    final s = SimSession(c,
        liaison: Liaison(periode: const Duration(hours: 1)), horloge: () => temps, sonneur: sons);
    final sid = c.topo.sectionsAlimentees.single;
    s.commanderSection(sid, pct: 50, avant: true);
    s.placerTrain('T1', const PointVoie('R1', 0, 20));
    expect(s.demarrerAuto(), isNull);
    void attendre(double sec) {
      for (var i = 0; i < sec * 10; i++) {
        temps = temps.add(const Duration(milliseconds: 100));
        s.ticAuto();
      }
    }

    attendre(0.5);
    s.signalerDetecteur('D3', true, ms: 1000);
    s.signalerDetecteur('D3', false, ms: 1020);
    attendre(3);
    expect(s.section(sid).pct, 0);
    expect(sons.joues.any((x) => x.texte == 'Rouge entre en gare de Lyon.'), isTrue);
    attendre(12);
    expect(s.section(sid).pct, 50);
    s.commanderSection(sid, pct: 20);
    expect(s.pilote!.etats['T1']!.phase, PhaseAuto.manuel);
    attendre(1);
    expect(s.section(sid).pct, 20);
    s.toutArreter();
    expect(s.modeAuto, isFalse);
    s.dispose();
  });

  test('profil : plus d\'angle aux jonctions d\'une rampe', () {
    final c = ligne(montee: 20);
    c.layout.rails[3].altitudes.addAll({0: 20, 1: 20});
    final p = ProfilZ(c.layout, c.def, c.topo);
    final r2 = c.layout.rails[1], r3 = c.layout.rails[2];
    expect(p.z(r2, 0, 222), closeTo(p.z(r3, 0, 0), 0.001)); // continu
    final avant = p.z(r2, 0, 222) - p.z(r2, 0, 221);
    final apres = p.z(r3, 0, 1) - p.z(r3, 0, 0);
    expect((apres - avant).abs(), lessThan(0.01)); // même pente
    expect(p.z(r3, 0, 111), closeTo(10, 0.001));
  });

  testWidgets('écran Mode auto : les trois onglets', (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ligne();
    final s = SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), sonneur: FauxSonneur());
    await t.pumpWidget(MaterialApp(theme: construireTheme(Brightness.light), home: EcranAuto(session: s)));
    for (final onglet in ['Gares', 'Trains']) {
      await t.tap(find.text(onglet));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });
}
