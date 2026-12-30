// V6.8 : voie de garage détectée, courant masqué par défaut.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/garage.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';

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
}
