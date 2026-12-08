// A4 (V3.2) : un rail « coupure » (R618) isole réellement une section.
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/track_def.dart';

final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 100});
final coup = TrackDef.fromJson(
    {'id': 'k', 'gabarit': 'droit', 'longueur': 100, 'categorie': 'coupure'});

TrackDef resoudre(String id) => {'d': droit, 'k': coup}[id] ?? TrackDef.inconnu(id);

Layout ligne(List<String> defs) {
  final l = Layout(id: 't', nom: 't');
  for (var i = 0; i < defs.length; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: defs[i], x: i * 100.0, y: 0));
  }
  return l;
}

void main() {
  test('sans rail de coupure : une seule section alimentée', () {
    final l = ligne(['d', 'd', 'd']);
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    expect(l.sections.length, 1);
    expect(t.sectionsAlimentees.length, 1);
  });

  test('rail de coupure au milieu : section aval isolée, sans tension', () {
    final l = ligne(['d', 'k', 'd']);
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    expect(l.sections.length, 2, reason: 'le R618 sépare le circuit en 2');
    expect(t.sectionsAlimentees.length, 1, reason: 'seule la section amont est alimentée');
    final sAmont = t.sectionParAlim['A1']!;
    final sAval = l.sections.firstWhere((s) => s.id != sAmont);
    expect(sAval.rails, contains('R3'));
    expect(t.sectionsAlimentees.contains(sAval.id), isFalse);
  });

  test('un marqueur manuel sur le R618 évite le doublon automatique', () {
    final l = ligne(['d', 'k', 'd']);
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 50)));
    l.coupures.add(Coupure('C1', const Emplacement.surRail('R2', 0, 30)));
    final t = calculerTopologie(l, resoudre);
    expect(t.coupuresParChemin[cleChemin('R2', 0)]!.length, 1);
    expect(l.sections.length, 2);
  });
}
