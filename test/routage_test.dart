// Câblage : rotation des composants, tracé orthogonal, édition et
// sauvegarde des tracés manuels, 16 V alternatif et boutons.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseau_jouef/logic/cablage_validation.dart';
import 'package:reseau_jouef/logic/reseau_electrique.dart';
import 'package:reseau_jouef/logic/routage.dart';
import 'package:reseau_jouef/logic/topology.dart';
import 'package:reseau_jouef/model/cablage.dart';
import 'package:reseau_jouef/model/layout.dart';
import 'package:reseau_jouef/model/track_def.dart';

final aig = TrackDef.fromJson(
    {'id': 'a', 'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600, 'angle': 15, 'cote': 'gauche'});
TrackDef resoudre(String id) => id == 'a' ? aig : TrackDef.inconnu(id);

bool orthogonal(List<Offset> t) {
  for (var i = 0; i + 1 < t.length; i++) {
    if ((t[i].dx - t[i + 1].dx).abs() > 0.01 && (t[i].dy - t[i + 1].dy).abs() > 0.01) return false;
  }
  return true;
}

void main() {
  const a = BoutFil(Offset(0, 0), Offset(1, 0));
  const b = BoutFil(Offset(200, 100), Offset(-1, 0));

  test('tracé automatique orthogonal, pour toutes les orientations', () {
    const dirs = [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1), null];
    for (final da in dirs) {
      for (final db in dirs) {
        for (final q in const [Offset(200, 100), Offset(-150, 60), Offset(10, -90), Offset(0, 50)]) {
          final t = tracerFil(BoutFil(Offset.zero, da), BoutFil(q, db));
          expect(orthogonal(t), isTrue, reason: '$da $db $q $t');
          expect(t.first, Offset.zero);
          expect(t.last, q);
        }
      }
    }
  });

  test('coudes manuels respectés ; insertion à la bonne place', () {
    final t = tracerFil(a, b, const [Offset(70, 49), Offset(140, -35)]);
    expect(orthogonal(t), isTrue);
    for (final p in const [Offset(70, 49), Offset(140, -35)]) {
      expect(segmentProche(t, p).$2, lessThan(0.01));
    }
    final auto = tracerFil(a, b);
    final (pts, k) = insererCoude(a, b, [], const Offset(105, 50));
    expect(pts[k], const Offset(105, 50));
    expect(tracerFil(a, b, pts), auto);
  });

  test('déplacement d\'un segment : extrémités fixes, tracé d\'équerre', () {
    final auto = tracerFil(a, b);
    for (var i = 0; i + 1 < auto.length; i++) {
      final pts = deplacerSegment(auto, i, const Offset(35, 35));
      final t = tracerFil(a, b, pts);
      expect(t.first, a.p);
      expect(t.last, b.p);
      expect(orthogonal(t), isTrue, reason: 'segment $i : $t');
      expect(t, isNot(auto), reason: 'segment $i');
    }
  });

  test('un composant déplacé entraîne la sortie du fil', () {
    final pts = suivreBroche(const [Offset(14, 0), Offset(14, 70)], Offset.zero, const Offset(21, 7));
    expect(pts, const [Offset(35, 7), Offset(35, 70)]);
  });

  test('rotation d\'un composant : broches et sauvegarde', () {
    final k = ComposantInstance(id: 'K1', type: 'l298n', nom: 'L', x: 100, y: 50);
    final centre = k.centre;
    final p0 = k.positionBroche('OUT1')!;
    for (var i = 1; i <= 4; i++) {
      k.rotation = (k.rotation + 90) % 360;
      expect(k.centre, centre);
      expect(k.emprise.inflate(0.01).contains(k.positionBroche('OUT1')!), isTrue);
      expect(k.versLocal(k.versMonde(const Offset(3, 4))), const Offset(3, 4));
    }
    expect(k.positionBroche('OUT1'), p0);
    k.rotation = 90;
    expect(k.directionBroche('OUT1'), const Offset(0, 1));
    expect(ComposantInstance.fromJson(k.toJson()).rotation, 90);
  });

  test('tracé manuel et couleur conservés à la sauvegarde', () {
    final f = Fil('W1', const Borne.composant('K1', 'IN1'), const Borne.composant('K2', 'D22'),
        couleur: 0xFF27AE60, points: const [Offset(7, 14), Offset(21, 28)]);
    final g = Fil.fromJson(f.toJson())!;
    expect(g.points, f.points);
    expect(g.couleur, f.couleur);
  });

  Layout plan(List<Fil> fils) {
    final l = Layout(id: 't', nom: 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'a'));
    l.cablage.composants.addAll([
      ComposantInstance(id: 'M', type: 'arduino_mega', nom: 'Mega'),
      ComposantInstance(id: 'K', type: 'relais_2', nom: 'Relais'),
      ComposantInstance(id: 'AC', type: 'alim_16vac', nom: 'AC'),
      ComposantInstance(id: 'DC', type: 'alim_12v', nom: 'DC'),
      ComposantInstance(id: 'B', type: 'bouton', nom: 'Bouton', params: {'cible': 'aig:R1', 'etat': 1}),
    ]);
    l.cablage.fils.addAll(fils);
    return l;
  }

  var n = 0;
  Fil f(Borne x, Borne y) => Fil('W${++n}', x, y);
  Borne c(String k, String p) => Borne.composant(k, p);

  List<Probleme> valider(Layout l) => validerCablage(l, resoudre, calculerTopologie(l, resoudre));

  test('16 V alternatif : montage correct sans erreur, mélanges refusés', () {
    final pts = aig.pointsElectriques;
    final commun = pts.firstWhere((p) => p.role == 'moteur_commun').id;
    final bobines = pts.where((p) => p.role == 'moteur_pos').map((p) => p.id).toList();
    final ok = plan([
      f(c('AC', 'AC1'), c('K', 'COM1')),
      f(c('K', 'COM1'), c('K', 'COM2')),
      f(c('K', 'NO1'), Borne.rail('R1', bobines[0])),
      f(c('K', 'NO2'), Borne.rail('R1', bobines[1])),
      f(c('AC', 'AC2'), Borne.rail('R1', commun)),
      f(c('M', 'D22'), c('K', 'IN1')),
      f(c('M', 'D23'), c('K', 'IN2')),
      f(c('M', 'GND'), c('K', 'GND')),
      f(c('M', '5V'), c('K', 'VCC')),
      f(c('M', 'D30'), c('B', 'A')),
      f(c('M', 'GND'), c('B', 'B')),
    ]);
    expect(valider(ok).where((p) => p.niveau == Gravite.erreur), isEmpty);
    final m = deduireMateriel(ok, resoudre, calculerTopologie(ok, resoudre));
    expect(m.aiguillages['R1']!.whereType<Sortie>().length, 2);
    expect(m.boutons['B']!.numero, 30);

    bool erreur(List<Fil> fils) => valider(plan(fils)).any((p) => p.niveau == Gravite.erreur);
    expect(erreur([f(c('AC', 'AC1'), c('M', 'D22'))]), isTrue);
    expect(erreur([f(c('AC', 'AC1'), c('DC', 'M'))]), isTrue);
    expect(erreur([f(c('AC', 'AC1'), c('AC', 'AC2'))]), isTrue);
    expect(erreur([f(c('AC', 'AC1'), c('K', 'COM1')), f(c('DC', 'P'), c('K', 'NO1'))]), isTrue);
    expect(erreur([f(c('AC', 'AC1'), c('B', 'A')), f(c('M', 'D30'), c('B', 'B'))]), isTrue);

    final sansRetour = plan([
      f(c('AC', 'AC1'), c('K', 'COM1')),
      f(c('K', 'NO1'), Borne.rail('R1', bobines[0])),
    ]);
    expect(valider(sansRetour).any((p) => p.texte.contains('commun du moteur')), isTrue);
  });
}
