// V5.9 : cartes d'extension (Uno reliés au Mega), zones de câblage, câblage
// automatique par zone, firmware de la carte principale et des extensions.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/cablage/zones_ui.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/extensions.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/reseau_electrique.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/theme/theme.dart';

EditorController controleur(Layout l) => EditorController(
    catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
    layout: l);

ComposantInstance mega({double x = 0, double y = 900}) =>
    ComposantInstance(id: 'K1', type: 'arduino_mega', nom: 'Mega', x: x, y: y);

ComposantInstance uno(String id, {double x = 1500, double y = 900, Map<String, dynamic>? params}) =>
    ComposantInstance(id: id, type: 'arduino_uno', nom: 'Uno $id', x: x, y: y, params: {
      'extension': true,
      'liaison': 'uart',
      'serie': 2,
      ...?params,
    });

/// Deux groupes de voie séparés (« village » à gauche, « montagne » à droite),
/// chacun alimenté ; un Mega à gauche, un Uno d'extension dans la zone de droite.
EditorController deuxZones({bool extension = true}) {
  final l = Layout.nouveau('t', 't');
  l.rails
    ..add(RailInstance(id: 'R1', defId: 'jouef_droit', x: 100, y: 100))
    ..add(RailInstance(id: 'R2', defId: 'jouef_droit', x: 1500, y: 100));
  l.alimentations
    ..add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)))
    ..add(Alimentation('A2', const Emplacement.surRail('R2', 0, 20)));
  final c = controleur(l);
  final sMontagne = c.topo.sectionParAlim['A2']!;
  c.appliquer(() {
    c.layout.cablage.composants.add(mega());
    c.layout.cablage.composants.add(uno('K2', params: {'extension': extension}));
    c.layout.cablage.zones.add(ZoneCablage('Z1', 'Montagne', 1300, 800, 700, 500, sections: {sMontagne}));
  });
  return c;
}

void appliquer(EditorController c, ResultatAutocablage r) => c.appliquer(() {
      c.layout.cablage.composants
        ..clear()
        ..addAll(r.cablage.composants);
      c.layout.cablage.fils
        ..clear()
        ..addAll(r.cablage.fils);
      c.layout.cablage.zones
        ..clear()
        ..addAll(r.cablage.zones);
    });

void main() {
  group('6. zones : modèle', () {
    test('JSON : aller-retour, et absent des anciens fichiers', () {
      final cab = Cablage()..zones.add(ZoneCablage('Z1', 'Village', 10, 20, 300, 200, couleur: 0xFF27AE60, sections: {'S1'}));
      final b = Cablage.fromJson(cab.toJson());
      expect(b.zones, hasLength(1));
      expect(b.zones.first.nom, 'Village');
      expect(b.zones.first.sections, {'S1'});
      expect(b.zones.first.rect, const Rect.fromLTWH(10, 20, 300, 200));
      expect(Cablage().toJson().containsKey('zones'), isFalse);
      expect(Cablage.fromJson(Cablage().toJson()).zones, isEmpty);
    });

    test('un composant appartient à la plus petite zone qui contient son centre', () {
      final cab = Cablage()
        ..zones.addAll([
          ZoneCablage('Z1', 'Grande', 0, 0, 1000, 1000),
          ZoneCablage('Z2', 'Petite', 100, 100, 300, 300),
        ]);
      final dedans = ComposantInstance(id: 'K1', type: 'led', nom: 'a', x: 200, y: 200);
      final milieu = ComposantInstance(id: 'K2', type: 'led', nom: 'b', x: 700, y: 700);
      final dehors = ComposantInstance(id: 'K3', type: 'led', nom: 'c', x: 5000, y: 5000);
      expect(cab.zoneDe(dedans)?.id, 'Z2');
      expect(cab.zoneDe(milieu)?.id, 'Z1');
      expect(cab.zoneDe(dehors), isNull);
    });

    test('entourer : rectangle englobant avec marge', () {
      final a = ComposantInstance(id: 'K1', type: 'led', nom: 'a', x: 100, y: 100);
      final r = entourer([a], marge: 10)!;
      expect(r.contains(a.emprise.center), isTrue);
      expect(r.width, a.emprise.width + 20);
      expect(entourer(const []), isNull);
    });
  });

  group('6. extensions : calculs et contrôles', () {
    test('carteMaitre ignore les extensions ; ports et adresses libres', () {
      final l = Layout.nouveau('t', 't');
      l.cablage.composants.addAll([uno('K1'), ComposantInstance(id: 'K9', type: 'arduino_mega', nom: 'Mega')]);
      expect(carteMaitre(l)?.id, 'K9');
      expect(extensionsDe(l).map((k) => k.id), ['K1']);
      expect(prochaineSerie(l), 1);
      l.pontEsp32 = true;
      expect(prochaineSerie(l), 3);
      l.cablage.composants.add(uno('K3', params: {'liaison': 'i2c', 'adresse': 8}));
      expect(prochaineAdresse(l), 9);
    });

    test('capacité : Uno 18, moins 2 en I2C ; Mega diminué par les liaisons', () {
      final l = Layout.nouveau('t', 't');
      final m = mega();
      final u = uno('K2');
      final ui = uno('K3', params: {'liaison': 'i2c', 'adresse': 9});
      l.cablage.composants.addAll([m, u, ui]);
      expect(capaciteBroches(u, l), 18);
      expect(capaciteBroches(ui, l), 16);
      expect(capaciteBroches(m, l), 68 - 2 - 2);
    });

    test('problèmes : port en double, adresse en double, NFC, Uno comme carte principale', () {
      final l = Layout.nouveau('t', 't');
      l.cablage.composants.addAll([mega(), uno('K2'), uno('K3')]);
      expect(problemesExtensions(l).any((t) => t.contains('même port série')), isTrue);
      l.cablage.composants
        ..clear()
        ..addAll([
          mega(),
          uno('K2', params: {'liaison': 'i2c', 'adresse': 36}),
          uno('K3', params: {'liaison': 'i2c', 'adresse': 36}),
        ]);
      final p = problemesExtensions(l);
      expect(p.any((t) => t.contains('même adresse')), isTrue);
      expect(p.any((t) => t.contains('PN532')), isTrue);
      l.cablage.composants
        ..clear()
        ..addAll([ComposantInstance(id: 'K1', type: 'arduino_uno', nom: 'Uno principal'), uno('K2')]);
      expect(problemesExtensions(l).any((t) => t.contains('Mega')), isTrue);
    });

    test('problèmes : Serial1 pris par le pont ESP32, extension hors zone', () {
      final l = Layout.nouveau('t', 't');
      l.pontEsp32 = true;
      l.cablage.composants.addAll([mega(), uno('K2', params: {'serie': 1})]);
      l.cablage.zones.add(ZoneCablage('Z1', 'Ailleurs', 5000, 5000, 100, 100));
      final p = problemesExtensions(l);
      expect(p.any((t) => t.contains('pont ESP32')), isTrue);
      expect(p.any((t) => t.contains('dans une zone')), isTrue);
    });

    test('zone trop chargée : avertissement de capacité', () {
      final l = Layout.nouveau('t', 't');
      l.cablage.composants.addAll([mega(), uno('K2')]);
      l.cablage.zones.add(ZoneCablage('Z1', 'Dense', 1300, 800, 700, 500));
      for (var i = 0; i < 30; i++) {
        l.cablage.composants.add(ComposantInstance(id: 'L$i', type: 'led', nom: 'L$i', x: 1350, y: 850));
      }
      expect(problemesExtensions(l).any((t) => t.contains('broches demandées')), isTrue);
    });
  });

  group('6. câblage automatique par zone', () {
    test('sans extension : une seule carte câble tout (comportement inchangé)', () {
      final c = deuxZones(extension: false);
      expect(extensionsDe(c.layout), isEmpty);
      appliquer(c, autocabler(c.layout, c.def, c.topo));
      final m1 = deduireMateriel(c.layout, c.def, c.topo, carte: 'K1');
      expect(m1.sections.keys, containsAll([c.topo.sectionParAlim['A1'], c.topo.sectionParAlim['A2']]));
    });

    test('l\'Uno de la zone câble la section de la zone, le Mega le reste', () {
      final c = deuxZones();
      final sVillage = c.topo.sectionParAlim['A1']!, sMontagne = c.topo.sectionParAlim['A2']!;
      final r = autocabler(c.layout, c.def, c.topo);
      appliquer(c, r);
      final mMega = deduireMateriel(c.layout, c.def, c.topo, carte: 'K1');
      final mUno = deduireMateriel(c.layout, c.def, c.topo, carte: 'K2');
      expect(mUno.sections.keys, [sMontagne]);
      expect(mMega.sections.keys, [sVillage]);
      expect(r.impossibles, isEmpty);
    });

    test('les modules ajoutés pour l\'extension sont rangés dans sa zone', () {
      final c = deuxZones();
      final r = autocabler(c.layout, c.def, c.topo);
      appliquer(c, r);
      final z = c.layout.cablage.zones.first;
      final modules = [for (final k in r.ajoutes) if (k.type == 'l298n') k];
      expect(modules, hasLength(2));
      expect(modules.where((k) => z.rect.contains(k.emprise.center)), hasLength(1));
      // La zone entoure toujours ses composants.
      for (final k in composantsDeZone(c.layout.cablage, z)) {
        expect(z.rect.inflate(1).contains(k.emprise.center), isTrue);
      }
    });

    test('Uno posé hors de toute zone : il ne reçoit rien et une remarque l\'explique', () {
      final c = deuxZones();
      c.appliquer(() => c.layout.cablage.composant('K2')!
        ..x = 9000
        ..y = 9000);
      final r = autocabler(c.layout, c.def, c.topo);
      appliquer(c, r);
      expect(deduireMateriel(c.layout, c.def, c.topo, carte: 'K2').sections, isEmpty);
      expect(r.remarques.any((t) => t.contains('hors de toute zone')), isTrue);
    });

    test('relancer ne change plus rien (idempotent)', () {
      final c = deuxZones();
      appliquer(c, autocabler(c.layout, c.def, c.topo));
      final fils = c.layout.cablage.fils.length;
      final r2 = autocabler(c.layout, c.def, c.topo);
      expect(r2.filsAjoutes, 0);
      expect(r2.cablage.fils.length, fils);
    });
  });

  group('6. firmware : carte principale et extensions', () {
    String code(EditorController c, String carte) {
      final r = genererFirmware(c.layout, c.def, c.topo, carte: carte);
      return r.code;
    }

    EditorController cablee({String liaison = 'uart'}) {
      final c = deuxZones();
      c.appliquer(() => c.layout.cablage.composant('K2')!.params
        ..['liaison'] = liaison
        ..['adresse'] = 9
        ..['serie'] = 3);
      appliquer(c, autocabler(c.layout, c.def, c.topo));
      return c;
    }

    test('maître UART : relais vers Serial3 et reprise des lignes ETAT datées', () {
      final c = cablee();
      final s = code(c, 'K1');
      expect(s, contains('void relayer(const char* ligne)'));
      expect(s, contains('Serial3.println(ligne);'));
      expect(s, contains('Serial3.begin('));
      expect(s, contains('lireExtension(Serial3, tamponSerie3);'));
      expect(s, contains('relayer(ligne); executer(ligne);'));
      // V6.8 : les aiguillages passent par une file commune à toutes les cartes.
      expect(s, contains('recevoir(tp.t);'));
      expect(s, contains('gererAttenteAig();'));
      expect(s, contains('t - debutDistant >= dureeDistant'));
      expect(s, contains('millis() - age'));
    });

    test('extension UART : silencieuse sauf lignes ETAT, événements datés par leur âge', () {
      final c = cablee();
      final s = code(c, 'K2');
      expect(s, contains('if (s.startsWith("ETAT ")) Serial.println(s);'));
      expect(s, isNot(contains('relayer(')));
    });

    test('maître et extension I2C : bus, adresse, files', () {
      final c = cablee(liaison: 'i2c');
      final m = code(c, 'K1'), e = code(c, 'K2');
      expect(m, contains('#include <Wire.h>'));
      expect(m, contains('envoyerI2c(9, ligne);'));
      expect(m, contains('sonderI2c(9, tamponI2c9)'));
      expect(m, contains('Wire.begin();'));
      expect(e, contains('const uint8_t ADRESSE_I2C = 9;'));
      expect(e, contains('Wire.onReceive(surReception);'));
      expect(e, contains('Wire.onRequest(surDemande);'));
      expect(e, contains('lireI2c(tamponI2c);'));
      expect(e, contains('if (s.startsWith("ETAT ")) sortieI2c(s);'));
    });

    test('sans extension : aucun code de relais', () {
      final c = deuxZones(extension: false);
      appliquer(c, autocabler(c.layout, c.def, c.topo));
      final s = code(c, 'K1');
      expect(s, isNot(contains('relayer(')));
      expect(s, isNot(contains('lireExtension')));
    });

    test('maître : un élément inconnu répond OK (il peut appartenir à une extension)', () {
      final c = cablee();
      expect(code(c, 'K1'), isNot(contains('ERR:element inconnu')));
      expect(code(c, 'K2'), contains('ERR:element inconnu'));
    });
  });

  group('6. interface', () {
    testWidgets('dialogue des zones : ajouter, renommer, choisir une section, supprimer', (t) async {
      final c = deuxZones(extension: false);
      c.appliquer(() => c.layout.cablage.zones.clear());
      await t.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Builder(builder: (ctx) => Scaffold(body: TextButton(onPressed: () => dialogueZones(ctx, c), child: const Text('ouvrir')))),
      ));
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('zone-ajouter')));
      await t.pumpAndSettle();
      expect(c.layout.cablage.zones, hasLength(1));
      final z = c.layout.cablage.zones.first;
      final sid = c.layout.sections.first.id;
      await t.ensureVisible(find.byKey(ValueKey('zone-section-${z.id}-$sid')));
      await t.tap(find.byKey(ValueKey('zone-section-${z.id}-$sid')));
      await t.pumpAndSettle();
      expect(z.sections, {sid});
      await t.ensureVisible(find.byKey(ValueKey('zone-suppr-${z.id}')));
      await t.tap(find.byKey(ValueKey('zone-suppr-${z.id}')));
      await t.pumpAndSettle();
      expect(c.layout.cablage.zones, isEmpty);
    });
  });
}
