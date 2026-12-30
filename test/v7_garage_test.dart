// V7 : voie de garage sur relais, coupée au repos.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/garage.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/reseau_electrique.dart';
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

/// Sept droits (ligne), une coupure simple, puis trois droits en cul-de-sac.
EditorController _reseau({String polariteGarage = 'g'}) {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 10; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  final droit = EditorController(catalogue: cat, layout: Layout.nouveau('x', 'x')).def('jouef_droit');
  l.coupures.add(Coupure('C1', Emplacement.jonction('R8', droit.chemins.first.de), type: 'simple'));
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  l.alimentations.add(Alimentation('A2', const Emplacement.surRail('R9', 0, 20), polarite: polariteGarage));
  l.trains.add(TrainSimple('T1', nom: 'Rouge')..mesures['a>b'] = {50: 200.0});
  return EditorController(catalogue: cat, layout: l);
}

String _section(EditorController c, String rail) => c.layout.sections.firstWhere((s) => s.rails.contains(rail)).id;

SimSession _session(EditorController c, DateTime Function() horloge) {
  final s = SimSession(c,
      liaison: Liaison(periode: const Duration(hours: 1)), horloge: horloge, sonneur: _Muet());
  addTearDown(s.dispose);
  s.c.layout.automatismes.conduite.progressive = false;
  return s;
}

void main() {
  test('la ligne du garage est la section voisine', () {
    final c = _reseau();
    final garage = _section(c, 'R9'), ligne = _section(c, 'R1');
    expect(ligneDeGarage(c.layout, c.topo, garage), ligne);
    expect(ligneDeGarage(c.layout, c.topo, ligne), isNull);
  });

  test('coupé au repos, le relais lui donne la tension de la ligne', () {
    final c = _reseau();
    final s = _session(c, () => DateTime(2026, 12, 30));
    final garage = _section(c, 'R9'), ligne = _section(c, 'R1');
    s.commanderSection(ligne, pct: 50);
    expect(s.alimSection(garage).pct, 0);
    s.commanderSection(garage, pct: 30);
    expect(s.section(garage).pct, 100, reason: 'relais : tout ou rien');
    expect(s.alimSection(garage).pct, 50);
    s.commanderSection(ligne, avant: false);
    expect(s.alimSection(garage).avant, isFalse);
    s.commanderSection(garage, pct: 0);
    expect(s.alimSection(garage).pct, 0);
    expect(s.alimSection(ligne).pct, 50, reason: 'la ligne reste alimentée');
  });

  test('un train s\'arrête à l\'entrée du garage coupé', () {
    final c = _reseau();
    var h = DateTime(2026, 12, 30, 12);
    final s = _session(c, () => h);
    s.placerTrain('T1', const PointVoie('R6', 0, 100));
    s.commanderSection(_section(c, 'R1'), pct: 50);
    for (var i = 0; i < 100; i++) {
      h = h.add(const Duration(milliseconds: 100));
      s.avancerTrains();
    }
    expect(['R6', 'R7', 'R8'], contains(c.layout.trains.first.position!.rail));
  });

  test('câblage auto : un relais, pas de canal L298N pour le garage', () {
    for (final polarite in ['g', 'd']) {
      final c = _reseau(polariteGarage: polarite);
      final r = autocabler(c.layout, c.def, c.topo);
      c.layout.cablage = r.cablage;
      final m = deduireMateriel(c.layout, c.def, c.topo);
      expect(m.sections[_section(c, 'R9')]?.type, TypeSortie.relais, reason: polarite);
      expect(m.sections[_section(c, 'R1')]?.type, TypeSortie.l298n, reason: polarite);
    }
  });
}
