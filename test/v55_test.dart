// V5.5 : bugs d'interface, 3D des trains, sons sur la carte, vitesses moyennes.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/calibrage.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/pistes_son.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/horaires.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/auto_ui.dart';
import 'package:reseaux/screens/sons_ui.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/view3d/scene3d.dart';

import 'v52_test.dart' show FauxSonneur, ligne;

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  def(String id) => cat.parId[id]!;

  testWidgets('mode auto : gares et trains dépliés sans erreur (plus de case grise)', (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ligne();
    final s = SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), sonneur: FauxSonneur());
    await t.pumpWidget(MaterialApp(theme: construireTheme(Brightness.light), home: EcranAuto(session: s)));
    expect(find.text('Sons'), findsNothing);
    await t.tap(find.text('Gares'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lyon'));
    await t.pumpAndSettle();
    expect(find.text('Les trains s\'arrêtent ici'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Trains'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rouge'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('écran Sons : sortie carte, pistes, annonce libre', (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ligne();
    final faux = FauxSonneur();
    await t.pumpWidget(MaterialApp(theme: construireTheme(Brightness.light), home: EcranSons(c: c, sonneur: faux)));
    expect(find.byKey(const ValueKey('piste-2')), findsNothing);
    await t.tap(find.text('Carte (MP3)'));
    await t.pumpAndSettle();
    expect(c.layout.automatismes.sons.sortie, 'carte');
    expect(find.byKey(const ValueKey('piste-1')), findsOneWidget);
    await t.tap(find.text('Libres'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('nouvelle-annonce')));
    await t.pumpAndSettle();
    expect(c.layout.automatismes.sons.libres, hasLength(1));
    for (final onglet in ['Gares', 'Trains', 'Général']) {
      await t.tap(find.text(onglet));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    final b = Automatismes.fromJson(c.layout.automatismes.toJson());
    expect(b.sons.sortie, 'carte');
    expect(b.sons.volumeCarte, 20);
  });

  test('pistes MP3 : carillon, deux par gare, puis annonces libres', () {
    final c = ligne();
    c.layout.automatismes.sons.libres.add(AnnonceLibre('x', 'y'));
    final p = pistesCarte(c.layout);
    expect(p.first.fichier, '0001.mp3');
    expect(p.length, 1 + 2 * c.layout.automatismes.gares.length + 1);
    expect(pisteGare(c.layout, 'G1', depart: false), 2);
    expect(pisteGare(c.layout, 'G1', depart: true), 3);
    expect(pisteLibre(c.layout, 0), p.last.numero);
  });

  test('vitesses moyennes par palier, en km/h à l\'échelle', () {
    final t = TrainSimple('T1');
    apprendre(t, 'D1>D2', 40, 100);
    apprendre(t, 'D2>D3', 40, 200);
    final v = vitessesMoyennes(t);
    expect(v.single.$1, 40);
    expect(v.single.$2, closeTo(150, 0.1));
    expect(kmhEchelle(100), closeTo(31.3, 0.1));
  });

  test('croquis avec lecteur MP3 (Uno, Mega, ESP32)', () {
    for (final carte in ['arduino_uno', 'arduino_mega', 'esp32']) {
      final l = Layout(id: 't', nom: 't')
        ..rails.add(RailInstance(id: 'R1', defId: 'jouef_droit'))
        ..cablage.composants.add(ComposantInstance(id: 'M', type: carte, nom: 'Carte'));
      l.automatismes.sons.sortie = 'les_deux';
      l.cablage = autocabler(l, def, calculerTopologie(l, def)).cablage;
      expect(l.cablage.composants.any((k) => k.type == 'dfplayer'), isTrue, reason: carte);
      final r = genererFirmware(l, def, calculerTopologie(l, def), nfc: false);
      expect(r.incompatibilites, isEmpty, reason: carte);
      expect(r.code, contains('void son(int piste, int volume)'));
      expect(r.code, contains('strcmp(cmd, "SON")'));
      final nom = '${carte.split('_').last}_mp3';
      Directory('build/croquis/$nom').createSync(recursive: true);
      File('build/croquis/$nom/$nom.ino').writeAsStringSync(r.code);
    }
  });

  test('3D : la rame suit la voie, feux dessinés', () {
    final c = ligne();
    final s = SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), sonneur: FauxSonneur());
    s.placerTrain('T1', const PointVoie('R3', 0, 111));
    final t = c.layout.trains.first;
    final rails = {for (final r in c.layout.rails) r.id: r};
    final pts = pointsRame(c.layout, rails, c.def, c.planVoie, s.etatRail, t, 1, null);
    expect(pts.length, greaterThan(2));
    // Tous les points sont sur le rail y = 200 (voie droite).
    for (final p in pts) {
      expect(p[2], closeTo(200, 30));
    }
    final m = construireTrains(c.layout, c.def, 1, trains: c.layout.trains, voie: c.planVoie, etat: s.etatRail);
    expect(m.toString(), isNotEmpty);
    s.dispose();
  });
}
