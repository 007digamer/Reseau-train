// V5.8 : chien de garde, conduite douce, incidents, mode invité, sauvegardes,
// synchronisation.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/conduite.dart';
import 'package:reseaux/logic/incidents.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/options_croquis.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/incidents_ui.dart';
import 'package:reseaux/screens/invite_view.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/nfc.dart';
import 'package:reseaux/services/sauvegardes.dart';
import 'package:reseaux/services/synchro.dart';
import 'package:reseaux/theme/theme.dart';

EditorController ligne() {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 6; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  for (final (i, r) in ['R1', 'R3', 'R5'].indexed) {
    l.automatismes.points.add(PointDetecteur('D${i + 1}', 'ILS ${i + 1}', Emplacement.surRail(r, 0, 111)));
  }
  l.trains.addAll([TrainSimple('T1', nom: 'Rouge'), TrainSimple('T2', nom: 'Bleu')]);
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

class Banc {
  Banc(this.c, {Liaison? liaison}) {
    s = SimSession(c, liaison: liaison ?? Liaison(periode: const Duration(hours: 1)), horloge: () => temps);
    for (final id in {...c.topo.sectionsAlimentees}) {
      s.commanderSection(id, pct: 50, avant: true);
    }
  }
  final EditorController c;
  late final SimSession s;
  DateTime temps = DateTime(2026);

  String get sid => c.topo.sectionsAlimentees.first;

  void attendre(int ms) {
    temps = temps.add(Duration(milliseconds: ms));
    s.avancerTrains();
  }

  void ils(String id, int ms) {
    s.signalerDetecteur(id, true, ms: ms);
    s.signalerDetecteur(id, false, ms: ms + 20);
  }

  TrainSimple train(String id) => c.layout.trains.firstWhere((t) => t.id == id);
}

class Faux implements TransportSerie {
  final ctl = StreamController<String>.broadcast(sync: true);
  final envoye = <String>[];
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
  group('1. chien de garde', () {
    test('délai par défaut : 5 s, réglable', () {
      expect(OptionsCroquis().chienMs, 5000);
    });

    test('la carte coupe la traction : le plan s\'arrête et l\'incident est signalé', () async {
      final faux = Faux();
      final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
      await l.connecter();
      faux.ctl.add('PRET Reseaux 3\n');
      expect(l.prete, isTrue);
      final b = Banc(ligne(), liaison: l);
      expect(b.s.section(b.sid).pct, 50);
      faux.ctl.add('ERR:application muette, traction coupee\n');
      await Future<void>.delayed(Duration.zero);
      expect(b.s.section(b.sid).pct, 0);
      expect(b.s.incidents.map((i) => i.cle), contains('coupure'));
      expect(b.s.incidents.first.gravite, GraviteIncident.arret);
      b.s.dispose();
    });

    test('liaison perdue en roulant : traction remise à zéro, rien ne repart seul', () async {
      final faux = Faux();
      final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
      await l.connecter();
      faux.ctl.add('PRET Reseaux 3\n');
      final b = Banc(ligne(), liaison: l);
      faux.ctl.addError('câble débranché');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(l.prete, isFalse);
      expect(b.s.section(b.sid).pct, 0);
      expect(b.s.incidents.map((i) => i.cle), contains('coupure'));
      b.s.dispose();
    });

    test('à l\'arrêt, une coupure ne crée pas d\'incident inutile', () async {
      final faux = Faux();
      final l = Liaison(fabrique: (_) => faux, periode: const Duration(hours: 1));
      await l.connecter();
      faux.ctl.add('PRET Reseaux 3\n');
      final b = Banc(ligne(), liaison: l);
      b.s.toutArreter();
      faux.ctl.add('ERR:application muette, traction coupee\n');
      await Future<void>.delayed(Duration.zero);
      expect(b.s.incidents, isEmpty);
      b.s.dispose();
    });
  });

  group('2. conduite douce', () {
    test('rampe : montée, descente, jamais au-delà de la cible', () {
      expect(pasRampe(0, 100, 20, 25, 1), 20);
      expect(pasRampe(90, 100, 20, 25, 1), 100);
      expect(pasRampe(50, 0, 20, 25, 1), 25);
      expect(pasRampe(10, 0, 20, 25, 1), 0);
      expect(pasRampe(40, 40, 20, 25, 1), 40);
      expect(pasRampe(40, 100, 20, 25, 0), 40);
    });

    test('plafond : courbe, gare, plancher de 20 %', () {
      final r = ReglagesConduite()
        ..ralentirCourbes = true
        ..facteurCourbe = 0.5
        ..ralentirGares = true
        ..facteurGare = 0.8;
      expect(plafonner(80, r), 80);
      expect(plafonner(80, r, courbe: true), 40);
      expect(plafonner(80, r, courbe: true, gare: true), 40); // le plus fort seulement
      expect(plafonner(80, r, gare: true), 64);
      expect(plafonner(30, r, courbe: true), 20); // plancher
      expect(plafonner(10, r, courbe: true), 10); // déjà sous le plancher
      expect(plafonner(80, ReglagesConduite(), courbe: true), 80); // option désactivée
    });

    test('réglages et préréglages enregistrés dans le plan', () {
      expect(ReglagesConduite().parDefaut, isTrue);
      expect(Automatismes().toJson().containsKey('conduite'), isFalse);
      final a = Automatismes();
      a.conduite
        ..ralentirCourbes = true
        ..facteurCourbe = 0.6
        ..progressive = false;
      final r = Automatismes.fromJson(a.toJson());
      expect(r.conduite.ralentirCourbes, isTrue);
      expect(r.conduite.facteurCourbe, 0.6);
      expect(r.conduite.progressive, isFalse);
      final t = TrainSimple('T1')..presets = [20, 50, 90];
      expect(TrainSimple.fromJson(t.toJson()).presets, [20, 50, 90]);
      expect(TrainSimple('T2').toJson().containsKey('presets'), isFalse);
      expect(TrainSimple.fromJson(TrainSimple('T3').toJson()).presets, [25, 45, 75]);
    });

    test('accélération progressive de la section', () {
      final b = Banc(ligne());
      b.s.piloterSection(b.sid, pct: 100);
      expect(b.s.section(b.sid).pct, 50); // rien d'instantané
      b.temps = b.temps.add(const Duration(seconds: 1));
      b.s.avancerRampe();
      expect(b.s.section(b.sid).pct, 70); // 20 % par seconde par défaut
      for (var i = 0; i < 4; i++) {
        b.temps = b.temps.add(const Duration(seconds: 1));
        b.s.avancerRampe();
      }
      expect(b.s.section(b.sid).pct, 100);
      b.s.piloterSection(b.sid, pct: 0);
      b.temps = b.temps.add(const Duration(seconds: 1));
      b.s.avancerRampe();
      expect(b.s.section(b.sid).pct, 75); // freine à 25 % par seconde
      b.s.dispose();
    });

    test('le sens ne s\'inverse qu\'à l\'arrêt, puis le train repart', () {
      final b = Banc(ligne());
      expect(b.s.section(b.sid).avant, isTrue);
      b.s.piloterSection(b.sid, avant: false);
      expect(b.s.sensVoulu(b.sid), isFalse);
      expect(b.s.section(b.sid).avant, isTrue); // polarité inchangée à 50 %
      var inverse = false;
      for (var i = 0; i < 12 && !inverse; i++) {
        b.temps = b.temps.add(const Duration(seconds: 1));
        b.s.avancerRampe();
        if (!b.s.section(b.sid).avant) {
          inverse = true;
          expect(b.s.section(b.sid).pct, 0); // inversé arrêté
        }
      }
      expect(inverse, isTrue);
      for (var i = 0; i < 4; i++) {
        b.temps = b.temps.add(const Duration(seconds: 1));
        b.s.avancerRampe();
      }
      expect(b.s.section(b.sid).pct, 50); // repart à la puissance d'avant
      b.s.dispose();
    });

    test('sans progressivité : commande immédiate ; arrêt d\'urgence immédiat', () {
      final b = Banc(ligne());
      b.c.layout.automatismes.conduite.progressive = false;
      b.s.piloterSection(b.sid, pct: 100);
      expect(b.s.section(b.sid).pct, 100);
      b.c.layout.automatismes.conduite.progressive = true;
      b.s.piloterSection(b.sid, pct: 20);
      b.s.toutArreter();
      expect(b.s.section(b.sid).pct, 0);
      b.temps = b.temps.add(const Duration(seconds: 3));
      b.s.avancerRampe(); // la consigne a été purgée : rien ne repart
      expect(b.s.section(b.sid).pct, 0);
      b.s.dispose();
    });
  });

  group('3. reprise sur erreur', () {
    test('journal : pas de doublon, plus grave d\'abord', () {
      final j = JournalIncidents();
      expect(j.signaler(Incident(cle: 'a', gravite: GraviteIncident.info, titre: 'a')), isTrue);
      expect(j.signaler(Incident(cle: 'b', gravite: GraviteIncident.arret, titre: 'b')), isTrue);
      expect(j.signaler(Incident(cle: 'a', gravite: GraviteIncident.info, titre: 'a2')), isFalse);
      expect(j.actifs.map((i) => i.cle), ['b', 'a']);
      expect(j.actifs.last.titre, 'a2');
      expect(j.compteurs['a'], 2);
      expect(j.resoudre('b'), isTrue);
      expect(j.resoudre('b'), isFalse);
    });

    test('ILS manqué : train recalé sur le suivant et incident signalé', () {
      final b = Banc(ligne());
      b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      b.ils('D1', 1000);
      b.attendre(500);
      b.ils('D3', 9000); // D2 n'a rien vu
      expect(b.s.incidents.map((i) => i.cle), contains('manque:D2'));
      expect(b.s.incidents.firstWhere((i) => i.cle == 'manque:D2').gravite, GraviteIncident.info);
      b.s.dispose();
    });

    test('train détecté sans être attendu : incident avec choix du train', () {
      final b = Banc(ligne());
      b.ils('D2', 1000);
      expect(b.c.suivi.inconnus, hasLength(1));
      final i = b.s.incidents.firstWhere((x) => x.cle.startsWith('inconnu:'));
      final u = b.c.suivi.inconnus.single;
      final action = i.actions.firstWhere((a) => a.libelle == 'C\'est Rouge');
      b.s.executerAction(i, action);
      expect(b.c.suivi.inconnus, isEmpty);
      expect(b.train('T1').position, isNotNull);
      expect(u.id.startsWith('?'), isTrue);
      expect(b.s.incidents.where((x) => x.cle.startsWith('inconnu:')), isEmpty);
      b.s.dispose();
    });

    test('deux trains dans un canton : incident, écarté sans revenir, refermé quand c\'est réglé', () {
      final b = Banc(ligne());
      b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      b.s.placerTrain('T2', const PointVoie('R2', 0, 20));
      b.attendre(100);
      final cle = 'double:${b.sid}';
      expect(b.s.incidents.map((i) => i.cle), contains(cle));
      expect(b.s.section(b.sid).pct, 50); // deux trains connus : pas d'arrêt automatique
      final i = b.s.incidents.firstWhere((x) => x.cle == cle);
      b.s.executerAction(i, i.actions.firstWhere((a) => a.libelle == 'Les deux sont là'));
      b.attendre(100);
      expect(b.s.incidents.map((x) => x.cle), isNot(contains(cle)));
      b.s.retirerTrain('T2');
      b.attendre(100);
      b.s.placerTrain('T2', const PointVoie('R2', 0, 20));
      b.attendre(100);
      expect(b.s.incidents.map((x) => x.cle), contains(cle)); // nouvelle situation, nouvel incident
      b.s.dispose();
    });

    test('anti-collision active : le canton à deux trains est arrêté', () {
      final c = ligne();
      c.layout.automatismes.antiCollision = true;
      final b = Banc(c);
      b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      b.s.placerTrain('T2', const PointVoie('R2', 0, 20));
      b.attendre(100);
      expect(b.s.section(b.sid).pct, 0);
      b.s.dispose();
    });

    test('position incertaine : incident, puis arrêt de la section après le délai', () {
      final b = Banc(ligne());
      b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      b.c.suivi.etat(b.train('T1')).incertain = true;
      b.attendre(100);
      expect(b.s.incidents.map((i) => i.cle), contains('incertain:T1'));
      expect(b.s.incidents.first.gravite, GraviteIncident.attention);
      expect(b.s.section(b.sid).pct, 50);
      b.attendre(9000);
      expect(b.s.section(b.sid).pct, 0);
      expect(b.s.incidents.firstWhere((i) => i.cle == 'incertain:T1').gravite, GraviteIncident.arret);
      // « Il est bien là » : la position est de nouveau jugée fiable.
      final i = b.s.incidents.firstWhere((x) => x.cle == 'incertain:T1');
      b.s.executerAction(i, i.actions.firstWhere((a) => a.libelle == 'Il est bien là'));
      b.attendre(100);
      expect(b.s.incidents.where((x) => x.cle == 'incertain:T1'), isEmpty);
      b.s.dispose();
    });

    test('arrêt automatique désactivable', () {
      final b = Banc(ligne());
      b.c.layout.automatismes.conduite.arretSiIncertain = false;
      b.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      b.c.suivi.etat(b.train('T1')).incertain = true;
      b.attendre(100);
      b.attendre(20000);
      expect(b.s.section(b.sid).pct, 50);
      b.s.dispose();
    });

    testWidgets('bandeau : un geste règle l\'incident', (tester) async {
      final b = Banc(ligne());
      var fait = false;
      b.s.signaler(Incident(
          cle: 'x', gravite: GraviteIncident.attention, titre: 'Titre test', actions: [ActionIncident('Faire', () => fait = true)]));
      await tester.pumpWidget(MaterialApp(
          theme: construireTheme(Brightness.light), home: Scaffold(body: BandeauIncidents(session: b.s))));
      expect(find.text('Titre test'), findsOneWidget);
      await tester.tap(find.text('Faire'));
      await tester.pump();
      expect(fait, isTrue);
      expect(find.text('Titre test'), findsNothing);
      b.s.dispose();
    });
  });

  group('4. mode invité', () {
    testWidgets('contrôles réservés à la conduite, sortie seulement par appui long', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var sorti = false;
      await tester.pumpWidget(MaterialApp(
          theme: construireTheme(Brightness.light),
          home: Scaffold(body: InviteView(c: ligne(), onSortir: () => sorti = true))));
      await tester.pump();
      expect(find.text('Mode invité'), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-arret-urgence')), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-auto')), findsOneWidget);
      // Rien de l'édition : ni onglets, ni menu, ni croquis, ni débogage.
      for (final interdit in ['Conception', 'Trains', 'Câblage', 'Croquis', 'Débogage', 'Catalogue']) {
        expect(find.textContaining(interdit), findsNothing, reason: interdit);
      }
      // Un simple toucher sur le cadenas ne quitte pas.
      await tester.tap(find.byKey(const ValueKey('invite-cadenas')));
      await tester.pump(const Duration(seconds: 1));
      expect(sorti, isFalse);
      // Appui relâché avant 3 s : rien.
      final court = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('invite-cadenas'))));
      await tester.pump(const Duration(seconds: 2));
      await court.up();
      await tester.pump(const Duration(seconds: 2));
      expect(sorti, isFalse);
      // Appui de 3 s : sortie.
      final long = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('invite-cadenas'))));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(sorti, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(sorti, isTrue);
      await long.up();
    });
  });

  group('5. sauvegardes et synchronisation', () {
    test('noms de sauvegarde : écriture, lecture, motif nettoyé', () {
      final n = nomFichierSauvegarde(DateTime(2026, 12, 18, 14, 5, 9), 'avant-import');
      expect(n, '20261218-140509_avant-import.json');
      final l = lireNomSauvegarde(n)!;
      expect(l.$1, DateTime(2026, 12, 18, 14, 5, 9));
      expect(l.$2, 'avant-import');
      expect(nomFichierSauvegarde(DateTime(2026, 1, 2, 3, 4, 5), 'Éa/ b'), '20260102-030405_ab.json');
      expect(lireNomSauvegarde('parametres.json'), isNull);
    });

    test('rotation : seuls les plus récents sont gardés, les fichiers étrangers sont ignorés', () {
      final noms = [
        for (var i = 1; i <= 35; i++) nomFichierSauvegarde(DateTime(2026, 1, 1, 0, i), 'auto'),
        'notes.txt',
      ];
      final sup = aSupprimer(noms);
      expect(sup, hasLength(5));
      expect(sup.first, nomFichierSauvegarde(DateTime(2026, 1, 1, 0, 1), 'auto'));
      expect(sup, isNot(contains('notes.txt')));
      expect(aSupprimer(noms.take(10).toList()), isEmpty);
    });

    test('sauvegarde automatique : jamais deux en moins de 15 minutes', () {
      final t = DateTime(2026, 12, 18, 12);
      expect(sauvegardeDue(null, t), isTrue);
      expect(sauvegardeDue(t, t.add(const Duration(minutes: 14))), isFalse);
      expect(sauvegardeDue(t, t.add(const Duration(minutes: 15))), isTrue);
    });

    test('synchro : le plus récent l\'emporte, identiques ignorés', () {
      final t = DateTime(2026, 12, 18, 12);
      final actions = planifierSynchro([
        ('a', 'Seul ici', t),
        ('b', 'Plus récent ici', t.add(const Duration(hours: 1))),
        ('c', 'Plus récent là-bas', t),
        ('d', 'Pareil', t),
      ], [
        InfoDistant('b', 'Plus récent ici', t, 10),
        InfoDistant('c', 'Plus récent là-bas', t.add(const Duration(minutes: 5)), 10),
        InfoDistant('d', 'Pareil', t.add(const Duration(seconds: 1)), 10),
        InfoDistant('e', 'Seul là-bas', t, 10),
      ]);
      SensSynchro sens(String id) => actions.firstWhere((a) => a.id == id).sens;
      expect(sens('a'), SensSynchro.envoyer);
      expect(sens('b'), SensSynchro.envoyer);
      expect(sens('c'), SensSynchro.recevoir);
      expect(sens('d'), SensSynchro.identique);
      expect(sens('e'), SensSynchro.recevoir);
      expect(actions, hasLength(5));
    });

    test('identifiants de réseau sûrs (pas de chemin)', () {
      expect(idValide('p1766000000000'), isTrue);
      expect(idValide('../secret'), isFalse);
      expect(idValide('a/b'), isFalse);
      expect(idValide(''), isFalse);
    });
  });
}
