// Pilotage : protocole, croquis générés (écrits dans build/croquis pour être
// compilés par la CI), liaison et session de commande.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/arduino_codegen.dart';
import 'package:reseaux/logic/cablage_validation.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/protocole.dart';
import 'package:reseaux/logic/reseau_electrique.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/composants.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/programme.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/nfc.dart';

final aig = TrackDef.fromJson(
    {'id': 'a', 'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600, 'angle': 15, 'cote': 'gauche'});
final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 300});
TrackDef resoudre(String id) => id == 'a' ? aig : (id == 'd' ? droit : TrackDef.inconnu(id));

Borne c(String k, String p) => Borne.composant(k, p);

/// Un aiguillage sur relais en 16 V alternatif, une section sur L298N, une
/// lampe, un relais libre et trois boutons. [pins] adapte les broches à la carte.
Layout plan(String carte, Map<String, String> pins) {
  final l = Layout(id: 't', nom: 't');
  l.rails
    ..add(RailInstance(id: 'R1', defId: 'a'))
    ..add(RailInstance(id: 'R2', defId: 'd', x: 1000));
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R2', 0, 150)));
  l.cablage.composants.addAll([
    ComposantInstance(id: 'M', type: carte, nom: 'Carte'),
    ComposantInstance(id: 'K', type: 'relais_4', nom: 'Relais'),
    ComposantInstance(id: 'P', type: 'l298n', nom: 'Pont'),
    ComposantInstance(id: 'AC', type: 'alim_16vac', nom: 'AC'),
    ComposantInstance(id: 'L', type: 'led', nom: 'Feu'),
    ComposantInstance(id: 'B1', type: 'bouton', nom: 'B1', params: {'cible': 'aig:R1', 'etat': 1}),
    ComposantInstance(id: 'B2', type: 'bouton', nom: 'B2', params: {'cible': 'lum:L'}),
    ComposantInstance(id: 'B3', type: 'bouton', nom: 'B3', params: {'cible': 'rel:K/3'}),
  ]);
  final pts = aig.pointsElectriques;
  final commun = pts.firstWhere((p) => p.role == 'moteur_commun').id;
  final bobines = pts.where((p) => p.role == 'moteur_pos').map((p) => p.id).toList();
  final gnd = c('M', 'GND');
  var n = 0;
  void f(Borne a, Borne b) => l.cablage.fils.add(Fil('W${++n}', a, b));
  f(c('AC', 'AC1'), c('K', 'COM1'));
  f(c('AC', 'AC1'), c('K', 'COM2'));
  f(c('K', 'NO1'), Borne.rail('R1', bobines[0]));
  f(c('K', 'NO2'), Borne.rail('R1', bobines[1]));
  f(c('AC', 'AC2'), Borne.rail('R1', commun));
  f(c('M', pins['in1']!), c('K', 'IN1'));
  f(c('M', pins['in2']!), c('K', 'IN2'));
  f(c('M', pins['in3']!), c('K', 'IN3'));
  f(c('M', pins['a']!), c('P', 'IN1'));
  f(c('M', pins['b']!), c('P', 'IN2'));
  f(c('M', pins['en']!), c('P', 'ENA'));
  f(c('P', 'OUT1'), const Borne.alimentation('A1', 'g'));
  f(c('P', 'OUT2'), const Borne.alimentation('A1', 'd'));
  f(c('M', pins['led']!), c('L', 'A'));
  f(gnd, c('L', 'K'));
  for (final (i, b) in ['B1', 'B2', 'B3'].indexed) {
    f(c('M', pins['btn$i']!), c(b, 'A'));
    f(gnd, c(b, 'B'));
  }
  return l;
}

const brochesAvr = {
  'in1': 'D4', 'in2': 'D5', 'in3': 'D6', 'a': 'D7', 'b': 'D8', 'en': 'D9', 'led': 'D10',
  'btn0': 'D11', 'btn1': 'D12', 'btn2': 'D13'
};
const brochesEsp = {
  'in1': 'D25', 'in2': 'D26', 'in3': 'D27', 'a': 'D18', 'b': 'D19', 'en': 'D23', 'led': 'D14',
  'btn0': 'D32', 'btn1': 'D33', 'btn2': 'D4'
};

void ecrire(String nom, String code) {
  final d = Directory('build/croquis/$nom')..createSync(recursive: true);
  File('${d.path}/$nom.ino').writeAsStringSync(code);
}

class FauxTransport implements TransportSerie {
  final envoye = <String>[];
  final ctl = StreamController<String>.broadcast(sync: true);
  @override
  Future<List<PortSerie>> lister() async => const [PortSerie('0', 'Carte test')];
  @override
  Future<void> ouvrir(PortSerie p, int baud) async {}
  @override
  Stream<String> get texte => ctl.stream;
  @override
  Future<void> ecrire(String t) async => envoye.add(t.trim());
  @override
  Future<void> fermer() async {}
}

void main() {
  test('protocole : commandes et messages', () {
    expect(cmdSection('S1', 140, false), 'SEC S1 100 R');
    expect(cmdRelais('K1', 2, true), 'REL K1 2 1');
    final a = lireMessage('ETAT AIG R5 1');
    expect((a.type, a.id, a.valeur), (TypeMessage.aiguillage, 'R5', 1));
    final r = lireMessage('ETAT REL K1 2 0');
    expect((r.type, r.voie, r.valeur), (TypeMessage.relais, 2, 0));
    expect(lireMessage('UID:04:a2:b3:c4').id, '04A2B3C4');
    expect(lireMessage('LIBRE').type, TypeMessage.libre);
    expect(lireMessage('PRET Reseaux 3').type, TypeMessage.pret);
    expect(lireMessage('ETAT AIG x').type, TypeMessage.autre);
  });

  test('croquis de pilotage pour Mega, Uno et ESP32', () {
    for (final (carte, nom, pins) in [
      ('arduino_mega', 'mega', brochesAvr),
      ('arduino_uno', 'uno', brochesAvr),
      ('esp32', 'esp32', brochesEsp),
    ]) {
      final l = plan(carte, pins);
      final topo = calculerTopologie(l, resoudre);
      for (final nfc in [false, true]) {
        final r = genererFirmware(l, resoudre, topo, nfc: nfc);
        expect(r.code, contains('const int NB_AIG = 1;'), reason: r.code);
        expect(r.code, contains('const int NB_SEC = 1;'));
        expect(r.code, contains('const int NB_BTN = 3;'));
        expect(r.code, contains('demanderAiguillage(0, 1);'));
        expect(r.code, contains('CHIEN_DE_GARDE_MS = 5000'));
        expect(r.code, contains('DBG BOBINE ON'));
        expect(r.code, contains('DBG BOBINE OFF'));
        expect(r.code.contains('WiFi.softAP'), carte == 'esp32');
        expect(r.code.contains('Adafruit_PN532'), nfc);
        // Les voies d'aiguillage ne sont pas des relais libres.
        expect(r.code, contains('ID_REL[] = {"K/3"}'));
        ecrire('${nom}_pilotage${nfc ? '_nfc' : ''}', r.code);
      }
      // Réseau sans câblage : le croquis doit rester compilable.
      final vide = Layout(id: 'v', nom: 'v')
        ..cablage.composants.add(ComposantInstance(id: 'M', type: carte, nom: 'Carte'));
      ecrire('${nom}_vide', genererFirmware(vide, resoudre, calculerTopologie(vide, resoudre)).code);
    }
    for (final (carte, nom) in [('arduino_mega', 'mega'), ('arduino_uno', 'uno'), ('esp32', 'esp32')]) {
      final code = croquisLecteurNfc(carte);
      expect(code, contains('Adafruit_PN532'));
      ecrire('${nom}_lecteur_nfc', code);
    }
    final pont = croquisPontEsp32();
    expect(pont, contains(r"'\n'"));
    ecrire('esp32_pont', pont);
  });

  test('V3.1 : les voies de relais d\'aiguillage ne sont jamais commandables à la main', () {
    final l = plan('arduino_mega', brochesAvr);
    final topo = calculerTopologie(l, resoudre);
    final m = deduireMateriel(l, resoudre, topo);
    expect(m.voiesAiguillage, {'K/1', 'K/2'});
    expect(relaisLibres(m).keys, ['K/3']);

    // Un bloc « relais » sur une voie d'aiguillage laisserait la bobine sous
    // tension : il est ignoré avec un avertissement, sans digitalWrite.
    final p = Programme(id: 'P1', nom: 'Essai', scripts: [
      Script(blocs: [
        Bloc.nouveau('demarrage'),
        Bloc.nouveau('relais')
          ..p['relais'] = 'K'
          ..p['canal'] = 1
          ..p['etat'] = true,
        Bloc.nouveau('relais')
          ..p['relais'] = 'K'
          ..p['canal'] = 3
          ..p['etat'] = true,
      ])
    ]);
    final r = genererArduino(l, resoudre, topo, p);
    expect(r.avertissements.where((x) => x.contains('Relais K voie 1')), isNotEmpty);
    expect(r.code, contains('voie d\'aiguillage, ignoré'));
    expect(r.code, contains('digitalWrite(6,'), reason: 'voie 3 (D6) libre');
  });

  test('V3.1 : interrupteur général des lumières', () async {
    final faux = FauxTransport();
    final liaison = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
    final l = plan('arduino_mega', brochesAvr);
    l.cablage.composants.add(ComposantInstance(id: 'L2', type: 'ampoule', nom: 'Réverbère'));
    l.definitionsSecours
      ..['a'] = aig.json
      ..['d'] = droit.json;
    final ctl = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: l);
    final s = SimSession(ctl, liaison: liaison);
    await liaison.connecter();
    faux.ctl.add('PRET Reseaux 3\n');

    expect(s.lampes, ['L', 'L2']);
    expect(s.toutesLumieresAllumees, isFalse);
    expect(s.lampesCablees, ['L'], reason: 'L2 est posée mais non câblée');
    s.commanderLumiere('L', true);
    expect(s.toutesLumieresAllumees, isTrue, reason: 'seules les lampes câblées comptent');
    s.commanderLumiere('L', false);
    s.commanderToutesLumieres(true);
    await Future<void>.delayed(Duration.zero);
    expect(s.toutesLumieresAllumees, isTrue);
    expect(faux.envoye, contains('LUM L 1'));
    expect(faux.envoye.any((x) => x.startsWith('LUM L2')), isFalse, reason: 'L2 non câblée : rien envoyé');
    s.commanderToutesLumieres(false);
    await Future<void>.delayed(Duration.zero);
    expect(s.toutesLumieresAllumees, isFalse);
    expect(s.lumiere('L'), isFalse);
    expect(faux.envoye.last, 'LUM L 0');
    s.dispose();
  });

  test('V3.2 : appui simulé sur un bouton — exécuté si câblé, erreur explicite sinon', () {
    final l = plan('arduino_mega', brochesAvr);
    l.rails.add(RailInstance(id: 'R3', defId: 'a', x: 2000)); // aiguillage non câblé
    l.cablage.composants.addAll([
      ComposantInstance(id: 'B4', type: 'bouton', nom: 'B4', params: {'cible': 'aig:R3', 'etat': 1}),
      ComposantInstance(id: 'B5', type: 'bouton', nom: 'B5', params: {'cible': 'aig:R1', 'etat': 1}), // non câblé
      ComposantInstance(id: 'B6', type: 'bouton', nom: 'B6', params: {'cible': null}),
      ComposantInstance(id: 'B7', type: 'bouton', nom: 'B7', params: {'cible': 'rel:K/4'}),
    ]);
    for (final (b, pin) in [('B4', 'D2'), ('B6', 'D3'), ('B7', 'D14')]) {
      l.cablage.fils
        ..add(Fil('X$b', c('M', pin), c(b, 'A')))
        ..add(Fil('Y$b', c('M', 'GND'), c(b, 'B')));
    }
    l.definitionsSecours
      ..['a'] = aig.json
      ..['d'] = droit.json;
    final ctl = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: l);
    final s = SimSession(ctl, liaison: Liaison(fabrique: (_) => FauxTransport(), periode: const Duration(hours: 1)));

    // Câblés : exécutés.
    expect(s.appuyerBouton('B1'), isNull);
    expect(ctl.rail('R1')!.etat, 1);
    expect(s.appuyerBouton('B2'), isNull);
    expect(s.lumiere('L'), isTrue);
    expect(s.appuyerBouton('B2'), isNull);
    expect(s.lumiere('L'), isFalse, reason: 'bascule');
    expect(s.appuyerBouton('B3'), isNull);
    expect(s.relais('K', 3), isTrue);

    // Impossibles : message clair, rien ne change.
    final e4 = s.appuyerBouton('B4');
    expect(e4, allOf(contains('B4'), contains('R3'), contains('pas câblé'), contains('refusée')));
    expect(ctl.rail('R3')!.etat, 0);
    expect(s.appuyerBouton('B5'), contains('non câblé'), reason: 'bouton sans fils');
    expect(s.appuyerBouton('B6'), contains('aucune action'));
    expect(s.appuyerBouton('B7'), contains('pas câblée'), reason: 'voie 4 sans broche');
    expect(s.appuyerBouton('ZZ'), contains('introuvable'));
    s.dispose();
  });

  test('V3.2 : le contrôle du câblage signale un bouton dont la cible n\'est pas câblée', () {
    final l = plan('arduino_mega', brochesAvr);
    l.rails.add(RailInstance(id: 'R3', defId: 'a', x: 2000));
    l.cablage.composants.add(ComposantInstance(id: 'B4', type: 'bouton', nom: 'B4', params: {'cible': 'aig:R3', 'etat': 0}));
    l.cablage.fils
      ..add(Fil('XB4', c('M', 'D2'), c('B4', 'A')))
      ..add(Fil('YB4', c('M', 'GND'), c('B4', 'B')));
    final topo = calculerTopologie(l, resoudre);
    final pb = validerCablage(l, resoudre, topo);
    expect(pb.where((x) => x.texte.contains('B4') && x.texte.contains('pas câblé')), isNotEmpty);
    expect(pb.where((x) => x.texte.startsWith('B1') && x.texte.contains('pas câblé')), isEmpty);
  });

  test('V3.2 : sans lampe câblée, l\'interrupteur des lumières n\'a rien à commander', () async {
    final l = Layout.nouveau('t', 't');
    l.cablage.composants.add(ComposantInstance(id: 'L9', type: 'ampoule', nom: 'Non câblée'));
    final ctl = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null), layout: l);
    final s = SimSession(ctl, liaison: Liaison(fabrique: (_) => FauxTransport(), periode: const Duration(hours: 1)));
    expect(s.lampes, ['L9']);
    expect(s.lampesCablees, isEmpty);
    s.commanderToutesLumieres(true);
    expect(s.lumiere('L9'), isFalse, reason: 'rien n\'est commandé');
    expect(s.toutesLumieresAllumees, isFalse);
    s.dispose();
  });

  test('export d\'un programme par blocs (compilé par la CI)', () {
    final l = plan('arduino_mega', brochesAvr);
    final topo = calculerTopologie(l, resoudre);
    final p = Programme(id: 'P1', nom: 'Essai', scripts: [
      Script(blocs: [
        Bloc.nouveau('demarrage'),
        Bloc.nouveau('aiguillage')..p['aig'] = 'R1',
        Bloc.nouveau('lumiere')..p['lum'] = 'L',
        Bloc.nouveau('section_tension')..p['section'] = topo.sectionParAlim['A1'],
      ])
    ]);
    final code = genererArduino(l, resoudre, topo, p).code;
    expect(code, contains('gererBoutons();'));
    expect(code, contains('aigOff_R1(impPos_R1)'));
    expect(code, contains('etatBtn_lum_L = !etatBtn_lum_L;'));
    expect(code, contains('etatBtn_lum_L = false;'));
    expect(code, contains('INPUT_PULLUP);  // bouton'));
    ecrire('mega_programme', code);
  });

  test('V4.0.1 : appui long = commande manuelle refusée si l\'aiguillage n\'est pas câblé', () {
    SimSession ouvrir(Layout l) {
      l.definitionsSecours
        ..['a'] = aig.json
        ..['d'] = droit.json;
      return SimSession(
          EditorController(
              catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
              layout: l),
          liaison: Liaison(fabrique: (_) => FauxTransport(), periode: const Duration(hours: 1)));
    }

    final cable = ouvrir(plan('arduino_mega', brochesAvr));
    expect(cable.commanderAiguillageManuel('R1', 1), isNull);
    expect(cable.etatRail('R1'), 1);

    // Même plan sans les fils du relais d'aiguillage : refusé, rien ne bouge.
    final l = plan('arduino_mega', brochesAvr);
    l.cablage.fils.removeWhere((w) => w.a.element == 'K' || w.b.element == 'K');
    final non = ouvrir(l);
    expect(non.commanderAiguillageManuel('R1', 1), contains('non câblé'));
    expect(non.etatRail('R1'), 0);
    expect(non.plaqueRefusee('R1'), contains('non câblée'));
    // Rail absent du câblage : même refus.
    expect(ouvrir(Layout(id: 'v', nom: 'v')..rails.add(RailInstance(id: 'R1', defId: 'a'))).commanderAiguillageManuel('R1', 1),
        contains('non câblé'));
  });

  test('liaison et session : commandes envoyées, boutons physiques reçus', () async {
    final faux = FauxTransport();
    final liaison = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
    final l = plan('arduino_mega', brochesAvr);
    l.definitionsSecours
      ..['a'] = aig.json
      ..['d'] = droit.json;
    final ctl = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: l);
    final s = SimSession(ctl, liaison: liaison);

    expect(liaison.envoyer('X'), isFalse);
    await liaison.connecter();
    faux.ctl.add('PRET Reseaux 3\n');
    expect(liaison.prete, isTrue);
    expect(faux.envoye, contains('STOP'));
    expect(faux.envoye.any((x) => x.startsWith('AIG')), isFalse, reason: 'pas d\'impulsion à la connexion');

    s.commanderAiguillage('R1', 1);
    s.commanderSection('S1', pct: 40, avant: false);
    s.commanderLumiere('L', true);
    await Future<void>.delayed(Duration.zero);
    expect(faux.envoye, containsAll(['AIG R1 1', 'SEC S1 40 R', 'LUM L 1']));
    expect(ctl.rail('R1')!.etat, 1);

    final avant = faux.envoye.length;
    faux.ctl.add('ETAT AIG R1 0\nETAT LUM L 0\n');
    await Future<void>.delayed(Duration.zero);
    expect(ctl.rail('R1')!.etat, 0);
    expect(s.lumiere('L'), isFalse);
    expect(faux.envoye.length, avant, reason: 'les états reçus ne sont pas renvoyés');

    s.toutArreter();
    expect(faux.envoye.last, 'STOP');
    expect(s.section('S1').pct, 0);

    s.dispose();
    await liaison.deconnecter();
    expect(liaison.prete, isFalse);
  });

  group('V3.2 : audit ESP32 (CP2102)', () {
    Layout base(Map<String, String> pins) => plan('esp32', pins);
    List<String> textes(Layout l) =>
        [for (final p in validerCablage(l, resoudre, calculerTopologie(l, resoudre))) '${p.niveau.name}: ${p.texte}'];

    test('le plan par défaut utilise des GPIO sûrs : aucun avertissement ESP32', () {
      final t = textes(base(brochesEsp));
      expect(t.where((x) => x.contains('GPIO') && !x.contains('JD-VCC')), isEmpty, reason: '$t');
    });

    test('un relais commandé depuis GPIO34 (entrée seule) est une erreur', () {
      final l = base({...brochesEsp, 'in1': 'D34'});
      final t = textes(l);
      expect(t.any((x) => x.startsWith('erreur') && x.contains('GPIO34') && x.contains('entrée seule')), isTrue, reason: '$t');
      final fw = genererFirmware(l, resoudre, calculerTopologie(l, resoudre)).code;
      expect(fw, contains('GPIO34'));
    });

    test('GPIO12 refusé ; GPIO2, 5, 15 : avertissement de démarrage', () {
      expect(textes(base({...brochesEsp, 'led': 'D12'})).any((x) => x.startsWith('erreur') && x.contains('GPIO12')), isTrue);
      for (final n in [2, 5, 15]) {
        final t = textes(base({...brochesEsp, 'led': 'D$n'}));
        expect(t.any((x) => x.startsWith('avertissement') && x.contains('GPIO$n') && x.contains('strapping')), isTrue, reason: '$t');
      }
    });

    test('broches 6 à 11, 0, 1 et 3 absentes de la carte', () {
      final d = definitionComposant('esp32', const {})!;
      for (final n in [0, 1, 3, 6, 7, 8, 9, 10, 11]) {
        expect(d.broche('D$n'), isNull, reason: 'GPIO$n ne doit pas être proposée');
      }
      expect(d.broche('D34')!.entreeSeule, isTrue);
      expect(d.broche('D21')!.nom, 'GPIO21');
    });

    test('relais 5 V actif bas : VCC sur VIN = avertissement ; sur 3V3 = rappel JD-VCC', () {
      final l = base(brochesEsp);
      l.cablage.fils.add(Fil('V1', c('K', 'VCC'), c('M', 'VIN')));
      expect(textes(l).any((x) => x.startsWith('avertissement') && x.contains('3,3 V') && x.contains('JD-VCC')), isTrue);
      final l2 = base(brochesEsp);
      l2.cablage.fils.add(Fil('V2', c('K', 'VCC'), c('M', '3V3')));
      expect(textes(l2).any((x) => x.startsWith('info') && x.contains('cavalier JD-VCC')), isTrue);
    });

    test('5 V du L298N sur 3V3 = erreur', () {
      final l = base(brochesEsp);
      l.cablage.fils.add(Fil('V3', c('P', '5V'), c('M', '3V3')));
      expect(textes(l).any((x) => x.startsWith('erreur') && x.contains('3V3')), isTrue);
    });

    test('le croquis ESP32 refuse un paquet de cartes trop ancien', () {
      final l = base(brochesEsp);
      final code = genererFirmware(l, resoudre, calculerTopologie(l, resoudre)).code;
      expect(code, contains('ESP_ARDUINO_VERSION_MAJOR < 3'));
      final mega = plan('arduino_mega', brochesAvr);
      expect(genererFirmware(mega, resoudre, calculerTopologie(mega, resoudre)).code.contains('ESP_ARDUINO_VERSION_MAJOR'), isFalse);
    });
  });

  group('V3.2 : tensions d\'alimentation (B7/B8)', () {
    Layout avecDc(double t, {double? acV}) {
      final l = plan('arduino_mega', brochesAvr);
      l.cablage.composants.add(ComposantInstance(id: 'DC', type: 'alim_12v', nom: 'DC', params: {'tension': t}));
      l.cablage.fils
        ..add(Fil('X1', c('DC', 'P'), c('P', '12V')))
        ..add(Fil('X2', c('DC', 'M'), c('P', 'GND')));
      if (acV != null) l.cablage.composants.firstWhere((k) => k.id == 'AC').params['tension'] = acV;
      return l;
    }

    SourceSection source(Layout l) =>
        deduireMateriel(l, resoudre, calculerTopologie(l, resoudre)).sections.values.single;

    test('la tension réglée sur l\'alimentation continue est retrouvée par la simulation', () {
      final src = source(avecDc(14));
      expect(src.tensionAlim, 14);
      expect(tensionRailV(src, 50), closeTo(6.0, 1e-9)); // (14 − 2) × 50 %
      expect(tensionRailV(src, 0), 0);
    });

    test('la tension de rail est plafonnée (rail max 12 V)', () {
      final src = source(avecDc(16));
      expect(tensionRailV(src, 100), 12); // 14 V brut → plafonné
      expect(tensionRailV(src, 100, railMax: 20), closeTo(14, 1e-9));
      expect(pctMaxSection(src, 12), 85);
      final l = avecDc(16)..tensionDemarrageV = 0;
      final fw = genererFirmware(l, resoudre, calculerTopologie(l, resoudre)).code;
      expect(fw, contains('PCT_MAX_SEC[1] = {85};'));
      expect(fw, contains('constrain(pct, 0, PCT_MAX_SEC[i])'));
    });

    test('tension de démarrage : 1 % = 6 V, 100 % = rail max, 0 % = arrêt', () {
      final l = avecDc(19)..tensionRailMaxV = 14;
      expect(l.tensionDemarrageV, 6);
      final src = source(l);
      expect(tensionRailV(src, 0, railMax: 14, demarrage: 6), 0);
      expect(tensionRailV(src, 1, railMax: 14, demarrage: 6), closeTo(6, 1e-9));
      expect(tensionRailV(src, 100, railMax: 14, demarrage: 6), closeTo(14, 1e-9));
      final fw = genererFirmware(l, resoudre, calculerTopologie(l, resoudre)).code;
      expect(fw, contains('PCT_MIN_SEC[1] = {35};'));
      expect(fw, contains('PCT_MAX_SEC[1] = {82};'));
      expect(fw, contains('map(pct, 1, 100, PCT_MIN_SEC[i], PCT_MAX_SEC[i])'));
      expect(Layout.fromJson(l.toJson()).tensionDemarrageV, 6);
    });

    test('sans alimentation reconnue : 12 V par défaut', () {
      final l = plan('arduino_mega', brochesAvr);
      final src = source(l);
      expect(src.tensionAlim, isNull);
      expect(tensionRailV(src, 100), 10); // (12 − 2) × 100 %
    });

    test('validation : continu hors plage L298N et alternatif hors plage aiguillage', () {
      List<String> t(Layout l) =>
          [for (final p in validerCablage(l, resoudre, calculerTopologie(l, resoudre))) p.texte];
      expect(t(avecDc(12)).where((x) => x.contains('hors de la plage')), isEmpty);
      expect(t(avecDc(20)).any((x) => x.contains('hors de la plage admise (10 à 16 V)')), isTrue);
      expect(t(avecDc(12, acV: 8)).any((x) => x.contains('alternatif hors de la plage')), isTrue);
      expect(t(avecDc(12, acV: 16)).where((x) => x.contains('alternatif hors')), isEmpty);
    });

    test('la tension de rail maximale est sauvegardée dans le JSON', () {
      final l = avecDc(14)..tensionRailMaxV = 9.5;
      final l2 = Layout.fromJson(l.toJson());
      expect(l2.tensionRailMaxV, 9.5);
      expect(l2.cablage.composants.firstWhere((k) => k.id == 'DC').params['tension'], 14);
    });
  });

  group('V3.2 : boîtier Jouef (B13)', () {
    Layout avecBoitier({bool alimente = true, int n = 4}) {
      final l = Layout(id: 't', nom: 't');
      l.rails.add(RailInstance(id: 'R1', defId: 'a'));
      l.definitionsSecours
        ..['a'] = aig.json
        ..['d'] = droit.json;
      l.cablage.composants.addAll([
        ComposantInstance(id: 'AC', type: 'alim_16vac', nom: 'AC'),
        ComposantInstance(id: 'BX', type: 'boitier_jouef', nom: 'Boîtier', params: {'n': n}),
      ]);
      final pts = aig.pointsElectriques;
      final commun = pts.firstWhere((p) => p.role == 'moteur_commun').id;
      final bob = pts.where((p) => p.role == 'moteur_pos').map((p) => p.id).toList();
      var k = 0;
      void f(Borne a, Borne b) => l.cablage.fils.add(Fil('W${++k}', a, b));
      if (alimente) f(c('AC', 'AC1'), c('BX', 'COM'));
      f(c('BX', 'T1A'), Borne.rail('R1', bob[0]));
      f(c('BX', 'T1B'), Borne.rail('R1', bob[1]));
      f(c('AC', 'AC2'), Borne.rail('R1', commun));
      return l;
    }

    SimSession session(Layout l) => SimSession(
        EditorController(
            catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
            layout: l),
        liaison: Liaison(fabrique: (_) => FauxTransport(), periode: const Duration(hours: 1)));

    test('catalogue : 4 inverseurs = commun + 8 cosses ; n réglable', () {
      final d = definitionComposant('boitier_jouef', const {})!;
      expect(d.broches.length, 9);
      expect(d.broche('COM'), isNotNull);
      expect([for (var k = 1; k <= 4; k++) ...['T${k}A', 'T${k}B']].every((b) => d.broche(b) != null), isTrue);
      expect(kComposantsIntegres.any((x) => x.type == 'boitier_jouef'), isTrue);
      expect(definitionComposant('boitier_jouef', {'n': 2})!.broches.length, 5);
      expect(definitionComposant('boitier_jouef', {'n': 99})!.broches.length, 1 + 2 * kBoitierMax);
    });

    test('simulation : l\'inverseur commute l\'aiguillage câblé (commun alimenté en 16 V ~)', () {
      final l = avecBoitier();
      final s = session(l);
      final m = materielDe(s.c);
      expect(m.boitiers['R1']!.map((t) => t?.position), [0, 1]);
      expect(s.basculerBoitier('BX', 1, 1), isNull);
      expect(s.etatRail('R1'), 1);
      expect(s.boitierPos('BX', 1), 1);
      expect(s.basculerBoitier('BX', 1, 0), isNull);
      expect(s.etatRail('R1'), 0);
    });

    test('inverseur non câblé ou commun non alimenté : action refusée, rien ne change', () {
      final s = session(avecBoitier());
      final err = s.basculerBoitier('BX', 3, 0);
      expect(err, contains('n\'est relié à aucun moteur'));
      expect(s.etatRail('R1'), 0);
      final s2 = session(avecBoitier(alimente: false));
      expect(s2.basculerBoitier('BX', 1, 1), contains('Action refusée'));
      expect(s2.etatRail('R1'), 0);
      expect(materielDe(s2.c).problemes.any((x) => x.contains('commun n\'est pas relié')), isTrue);
    }, );

    test('validation : commun non alimenté, cosse sans bobine, rappel « à vérifier »', () {
      List<String> t(Layout l) =>
          [for (final p in validerCablage(l, resoudre, calculerTopologie(l, resoudre))) '${p.niveau.name}: ${p.texte}'];
      expect(t(avecBoitier()).any((x) => x.startsWith('info') && x.contains('à vérifier au multimètre')), isTrue);
      expect(t(avecBoitier(alimente: false)).any((x) => x.startsWith('avertissement') && x.contains('commun')), isTrue);
      final l = avecBoitier();
      l.cablage.fils.add(Fil('Z', c('BX', 'T2A'), c('AC', 'AC1')));
      expect(t(l).any((x) => x.contains('Inter 2 · A') && x.contains('aucune bobine')), isTrue);
    });

    test('JSON : le nombre d\'inverseurs est conservé', () {
      final l2 = Layout.fromJson(avecBoitier(n: 6).toJson());
      expect(l2.cablage.composant('BX')!.def!.broches.length, 13);
    });
  });

  group('V3.2 : carte cible du croquis (B14)', () {
    CodeArduino gen(Layout l, {String? cible}) =>
        genererFirmware(l, resoudre, calculerTopologie(l, resoudre), cible: cible);

    test('carte du câblage ou carte identique : croquis adapté', () {
      for (final (carte, pins) in [('arduino_mega', brochesAvr), ('arduino_uno', brochesAvr), ('esp32', brochesEsp)]) {
        final l = plan(carte, pins);
        expect(gen(l).adapte, isTrue, reason: '$carte : ${gen(l).incompatibilites}');
        expect(gen(l, cible: carte).adapte, isTrue);
      }
    });

    test('câblage Mega (D30) visé sur Uno : inadapté, signalé dans le croquis', () {
      final l = plan('arduino_mega', {...brochesAvr, 'btn1': 'D30'});
      expect(gen(l, cible: 'arduino_mega').adapte, isTrue);
      final r = gen(l, cible: 'arduino_uno');
      expect(r.adapte, isFalse);
      expect(r.incompatibilites.any((x) => x.contains('D30') && x.contains('n\'existe pas sur l\'Arduino Uno')), isTrue);
      expect(r.code, contains('INADAPTÉ'));
      expect(r.code, contains('Carte visée : Arduino Uno (arduino_uno)'));
      expect(r.avertissements.any((x) => x.contains('vise')), isTrue);
    });

    test('EN du L298N sur une broche sans PWM : inadapté (Uno D4), correct sur Mega D4', () {
      final pins = {...brochesAvr, 'in1': 'D2', 'en': 'D4'};
      final uno = gen(plan('arduino_uno', pins));
      expect(uno.incompatibilites.any((x) => x.contains('sans PWM')), isTrue, reason: '${uno.incompatibilites}');
      expect(gen(plan('arduino_mega', pins)).adapte, isTrue);
    });

    test('câblage Mega visé sur ESP32 : GPIO absents signalés', () {
      final r = gen(plan('arduino_mega', brochesAvr), cible: 'esp32');
      expect(r.adapte, isFalse);
      expect(r.incompatibilites.any((x) => x.contains('absent ou réservé sur l\'ESP32')), isTrue);
      expect(r.code, contains('#include <WiFi.h>'));
    });

    test('carte « autre » : croquis AVR générique sans contrôle de broche ; NFC refusé', () {
      final l = plan('arduino_mega', {...brochesAvr, 'btn1': 'D30'});
      final r = gen(l, cible: 'autre');
      expect(r.adapte, isTrue);
      expect(genererFirmware(l, resoudre, calculerTopologie(l, resoudre), cible: 'autre', nfc: true).adapte, isFalse);
    });

    test('liaison Wi-Fi sur une carte sans Wi-Fi : inadapté', () {
      final l = plan('arduino_uno', brochesAvr);
      l.interfaces.add(InterfaceArduino('I1', nom: 'Tablette', liaison: 'wifi'));
      l.cablage.composant('M')!.params['interface'] = 'I1';
      expect(gen(l).incompatibilites.any((x) => x.contains('Wi-Fi')), isTrue);
      expect(gen(plan('esp32', brochesEsp)..interfaces.add(InterfaceArduino('I1', liaison: 'wifi'))).adapte, isTrue);
    });

    test('la carte cible est enregistrée dans le JSON', () {
      final l = plan('arduino_mega', brochesAvr)..carteCible = 'esp32';
      expect(Layout.fromJson(l.toJson()).carteCible, 'esp32');
      expect(Layout.fromJson(plan('arduino_mega', brochesAvr).toJson()).carteCible, isNull);
    });
  });
}
