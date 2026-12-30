// V6.9 : en simulation, la marche arrière échange + et − sur les rails.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/services/sons.dart';

class _Muet implements Sonneur {
  @override
  void jouer(List<Son> sons, ReglagesSons r) {}
  @override
  void taire() {}
  @override
  void dispose() {}
}

void main() {
  test('le courant suit le sens de chaque section', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
    final l = Layout.nouveau('t', 't')
      ..rails.add(RailInstance(id: 'R1', defId: 'jouef_droit', x: 200, y: 200))
      ..rails.add(RailInstance(id: 'R2', defId: 'jouef_droit', x: 2000, y: 200))
      ..alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)))
      ..alimentations.add(Alimentation('A2', const Emplacement.surRail('R2', 0, 20)));
    final c = EditorController(catalogue: cat, layout: l);
    final s1 = c.topo.sectionParAlim['A1']!;
    final k1 = c.topo.sectionParSegment.entries.firstWhere((e) => e.value == s1).key;
    final k2 = c.topo.sectionParSegment.entries.firstWhere((e) => e.value != s1).key;
    final session = SimSession(c, sonneur: _Muet());

    session.commanderSection(s1, pct: 50, avant: false);
    expect(c.courantSimule.gauche[k1], !c.courant.gauche[k1]!);
    expect(c.courantSimule.droite[k1], !c.courant.droite[k1]!);
    expect(c.courantSimule.gauche[k2], c.courant.gauche[k2]);

    session.commanderSection(s1, avant: true);
    expect(c.courantSimule.gauche[k1], c.courant.gauche[k1]);

    session.commanderSection(s1, avant: false);
    session.dispose();
    expect(c.sectionsInversees.value, '', reason: 'hors simulation : polarité dessinée');
  });
}
