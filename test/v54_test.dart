// V5.4 : passage à niveau et carnet d'entretien.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/signalisation.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';

void main() {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  def(String id) => cat.parId[id]!;
  PassageNiveau pn() => PassageNiveau('P1', 'Passage', const Emplacement.surRail('R1', 0, 100),
      coteA: {'D1'}, coteB: {'D2'});

  test('fermé par un côté, rouvert après l\'autre ; secours', () {
    final p = pn(), e = EtatPassage();
    e.detecteur(p, 'D1', 0);
    expect(e.ferme, isTrue);
    e.detecteur(p, 'D1', 1);
    e.tic(30);
    expect(e.ferme, isTrue);
    e.detecteur(p, 'D2', 31);
    e.tic(33);
    expect(e.ferme, isTrue);
    e.tic(34);
    expect(e.ferme, isFalse);
    e.detecteur(p, 'D2', 100); // sens inverse
    expect(e.ferme, isTrue);
    e.tic(161);
    expect(e.ferme, isFalse);
  });

  test('fermeture à la main', () {
    final e = EtatPassage()..basculer();
    e.tic(1000);
    expect(e.ferme, isTrue);
    e.basculer();
    expect(e.ferme, isFalse);
  });

  test('enregistrement du passage et du carnet', () {
    final a = Automatismes(passages: [pn()]);
    final q = Automatismes.fromJson(a.toJson()).passage('P1')!;
    expect(q.coteB, {'D2'});
    final t = TrainSimple('T1', distanceMm: 600000);
    expect(t.aEntretenir, isTrue);
    t.noterEntretien('Roues', DateTime(2026, 12, 15));
    final u = TrainSimple.fromJson(t.toJson());
    expect(u.aEntretenir, isFalse);
    expect(u.journal.single.note, 'Roues');
  });

  test('câblage auto et croquis du passage à niveau (Uno, Mega, ESP32)', () {
    for (final carte in ['arduino_uno', 'arduino_mega', 'esp32']) {
      final l = Layout(id: 't', nom: 't')
        ..rails.add(RailInstance(id: 'R1', defId: 'jouef_droit'))
        ..automatismes.passages.add(pn())
        ..cablage.composants.add(ComposantInstance(id: 'M', type: carte, nom: 'Carte'));
      l.cablage = autocabler(l, def, calculerTopologie(l, def)).cablage;
      final r = genererFirmware(l, def, calculerTopologie(l, def), nfc: true);
      expect(r.incompatibilites, isEmpty, reason: carte);
      expect(r.code, contains('const int NB_PN = 1;'));
      expect(r.code, contains('if (passageActif()) return;'));
      expect(r.code, contains('passage(i, atoi(b) != 0);'));
      final nom = '${carte.split('_').last}_passage';
      Directory('build/croquis/$nom').createSync(recursive: true);
      File('build/croquis/$nom/$nom.ino').writeAsStringSync(r.code);
    }
  });
}
