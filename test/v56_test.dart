// V5.6 : réglages du croquis (Wi-Fi, temps, fonctions, PN532 sur le pont ESP32),
// aide et dialogue. Les croquis produits sont écrits dans build/croquis pour
// être compilés par la CI (arduino-cli).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/aide_croquis.dart';
import 'package:reseaux/logic/arduino_codegen.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/options_croquis.dart';
import 'package:reseaux/screens/dialogue_firmware.dart';
import 'package:reseaux/theme/theme.dart';

import 'firmware_test.dart' show plan, brochesAvr, brochesEsp, resoudre, ecrire;

CodeArduino genere(Layout l, {OptionsCroquis? opt, bool nfc = false, bool pont = false, String? cible}) =>
    genererFirmware(l, resoudre, calculerTopologie(l, resoudre), opt: opt, nfc: nfc, pont: pont, cible: cible);

void main() {
  group('OptionsCroquis', () {
    test('valeurs par défaut : rien d\'enregistré', () {
      expect(OptionsCroquis().toJson(), isEmpty);
      expect(OptionsCroquis().verifier(), isEmpty);
      expect(Layout.nouveau('t', 't').toJson()['electrique'], isNot(contains('croquis')));
    });

    test('aller-retour dans le plan', () {
      final l = Layout.nouveau('t', 't');
      l.croquis
        ..modeWifi = 'station'
        ..ssid = 'MaBox'
        ..cle = 'motdepasse1'
        ..ipFixe = '192.168.1.50'
        ..passerelle = '192.168.1.1'
        ..impulsionMs = 350
        ..debogage = false
        ..detecteurs = false
        ..nfcSurEsp = true
        ..irq = 5
        ..delaiLectureMs = 80;
      final relu = Layout.fromJson(l.toJson()).croquis;
      expect(relu.toJson(), l.croquis.toJson());
      expect((relu.station, relu.ssid, relu.impulsionMs, relu.debogage, relu.detecteurs), (true, 'MaBox', 350, false, false));
      expect((relu.nfcSurEsp, relu.irq, relu.reset, relu.delaiLecture(), relu.delaiLecture(pont: true)), (true, 5, null, 80, 80));
      expect(OptionsCroquis().delaiLecture(), 500);
      expect(OptionsCroquis().delaiLecture(pont: true), 100);
      // Un plan d'avant V5.6 se relit avec les valeurs par défaut.
      expect(Layout.fromJson(Layout.nouveau('t', 't').toJson()).croquis.toJson(), isEmpty);
    });

    test('vérification des valeurs', () {
      expect((OptionsCroquis()..ssid = '').verifier(), isNotEmpty);
      expect((OptionsCroquis()..cle = 'court').verifier(), isNotEmpty);
      expect((OptionsCroquis()..impulsionMs = 10).verifier(), isNotEmpty);
      expect((OptionsCroquis()..port = 70000).verifier(), isNotEmpty);
      expect((OptionsCroquis()..debit = 4800).verifier(), isNotEmpty);
      final o = OptionsCroquis()
        ..modeWifi = 'station'
        ..ipFixe = '192.168.1.50';
      expect(o.verifier().single, contains('passerelle'));
      o.passerelle = '192.168.1.1';
      expect(o.verifier(), isEmpty);
      o.ipFixe = '192.168.1.300';
      expect(o.verifier().single, contains('invalide'));
      expect(OptionsCroquis.octets('10.0.0.1'), [10, 0, 0, 1]);
      expect(OptionsCroquis.octets('10.0.0'), isNull);
    });

    test('remplacer ramène aux valeurs d\'un autre jeu', () {
      final o = OptionsCroquis()
        ..impulsionMs = 400
        ..sda = 25;
      o.remplacer(OptionsCroquis());
      expect(o.toJson(), isEmpty);
    });
  });

  group('croquis de pilotage', () {
    test('réglages de temps, débit et débogage', () {
      final l = plan('arduino_uno', brochesAvr);
      final o = OptionsCroquis()
        ..impulsionMs = 350
        ..reposMs = 400
        ..chienMs = 5000
        ..debit = 9600
        ..debogage = false;
      final r = genere(l, opt: o);
      expect(r.code, contains('IMPULSION_MS = 350;'));
      expect(r.code, contains('REPOS_MS = 400;'));
      expect(r.code, contains('CHIEN_DE_GARDE_MS = 5000;'));
      expect(r.code, contains('Serial.begin(9600);'));
      expect(r.code, contains('void dbg(const String& s) { }'));
      expect(r.code, contains('DBG BOBINE ON'));
      ecrire('uno_options_temps', r.code);
      // Par défaut : comme avant.
      final d = genere(l).code;
      expect(d, contains('IMPULSION_MS = 200;'));
      expect(d, contains('CHIEN_DE_GARDE_MS = 3000'));
      expect(d, contains('Serial.begin(115200);'));
      expect(d, contains('void dbg(const String& s) { envoyer(s); }'));
    });

    test('fonctions retirées : avertissement et croquis allégé', () {
      final l = plan('arduino_mega', brochesAvr);
      final o = OptionsCroquis()
        ..boutons = false
        ..lumieres = false;
      final r = genere(l, opt: o);
      expect(r.code, contains('const int NB_BTN = 0;'));
      expect(r.code, contains('const int NB_LUM = 0;'));
      expect(r.avertissements.join('\n'), contains('Retiré du croquis : Boutons physiques (3 dans le plan)'));
      expect(r.avertissements.join('\n'), contains('Retiré du croquis : Lumières (1 dans le plan)'));
      expect(r.adapte, isTrue);
      ecrire('mega_fonctions_retirees', r.code);
    });

    test('Wi-Fi de l\'ESP32 : point d\'accès, box avec IP fixe, port', () {
      final l = plan('esp32', brochesEsp);
      final ap = genere(l, opt: OptionsCroquis()..port = 4444).code;
      expect(ap, contains('WiFi.softAP(WIFI_NOM, WIFI_CLE);'));
      expect(ap, contains('WiFiServer serveur(4444);'));
      expect(ap, isNot(contains('WIFI_STA')));
      final o = OptionsCroquis()
        ..modeWifi = 'station'
        ..ssid = 'Ma "box"'
        ..cle = 'motdepasse1'
        ..ipFixe = '192.168.1.50'
        ..passerelle = '192.168.1.1';
      final st = genere(l, opt: o).code;
      expect(st, contains('WiFi.mode(WIFI_STA);'));
      expect(st, contains(r'const char* WIFI_NOM = "Ma \"box\"";'));
      expect(st, contains('WiFi.config(IPAddress(192, 168, 1, 50), IPAddress(192, 168, 1, 1), IPAddress(255, 255, 255, 0));'));
      expect(st, contains('WiFi.softAP("Reseaux", "trains1234");')); // secours
      ecrire('esp32_pilotage_box', st);
      final dhcp = genere(l, opt: OptionsCroquis()..modeWifi = 'station').code;
      expect(dhcp, isNot(contains('WiFi.config')));
    });

    test('broches du PN532 modifiées, conflits signalés', () {
      final l = plan('arduino_mega', brochesAvr);
      final o = OptionsCroquis()
        ..irq = 22
        ..reset = 23
        ..scanMs = 40
        ..delaiLectureMs = 300
        ..absences = 5;
      final r = genere(l, opt: o, nfc: true);
      expect(r.code, contains('Adafruit_PN532 lecteur(22, 23);'));
      expect(r.code, contains('dernierScan < 40'));
      expect(r.code, contains('&len, 300);'));
      expect(r.code, contains('++absences >= 5'));
      expect(r.code, contains('IRQ=22 RSTO=23'));
      ecrire('mega_nfc_broches', r.code);
      final memes = OptionsCroquis()
        ..irq = 4
        ..reset = 4;
      final deux = genere(l, opt: memes, nfc: true);
      expect(deux.adapte, isFalse);
      expect(deux.incompatibilites.join(), contains('même broche'));
      // SDA / SCL ne bougent pas sur AVR.
      final avr = brochesNfcAvec('arduino_uno', OptionsCroquis()..sda = 7);
      expect((avr.sda, avr.scl), (18, 19));
      final autres = OptionsCroquis()
        ..sda = 25
        ..scl = 26;
      final esp = brochesNfcAvec('esp32', autres);
      expect((esp.sda, esp.scl, esp.irq, esp.reset), (25, 26, 4, 13));
    });
  });

  group('pont ESP32', () {
    test('sans lecteur : comme avant, avec le débit et le Wi-Fi réglables', () {
      final code = croquisPontEsp32();
      expect(code, contains(r"'\n'"));
      expect(code, contains('Serial2.begin(115200, SERIAL_8N1, 16, 17);'));
      expect(code, contains('WiFi.softAP(WIFI_NOM, WIFI_CLE);'));
      expect(code, isNot(contains('Adafruit_PN532')));
      final o = OptionsCroquis()
        ..debit = 9600
        ..port = 5000
        ..modeWifi = 'station';
      final st = croquisPontEsp32(opt: o, typeArduino: 'arduino_uno');
      expect(st, contains('Serial2.begin(9600, SERIAL_8N1, 16, 17);'));
      expect(st, contains('WiFiServer serveur(5000);'));
      expect(st, contains('WiFi.mode(WIFI_STA);'));
      expect(st, contains('Serial.println(String("DBG WIFI adresse ")'));
      expect(st, contains('Uno : D0'));
      expect(st, isNot(contains('Mega : 19')));
      ecrire('esp32_pont_box', st);
    });

    test('avec le PN532 : l\'ESP32 annonce lui-même les tags', () {
      final code = croquisPontEsp32(nfc: true, typeArduino: 'arduino_mega');
      expect(code, contains('#include <Adafruit_PN532.h>'));
      expect(code, contains('Adafruit_PN532 lecteur(4, 13);'));
      expect(code, contains('Wire.begin(21, 22);'));
      expect(code, contains('annoncer("LIBRE");'));
      expect(code, contains('annoncer("OK:PN532");'));
      expect(code, contains('annoncer(s);'));
      expect(code, contains('Serial2.setRxBufferSize(1024);'));
      expect(code, contains('&len, 100);')); // attente courte : le relais série ne doit pas attendre
      expect(code, contains('if (versArduino == "STOP") etatLecteur();'));
      expect(code, contains('gererNfc();'));
      ecrire('esp32_pont_nfc', code);
      final o = OptionsCroquis()
        ..sda = 25
        ..scl = 26
        ..irq = 27
        ..reset = 33
        ..scanMs = 50
        ..delaiLectureMs = 150
        ..absences = 4;
      final perso = croquisPontEsp32(opt: o, nfc: true);
      expect(perso, contains('Adafruit_PN532 lecteur(27, 33);'));
      expect(perso, contains('Wire.begin(25, 26);'));
      expect(perso, contains('dernierScan < 50'));
      expect(perso, contains('&len, 150);'));
      expect(perso, contains('++absences >= 4'));
      ecrire('esp32_pont_nfc_perso', perso);
    });

    test('broches du PN532 sur le pont : celles du port série sont refusées', () {
      expect(problemesPont(OptionsCroquis(), nfc: true), isEmpty);
      expect(problemesPont(OptionsCroquis()..sda = 16, nfc: true).join(), contains('liaison série du pont'));
      expect(problemesPont(OptionsCroquis()..irq = 1, nfc: true).join(), contains('GPIO1'));
      expect(problemesPont(OptionsCroquis()..sda = 16, nfc: false), isEmpty);
    });

    test('l\'Arduino n\'embarque plus le lecteur quand il est sur l\'ESP32', () {
      final l = plan('arduino_uno', brochesAvr);
      final arduino = genere(l, pont: true).code; // nfc: false, comme le fait le dialogue
      expect(arduino, isNot(contains('Adafruit_PN532')));
      expect(arduino, contains('Serial.begin(115200);'));
    });
  });

  group('aide', () {
    test('chaque réglage du dialogue a son explication', () {
      for (final k in [
        'carte', 'cible', 'nfc', 'pont', 'nfcSurEsp', 'modeWifi', 'ssid', 'cle', 'port', 'ipFixe', 'impulsionMs',
        'reposMs', 'chienMs', 'debit', 'boutons', 'lumieres', 'feux', 'passages', 'detecteurs', 'son', 'debogage',
        'sda', 'scl', 'irq', 'reset', 'scanMs', 'delaiLecture', 'absences',
      ]) {
        expect(kAideOptions[k], isNotNull, reason: k);
        expect(kAideOptions[k]!.texte.length, greaterThan(30), reason: k);
      }
    });

    test('câblage : PN532 sur l\'ESP32 du pont, tableau du pont, connexion', () {
      final op = OptionsCroquis()..irq = 27;
      final b = blocsCablage(op, typeCarte: 'arduino_uno', pont: true, nfcSurPont: true);
      expect(b.map((x) => x.titre), [
        'Pont ESP32 ↔ ${nomCarte('arduino_uno')}',
        'Lecteur PN532 → ${nomCarte('esp32')}',
        'Connexion de l\'application',
      ]);
      final pn = b[1].lignes;
      expect(pn.firstWhere((x) => x[0] == 'IRQ')[1], 'GPIO27');
      expect(pn.firstWhere((x) => x[0] == 'VCC')[1], '3V3');
      expect(b[0].lignes.any((x) => x.contains('Uno D0 (RX)')), isTrue);
      expect(b[0].notes.join(), contains('D0 et D1'));
      final sur = blocsCablage(OptionsCroquis(), typeCarte: 'arduino_mega', nfcSurCarte: true);
      expect(sur.first.titre, contains(nomCarte('arduino_mega')));
      expect(sur.first.lignes.firstWhere((x) => x[0] == 'SDA')[1], 'D20');
      final box = blocsCablage(OptionsCroquis()..modeWifi = 'station', typeCarte: 'esp32').last;
      expect(box.lignes.firstWhere((x) => x[0] == 'Adresse (hôte)')[1], contains('DBG WIFI'));
      expect(box.notes.join(), contains('15 s'));
    });

    test('guide de téléversement et dépannage', () {
      final uno = guideTeleversement('arduino_uno', pont: true, nfcSurPont: true);
      expect(uno.join('\n'), contains('Arduino Uno'));
      expect(uno.join('\n'), contains('D0 et D1'));
      expect(uno.join('\n'), contains('Croquis ESP32'));
      expect(guideTeleversement('esp32').join('\n'), contains('BOOT'));
      expect(guideTeleversement('arduino_mega', nfc: true).join('\n'), contains('Adafruit PN532'));
      expect(kDepannage.length, greaterThanOrEqualTo(8));
      expect(kDepannage.every((d) => d.pistes.isNotEmpty), isTrue);
    });
  });

  testWidgets('dialogue : simple par défaut, PN532 sur l\'ESP32, avancé, aide', (t) async {
    t.view.physicalSize = const Size(1600, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final l = Layout.nouveau('t', 't');
    l.cablage.composants.add(ComposantInstance(id: 'M', type: 'arduino_uno', nom: 'Carte'));
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null), layout: l);
    await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Builder(
          builder: (ctx) => Scaffold(body: Center(child: TextButton(onPressed: () => dialogueFirmware(ctx, c), child: const Text('ouvrir'))))),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    expect(find.text('Croquis de pilotage'), findsOneWidget);
    for (final n in ['Réglages', 'Câblage', 'Code', 'Aide']) {
      expect(find.text(n), findsOneWidget);
    }
    // Mode simple : pas de réglage détaillé.
    expect(find.text('Sécurité et temps'), findsNothing);
    expect(find.textContaining('Les valeurs par défaut conviennent'), findsOneWidget);
    expect(find.byKey(const ValueKey('nfc-sur-esp')), findsNothing);

    await t.tap(find.byKey(const ValueKey('avec-nfc')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pont-esp32')));
    await t.pumpAndSettle();
    expect(l.avecNfc && l.pontEsp32, isTrue);
    expect(find.byKey(const ValueKey('nfc-sur-esp')), findsOneWidget);
    await t.tap(find.text('l\'ESP32'));
    await t.pumpAndSettle();
    expect(l.croquis.nfcSurEsp, isTrue);

    // Avancé : sections, champs validés, aide ⓘ.
    await t.tap(find.byKey(const ValueKey('mode-avance')));
    await t.pumpAndSettle();
    expect(find.text('Sécurité et temps'), findsOneWidget);
    expect(find.text('Lecteur PN532'), findsOneWidget);
    await t.tap(find.text('Sécurité et temps'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('opt-impulsionMs-0')), '350');
    await t.pumpAndSettle();
    expect(l.croquis.impulsionMs, 350);
    await t.enterText(find.byKey(const ValueKey('opt-impulsionMs-0')), '5');
    await t.pumpAndSettle();
    expect(l.croquis.impulsionMs, 350); // valeur invalide ignorée
    await t.tap(find.byKey(const ValueKey('aide-impulsionMs')));
    await t.pumpAndSettle();
    expect(find.text('Impulsion d\'aiguillage'), findsWidgets);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('options-defaut')), 200,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first);
    await t.tap(find.byKey(const ValueKey('options-defaut')));
    await t.pumpAndSettle();
    expect(l.croquis.impulsionMs, 200);
    expect(l.croquis.nfcSurEsp, isTrue); // le choix de la carte du lecteur reste

    // Câblage, code des deux cartes, aide.
    await t.tap(find.text('Câblage'));
    await t.pumpAndSettle();
    expect(find.textContaining('Lecteur PN532'), findsWidgets);
    await t.tap(find.text('Code'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('code-pont')), findsOneWidget);
    await t.tap(find.text('ESP32 (pont)'));
    await t.pumpAndSettle();
    expect(find.textContaining('Adafruit_PN532 lecteur(4, 13)'), findsOneWidget);
    await t.tap(find.text('Aide'));
    await t.pumpAndSettle();
    expect(find.text('Dépannage'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
