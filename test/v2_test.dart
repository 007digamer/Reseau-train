// Tests V2 : migration, points électriques, polarité / courant, câblage,
// matériel, simulation par blocs, export Arduino, NFC, estimation de vitesse.
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/arduino_codegen.dart';
import 'package:reseaux/logic/cablage_validation.dart';
import 'package:reseaux/logic/courant.dart';
import 'package:reseaux/logic/reseau_electrique.dart';
import 'package:reseaux/logic/sim_engine.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/logic/trains_estimation.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/geometry.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/migration.dart';
import 'package:reseaux/model/programme.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/logic/protocole.dart';
import 'package:reseaux/services/nfc.dart';
import 'package:reseaux/version.dart';

final courbe = TrackDef.fromJson({'id': 'c', 'gabarit': 'courbe', 'rayon': 358, 'angle': 30});
final aig = TrackDef.fromJson({
  'id': 'a', 'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600,
  'angle': 15, 'cote': 'gauche'
});
final detecteur =
    TrackDef.fromJson({'id': 'x', 'gabarit': 'droit', 'longueur': 100, 'capteur': 'detection'});

TrackDef resoudre(String id) =>
    {'c': courbe, 'a': aig, 'x': detecteur}[id] ?? TrackDef.inconnu(id);

RailInstance accrocher(String id, TrackDef d, RailInstance p, int cp, [int cd = 0]) {
  final f = resoudre(p.defId).connecteurs[cp].pose.toWorld(p.pose);
  final c0 = d.connecteurs[cd].pose;
  final cap = normDeg(f.cap + 180 - c0.cap);
  final rot = rotateOffset(c0.offset, cap);
  return RailInstance(id: id, defId: d.id, x: f.x - rot.dx, y: f.y - rot.dy, cap: cap);
}

Layout ovale() {
  final l = Layout(id: 't', nom: 't');
  var r = RailInstance(id: 'R1', defId: 'c');
  l.rails.add(r);
  for (var i = 2; i <= 12; i++) {
    r = accrocher('R$i', courbe, r, 1);
    l.rails.add(r);
  }
  return l;
}

/// Alimentation A1 → L298N (OUT1/OUT2) piloté par un Mega (IN1=D22, IN2=D23, ENA=D5).
Layout ovaleCablee() {
  final l = ovale();
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R3', 0, 50)));
  l.cablage.composants.addAll([
    ComposantInstance(id: 'K1', type: 'arduino_mega', nom: 'Mega'),
    ComposantInstance(id: 'K2', type: 'l298n', nom: 'L298N'),
    ComposantInstance(id: 'K3', type: 'alim_12v', nom: 'Alim'),
  ]);
  Fil f(String id, Borne a, Borne b) => Fil(id, a, b);
  l.cablage.fils.addAll([
    f('W1', const Borne.alimentation('A1', 'g'), const Borne.composant('K2', 'OUT1')),
    f('W2', const Borne.alimentation('A1', 'd'), const Borne.composant('K2', 'OUT2')),
    f('W3', const Borne.composant('K2', 'IN1'), const Borne.composant('K1', 'D22')),
    f('W4', const Borne.composant('K2', 'IN2'), const Borne.composant('K1', 'D23')),
    f('W5', const Borne.composant('K2', 'ENA'), const Borne.composant('K1', 'D5')),
    f('W6', const Borne.composant('K2', '12V'), const Borne.composant('K3', 'P')),
    f('W7', const Borne.composant('K2', 'GND'), const Borne.composant('K3', 'M')),
  ]);
  return l;
}

void main() {
  test('format V3 et migration d\'un plan « reseau-jouef » 1.2', () {
    expect(kVersionFormat, '3.2');
    final m = migrerProjet({'format': 'reseau-jouef', 'version_format': '1.2', 'id': 'a', 'nom': 'a'});
    expect(m['version_format'], '3.2');
    expect(m['format'], 'reseaux');
    expect(Layout(id: 'n', nom: 'n').toJson()['format'], 'reseaux');
    expect(m['cablage'], isA<Map>());
    expect(m['programmes'], isEmpty);
    final l = Layout.fromJson(m);
    expect(l.cablage.vide, isTrue);
  });

  test('migration V3.1 (format 3.0) -> V3.2', () {
    final m = migrerProjet({'format': 'reseaux', 'version_format': '3.0', 'id': 'a', 'nom': 'a'});
    expect(m['version_format'], '3.2');
    expect(m['migre_depuis'], '3.0');
    expect(() => migrerProjet({'format': 'reseaux', 'version_format': '9.0'}), throwsFormatException);
  });

  test('sérialisation : câblage, programme, trains, tags', () {
    final l = ovaleCablee();
    l.programmes.add(Programme(id: 'P1', nom: 'Test', scripts: [
      Script(blocs: [Bloc.nouveau('demarrage'), Bloc.nouveau('attendre')])
    ]));
    l.trains.add(TrainSimple('T1', nom: 'CC 6500', tagNfc: '04A2B3C4'));
    l.tags.add(TagNfc('04A2B3C4', trainId: 'T1'));
    final l2 = Layout.fromJson(l.toJson());
    expect(l2.cablage.fils.length, 7);
    expect(l2.cablage.composants.length, 3);
    expect(l2.programmes.single.scripts.single.blocs.length, 2);
    expect(l2.trains.single.tagNfc, '04A2B3C4');
    expect(l2.tags.single.trainId, 'T1');
  });

  test('points électriques par défaut', () {
    expect(aig.pointsElectriques.any((p) => p.role == 'moteur_commun'), isTrue);
    expect(aig.pointsElectriques.where((p) => p.role == 'moteur_pos').length, aig.etats.length);
    expect(detecteur.pointsElectriques.any((p) => p.role == 'detecteur_signal'), isTrue);
  });

  test('courant : polarité gauche + sur un ovale', () {
    final l = ovale();
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R3', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    final c = calculerCourant(l, resoudre, t);
    expect(c.gauche.length, 12);
    expect(c.gauche.values.every((v) => v), isTrue);
    expect(c.droite.values.every((v) => !v), isTrue);
    l.alimentations.single.polarite = 'd';
    final c2 = calculerCourant(l, resoudre, t);
    expect(c2.gauche.values.every((v) => !v), isTrue);
    expect(c2.droite.values.every((v) => v), isTrue);
    expect(c2.avertissements, isEmpty);
  });

  test('courant : coupure simple — seule la file commune continue', () {
    final l = ovale();
    l.coupures.add(Coupure('C1', const Emplacement.jonction('R1', 1), type: 'simple'));
    l.coupures.add(Coupure('C2', const Emplacement.surRail('R7', 0, 90), type: 'simple'));
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R3', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    final c = calculerCourant(l, resoudre, t);
    // Côté alimenté : les deux files ; de l'autre côté : seule la file droite (commune).
    expect(c.gauche.containsKey('R3/0/0'), isTrue);
    expect(c.droite.containsKey('R3/0/0'), isTrue);
    expect(c.gauche.containsKey('R10/0/0'), isFalse);
    expect(c.droite['R10/0/0'], isFalse); // file commune = − quand la gauche est +
    expect(c.coupuresSimples['C1']!.continuePlus, isFalse);
    expect(c.avertissements, isEmpty);
  });

  test('courant : coupure double — l\'autre côté n\'est pas alimenté', () {
    final l = ovale();
    l.coupures.add(Coupure('C1', const Emplacement.jonction('R1', 1)));
    l.coupures.add(Coupure('C2', const Emplacement.surRail('R7', 0, 90)));
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R3', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    final c = calculerCourant(l, resoudre, t);
    expect(c.gauche.containsKey('R3/0/0'), isTrue);
    expect(c.gauche.containsKey('R10/0/0'), isFalse);
    expect(c.droite.containsKey('R10/0/0'), isFalse);
  });

  test('câblage : matériel déduit (section L298N + broches)', () {
    final l = ovaleCablee();
    final t = calculerTopologie(l, resoudre);
    final m = deduireMateriel(l, resoudre, t);
    final sid = t.sectionParAlim['A1']!;
    final s = m.sections[sid]!;
    expect(s.type, TypeSortie.l298n);
    expect(s.in1!.numero, 22);
    expect(s.in2!.numero, 23);
    expect(s.en!.numero, 5);
    expect(s.avantIn1, isTrue);
  });

  test('câblage : validation', () {
    final l = ovaleCablee();
    final t = calculerTopologie(l, resoudre);
    expect(validerCablage(l, resoudre, t).where((p) => p.niveau == Gravite.erreur), isEmpty);
    l.cablage.fils.add(Fil('W9', const Borne.composant('K1', '5V'), const Borne.composant('K1', 'GND')));
    final p = validerCablage(l, resoudre, t);
    expect(p.where((x) => x.niveau == Gravite.erreur), isNotEmpty);
    // 12 V sur une E/S : erreur.
    final l2 = ovaleCablee();
    l2.cablage.fils.add(Fil('W9', const Borne.composant('K3', 'P'), const Borne.composant('K1', 'D30')));
    expect(validerCablage(l2, resoudre, calculerTopologie(l2, resoudre)).where((x) => x.niveau == Gravite.erreur),
        isNotEmpty);
  });

  Programme prog(List<Bloc> blocs) => Programme(id: 'P1', nom: 'T', scripts: [Script(blocs: blocs)]);

  test('simulation : tension, attente, arrêt', () {
    final l = ovaleCablee();
    final t = calculerTopologie(l, resoudre);
    final sid = t.sectionParAlim['A1']!;
    final p = prog([
      Bloc.nouveau('demarrage'),
      Bloc('section_tension', p: {'section': sid, 'pct': 50.0, 'sens': 'avant'}),
      Bloc('attendre', p: {'s': 1.0}),
      Bloc('section_arret', p: {'section': sid}),
    ]);
    final e = SimEngine(l, resoudre, t, p)..demarrer();
    expect(e.sections[sid]!.pct, 50);
    e.avancer(0.5);
    expect(e.sections[sid]!.pct, 50);
    e.avancer(0.6);
    expect(e.sections[sid]!.pct, 0);
    expect(e.nbTachesActives, 0);
  });

  test('simulation : détecteur déclenche un script, boucle et variable', () {
    final l = ovale();
    final t = calculerTopologie(l, resoudre);
    final p = Programme(id: 'P1', nom: 'T', scripts: [
      Script(blocs: [
        Bloc('quand_detecteur', p: {'det': 'R5'}),
        Bloc('repeter', p: {'n': 3.0}, corps: [Bloc('var_ajouter', p: {'var': 'n', 'val': 2.0})]),
      ]),
    ]);
    final e = SimEngine(l, resoudre, t, p)..demarrer();
    e.basculerDetecteur('R5', true);
    for (var i = 0; i < 20; i++) {
      e.avancer(0.05);
    }
    expect(e.variables['n'], 6);
    expect(e.detecteursActifs, contains('R5'));
  });

  test('export Arduino : section, protothreads, détecteur', () {
    final l = ovaleCablee();
    final t = calculerTopologie(l, resoudre);
    final sid = t.sectionParAlim['A1']!;
    final p = prog([
      Bloc.nouveau('demarrage'),
      Bloc('section_tension', p: {'section': sid, 'pct': 60.0, 'sens': 'avant'}),
      Bloc('attendre', p: {'s': 2.0}),
      Bloc('toujours', corps: [
        Bloc('attendre', p: {'s': 1.0})
      ]),
    ]);
    final r = genererArduino(l, resoudre, t, p);
    expect(r.code, contains('void setup()'));
    expect(r.code, contains('void loop()'));
    expect(r.code, contains('PT_WAIT_MS(pt, 2000UL);'));
    expect(r.code, contains('analogWrite(5, pct * 255 / 100)'));
    expect(r.code, contains('digitalWrite(22,'));
    expect(r.code, contains('run0 = true;'));
  });

  test('NFC : lignes série et UID', () {
    expect(normaliserUid('04:a2 b3-C4'), '04A2B3C4');
    expect(lireMessage('UID:04A2B3C4\r').type, TypeMessage.uid);
    expect(lireMessage('UID:12').type, TypeMessage.autre);
    final d = DecoupeurLignes();
    expect(d.ajouter('UID:04A2'), isEmpty);
    expect(d.ajouter('B3C4\nOK:PN'), ['UID:04A2B3C4']);
  });

  test('trains : distance entre rails et vitesse estimée', () {
    final l = ovale();
    final t = calculerTopologie(l, resoudre);
    final d = distanceEntreRails(l, resoudre, t, 'R1', 'R4')!;
    expect(d, closeTo(3 * 358 * 30 * kDegToRad, 1));
    final tr = TrainSimple('T1');
    final e = EstimateurTrain(tr, l, resoudre, t);
    expect(e.activation('R1', 10), isNull);
    final v = e.activation('R4', 12)!;
    expect(v, closeTo(d / 2, 0.01));
    expect(tr.vitesseMmS, closeTo(v, 1e-9));
  });
}
