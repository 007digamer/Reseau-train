// V6.8 : voie de garage (arrêt doux), courant masqué par défaut.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/garage.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/sons.dart';

class _Muet implements Sonneur {
  @override
  void jouer(List<Son> sons, ReglagesSons r) {}
  @override
  void taire() {}
  @override
  void dispose() {}
}

/// Sept droits (voie principale), une coupure, puis trois droits en cul-de-sac.
EditorController _reseau() {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 10; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  final droit = EditorController(catalogue: cat, layout: Layout.nouveau('x', 'x')).def('jouef_droit');
  l.coupures.add(Coupure('C1', Emplacement.jonction('R8', droit.chemins.first.de)));
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  l.alimentations.add(Alimentation('A2', const Emplacement.surRail('R9', 0, 20)));
  l.trains.add(TrainSimple('T1', nom: 'Rouge')..mesures['a>b'] = {50: 200.0});
  return EditorController(catalogue: cat, layout: l);
}

String _section(EditorController c, String rail) => c.layout.sections.firstWhere((s) => s.rails.contains(rail)).id;

void main() {
  test('courant (+ / −) masqué par défaut', () {
    expect(_reseau().afficherCourant, isFalse);
  });

  test('voie de garage : détectée, forçable et enregistrée', () {
    final c = _reseau();
    final garage = _section(c, 'R9'), ligne = _section(c, 'R1');
    expect(garageDetecte(c.topo, garage), isTrue);
    expect(garageDetecte(c.topo, ligne), isFalse, reason: 'plus de 1,5 m');
    c.layout.automatismes.garages[garage] = false;
    expect(estVoieDeGarage(c.layout, c.topo, garage), isFalse);
    final relu = Automatismes.fromJson(c.layout.automatismes.toJson());
    expect(relu.garages, {garage: false});
  });

  test('un train qui entre est arrêté en douceur, puis peut ressortir', () {
    final c = _reseau();
    var h = DateTime(2026, 12, 29, 12);
    final s = SimSession(c,
        liaison: Liaison(periode: const Duration(hours: 1)), horloge: () => h, sonneur: _Muet());
    addTearDown(s.dispose);
    final garage = _section(c, 'R9'), ligne = _section(c, 'R1');
    s.placerTrain('T1', const PointVoie('R6', 0, 100));
    s.commanderSection(ligne, pct: 50);
    s.commanderSection(garage, pct: 50);
    void attendre(int ms) {
      for (var i = 0; i < ms ~/ 100; i++) {
        h = h.add(const Duration(milliseconds: 100));
        s.avancerTrains();
      }
    }

    var n = 0;
    while (s.arretGarage(garage) == null && n++ < 100) {
      attendre(100);
    }
    expect(s.arretGarage(garage), isNotNull);
    attendre(1500);
    final milieu = s.alimSection(garage).pct;
    expect(milieu, greaterThan(0));
    expect(milieu, lessThan(50));
    attendre(2000);
    expect(s.garageArrete(garage), isTrue);
    expect(s.alimSection(garage).pct, 0);
    expect(s.section(garage).pct, 0, reason: 'en manuel, le curseur revient à zéro');
    final arret = c.layout.trains.first.position!;
    expect(['R8', 'R9', 'R10'], contains(arret.rail));
    // Relancer vers le fond : toujours bloqué.
    s.commanderSection(garage, pct: 50);
    attendre(500);
    expect(s.alimSection(garage).pct, 0);
    // Inverser le sens : la limite est levée.
    s.commanderSection(garage, avant: false);
    attendre(200);
    expect(s.arretGarage(garage), isNull);
    expect(s.alimSection(garage).pct, 50);
  });
}
