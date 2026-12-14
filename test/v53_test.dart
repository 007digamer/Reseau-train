// V5.3 : voie étroite HOe.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  def(String id) => cat.parId[id]!;

  test('catalogue : rails HOe Jouef et Roco en 9 mm, HO inchangé', () {
    expect(cat.erreurs, isEmpty);
    final hoe = cat.rails.where((d) => d.estHoe).toList();
    expect(hoe.where((d) => d.marque == 'Jouef').length, 7);
    expect(hoe.where((d) => d.marque == 'Roco').length, 8);
    expect(hoe.every((d) => d.voie == 9), isTrue);
    expect(def('jouef_droit').voie, 16.5);
  });

  test('HO et HOe ne se raccordent pas ; deux HOe oui', () {
    Layout l(String a, String b) => Layout(id: 't', nom: 't')
      ..rails.add(RailInstance(id: 'R1', defId: a))
      ..rails.add(RailInstance(id: 'R2', defId: b, x: def(a).chemins.first.geom.length));
    expect(calculerTopologie(l('jouef_droit', 'jouef_hoe_v60'), def).jonctions, isEmpty);
    expect(calculerTopologie(l('jouef_hoe_v60', 'roco_hoe_32202'), def).jonctions.length, 1);
  });

  test('câblage auto : le circuit HOe a son L298N et son alimentation', () {
    final l = Layout(id: 't', nom: 't')
      ..rails.add(RailInstance(id: 'R1', defId: 'jouef_droit'))
      ..rails.add(RailInstance(id: 'R2', defId: 'jouef_hoe_v60', y: 200))
      ..alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 100)))
      ..alimentations.add(Alimentation('A2', const Emplacement.surRail('R2', 0, 90)));
    final r = autocabler(l, def, calculerTopologie(l, def));
    for (final type in ['l298n', 'alim_12v']) {
      final k = r.cablage.composants.where((k) => k.type == type).toList();
      expect(k.length, 2, reason: type);
      expect(k.where((k) => k.params['ecartement'] == 'HOe').length, 1, reason: type);
    }
  });

  test('train : écartement sauvegardé, HO par défaut', () {
    expect(TrainSimple.fromJson(TrainSimple('T1', ecartement: 'HOe').toJson()).estHoe, isTrue);
    expect(TrainSimple.fromJson({'id': 'T2'}).ecartement, 'HO');
  });
}
