// V5.9 : feux plus petits, découverte automatique de l'autre appareil (synchro),
// mode invité sobre, itinéraires gare à gare, pilotage par train, extensions Uno.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/auto_trains.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/parcours.dart';
import 'package:reseaux/logic/planificateur.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/automatismes.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/sons.dart';
import 'package:reseaux/model/geometry.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/screens/automatismes_ui.dart';
import 'package:reseaux/screens/itineraires_ui.dart';
import 'package:reseaux/screens/panneau_pilotage.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/services/synchro.dart';
import 'package:reseaux/theme/theme.dart';

/// Six rails droits alimentés, deux trains.
EditorController reseauTest() {
  final l = Layout.nouveau('t', 't');
  for (var i = 0; i < 6; i++) {
    l.rails.add(RailInstance(id: 'R${i + 1}', defId: 'jouef_droit', x: 200.0 + 222 * i, y: 200));
  }
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  l.trains.addAll([TrainSimple('T1', nom: 'Rouge'), TrainSimple('T2', nom: 'Bleu')]);
  return EditorController(
      catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
      layout: l);
}

Future<void> afficherSim(WidgetTester t, EditorController c, {bool invite = false, VoidCallback? surSortie}) async {
  t.view.physicalSize = const Size(1280, 720);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Scaffold(
          body: SimulationView(
              c: c,
              plein: true,
              invite: invite,
              onPlein: (_) {},
              onQuitter: () {},
              onSortirInvite: surSortie))));
  await t.pumpAndSettle();
}


/// Pose [id] (type [defId]) de sorte que son connecteur [cb] touche le connecteur [ca] de [a].
RailInstance relier(Layout l, Catalogue cat, RailInstance a, int ca, String id, String defId, int cb) {
  TrackDef d(String x) => EditorController(catalogue: cat, layout: Layout.nouveau('x', 'x')).def(x);
  final pa = d(a.defId).connecteurs.firstWhere((c) => c.id == ca).pose.toWorld(a.pose);
  final pb = d(defId).connecteurs.firstWhere((c) => c.id == cb).pose;
  final cap = normDeg(pa.cap + 180 - pb.cap);
  final dec = rotateOffset(Offset(pb.x, pb.y), cap);
  final r = RailInstance(id: id, defId: defId, x: pa.x - dec.dx, y: pa.y - dec.dy, cap: cap);
  l.rails.add(r);
  return r;
}

class FauxSonneur implements Sonneur {
  @override
  void jouer(List<Son> sons, ReglagesSons r) {}
  @override
  void taire() {}
  @override
  void dispose() {}
}

class Gare3 {
  final EditorController c;
  final PlanVoie v;
  final TrackDef aig;
  final int talon, droit, devie; // connecteurs de l'aiguillage
  Gare3(this.c, this.v, this.aig, this.talon, this.droit, this.devie);
}

/// R1 -> aiguillage S1 (talon côté R1) -> Ra (tout droit) et Rb (dévié).
/// [coupureB] : une coupure isole Rb.
Gare3 gare3({bool coupureB = false, bool cablee = false}) {
  final cat = Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null);
  final l = Layout.nouveau('t', 't');
  final tmp = EditorController(catalogue: cat, layout: Layout.nouveau('x', 'x'));
  final aig = tmp.def('jouef_aig_g');
  final talon = aig.chemins[0].de, droit = aig.chemins[0].vers, devie = aig.chemins[1].vers;
  final dr = tmp.def('jouef_droit');
  final r1 = RailInstance(id: 'R1', defId: 'jouef_droit', x: 100, y: 300);
  l.rails.add(r1);
  final s1 = relier(l, cat, r1, dr.chemins[0].vers, 'S1', 'jouef_aig_g', talon);
  relier(l, cat, s1, droit, 'Ra', 'jouef_droit', dr.chemins[0].de);
  relier(l, cat, s1, devie, 'Rb', 'jouef_droit', dr.chemins[0].de);
  l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
  if (coupureB) {
    l.coupures.add(Coupure('C1', Emplacement.jonction('Rb', dr.chemins[0].de)));
    l.alimentations.add(Alimentation('A2', const Emplacement.surRail('Rb', 0, 20)));
  }
  l.automatismes.gares
    ..add(Gare('GR', 'Départ', const Emplacement.surRail('R1', 0, 100)))
    ..add(Gare('GB', 'Dévié', const Emplacement.surRail('Rb', 0, 100)))
    ..add(Gare('GA', 'Droit', const Emplacement.surRail('Ra', 0, 100)));
  l.trains.addAll([TrainSimple('T1', nom: 'Rouge'), TrainSimple('T2', nom: 'Bleu')]);
  final c = EditorController(catalogue: cat, layout: l);
  if (cablee) {
    final r = autocabler(c.layout, c.def, c.topo);
    c.appliquer(() {
      c.layout.cablage.composants
        ..clear()
        ..addAll(r.cablage.composants);
      c.layout.cablage.fils
        ..clear()
        ..addAll(r.cablage.fils);
    });
  }
  return Gare3(c, c.planVoie, c.def('jouef_aig_g'), talon, droit, devie);
}

void main() {

  group('3. pilotage par train', () {
    SimSession session(EditorController c) {
      c.layout.automatismes.conduite.progressive = false; // consigne appliquée tout de suite
      return SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), sonneur: FauxSonneur());
    }

    // T1 en bout de l'aiguillage dévié, juste avant la section isolée de Rb.
    ({Gare3 g, SimSession s, String main, String sb}) scene() {
      final g = gare3(coupureB: true, cablee: true);
      final s = session(g.c);
      final main = g.c.topo.sectionParSegment[cleSegment('R1', 0, 0)]!;
      final sb = g.c.topo.sectionParSegment[cleSegment('Rb', 0, 0)]!;
      g.c.reglerEtatRail('S1', g.aig.etats.indexWhere((e) => e.contains(1)));
      s.commanderSection(main, pct: 0, avant: true);
      s.commanderSection(sb, pct: 0, avant: true);
      return (g: g, s: s, main: main, sb: sb);
    }

    test('la consigne du train commande la section où il roule', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      x.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      expect(x.s.pilotage.piloter('T1', pct: 40, avant: true), isNull);
      expect(x.s.section(x.main).pct, 40);
      expect(x.s.pilotage.puissance(x.g.c.layout.trains.first), 40);
      expect(x.s.pilotage.piloter('T1', pct: 0), isNull);
      expect(x.s.section(x.main).pct, 0);
      x.s.dispose();
    });

    test('la section suivante est alimentée avant l\'arrivée, la section quittée est coupée', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      final longueur = x.g.aig.chemins[1].geom.length;
      x.s.placerTrain('T1', PointVoie('S1', 1, longueur - 40));
      x.s.pilotage.piloter('T1', pct: 60, avant: true);
      expect(x.s.section(x.main).pct, 60);
      expect(x.s.section(x.sb).pct, 60, reason: 'Rb est à moins de 150 mm : alimentée d\'avance');
      x.s.dispose();
    });

    test('section devant occupée par un autre train : pas d\'alimentation, avertissement', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      final longueur = x.g.aig.chemins[1].geom.length;
      x.s.placerTrain('T1', PointVoie('S1', 1, longueur - 40));
      x.s.placerTrain('T2', const PointVoie('Rb', 0, 100));
      x.s.pilotage.piloter('T1', pct: 60, avant: true);
      expect(x.s.section(x.sb).pct, 0, reason: 'T2 occupe Rb : on n\'y envoie pas de courant');
      // « devant occupée » ou « même section » selon la longueur du train : dans les deux cas Bleu est cité.
      expect(x.s.pilotage.avertissements['T1'], contains('Bleu'));
      x.s.dispose();
    });

    test('un autre train de la même section est signalé (un train par section)', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      x.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      x.s.placerTrain('T2', const PointVoie('Ra', 0, 100));
      x.s.pilotage.piloter('T1', pct: 30, avant: true);
      expect(x.s.pilotage.avertissements['T1'], contains('Même section'));
      x.s.dispose();
    });

    test('commande directe de la section : reprend la main sur le train ; Rendre coupe', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      x.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      x.s.pilotage.piloter('T1', pct: 40, avant: true);
      expect(x.s.pilotage.estPilote('T1'), isTrue);
      x.s.commanderSection(x.main, pct: 10);
      expect(x.s.pilotage.estPilote('T1'), isFalse);
      expect(x.s.section(x.main).pct, 10);
      x.s.pilotage.piloter('T1', pct: 50);
      x.s.pilotage.liberer('T1');
      expect(x.s.section(x.main).pct, 0);
      x.s.dispose();
    });

    test('refus : train non posé', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      expect(x.s.pilotage.piloter('T1', pct: 10), contains('pas posé'));
      expect(x.s.pilotage.piloter('ZZ', pct: 10), isNotNull);
      x.s.dispose();
    });

    test('un train piloté à la main interrompt sa propre mission', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final x = scene();
      x.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      final it = Itineraire('I1', 'Test', null, [EtapeItineraire('GB'), EtapeItineraire('GR')], 'T1');
      expect(x.s.missions.lancer(it), isNull);
      x.s.ticAuto();
      expect(x.s.missions.enCours('I1'), isTrue);
      x.s.pilotage.piloter('T1', pct: 20);
      x.s.ticAuto();
      expect(x.s.missions.enCours('I1'), isFalse);
      expect(x.s.missions.de('I1')!.message, contains('repris à la main'));
      x.s.dispose();
    });

    testWidgets('panneau Conduire : un curseur et des préréglages par train', (t) async {
      final x = scene();
      x.s.placerTrain('T1', const PointVoie('R1', 0, 20));
      t.view.physicalSize = const Size(1000, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          theme: construireTheme(Brightness.light),
          home: Scaffold(body: SizedBox(width: 420, child: PanneauPilotage(session: x.s, onFermer: () {})))));
      await t.pump();
      expect(find.byKey(const ValueKey('train-vitesse-T1')), findsOneWidget);
      expect(find.byKey(const ValueKey('train-vitesse-T2')), findsNothing); // pas posé
      await t.ensureVisible(find.byKey(const ValueKey('train-preset-1-T1')));
      await t.tap(find.byKey(const ValueKey('train-preset-1-T1')));
      await t.pump();
      expect(x.s.pilotage.estPilote('T1'), isTrue);
      expect(x.s.section(x.main).pct, x.g.c.layout.trains.first.presets[1].round());
      await t.tap(find.byKey(const ValueKey('train-stop-T1')));
      await t.pump();
      expect(x.s.section(x.main).pct, 0);
      x.s.dispose();
    });
  });

  group('2. missions (simulation)', () {
    SimSession session(EditorController c, DateTime Function() h) =>
        SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), horloge: h, sonneur: FauxSonneur());

    test('aiguillage réglé tout seul, arrêt à la gare visée seulement, fin de mission', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final g = gare3(cablee: true);
      final c = g.c;
      var temps = DateTime(2026);
      final s = session(c, () => temps);
      void attendre(double sec) {
        for (var i = 0; i < sec * 10; i++) {
          temps = temps.add(const Duration(milliseconds: 100));
          s.ticAuto();
        }
      }

      final sid = c.topo.sectionsAlimentees.single;
      s.commanderSection(sid, pct: 0, avant: true);
      s.placerTrain('T1', const PointVoie('R1', 0, 20));
      final it = Itineraire('I1', 'Test', null, [EtapeItineraire('GB'), EtapeItineraire('GR')],
          'T1', ModeItineraire.uneFois, 1)
        ..vitesse = 50;
      expect(s.missions.lancer(it), isNull);
      expect(s.pilote!.solo, isTrue);
      expect(s.modeAuto, isFalse); // simple itinéraire : pas le mode auto libre
      attendre(8);
      final m = s.missions.de('I1')!;
      expect(m.etat, EtatMission.roule, reason: m.message);
      expect(c.rail('S1')!.etat, g.aig.etats.indexWhere((e) => e.contains(1)));
      expect(s.pilote!.cibles['T1'], 'GB');
      expect(s.pilote!.vitessesMission['T1'], 50);
      expect(s.section(sid).pct, greaterThan(0));
      // Une autre gare sur la route n'arrête pas le train.
      expect(s.pilote!.arriveDetecteur('T1', 'GA'), isFalse);
      expect(s.pilote!.arriveDetecteur('T1', 'GB'), isTrue);
      attendre(10);
      expect(m.idx, 0);
      expect(m.etat, isIn([EtatMission.enGare, EtatMission.cherche, EtatMission.aiguillages, EtatMission.roule]));
      s.dispose();
    });

    test('chemin occupé par un autre train : attente, puis départ quand il est libre', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final g = gare3(coupureB: true, cablee: true);
      final c = g.c;
      var temps = DateTime(2026);
      final s = session(c, () => temps);
      void attendre(double sec) {
        for (var i = 0; i < sec * 10; i++) {
          temps = temps.add(const Duration(milliseconds: 100));
          s.ticAuto();
        }
      }

      final secs = c.topo.sectionsAlimentees;
      final sid = c.topo.sectionParSegment[cleSegment('R1', 0, 0)]!;
      expect(secs, contains(sid));
      s.commanderSection(sid, pct: 0, avant: true);
      s.placerTrain('T1', const PointVoie('R1', 0, 20));
      s.placerTrain('T2', const PointVoie('Rb', 0, 100));
      final it = Itineraire('I1', 'Test', null, [EtapeItineraire('GB'), EtapeItineraire('GR')], 'T1');
      expect(s.missions.lancer(it), isNull);
      attendre(5);
      final m = s.missions.de('I1')!;
      expect(m.etat, EtatMission.cherche);
      expect(m.message, contains('Aucun chemin libre'));
      expect(c.rail('S1')!.etat, 0); // l'aiguillage n'a pas bougé
      c.suivi.retirer(c.layout, 'T2');
      attendre(5);
      expect(m.etat, isNot(EtatMission.cherche), reason: m.message);
      s.dispose();
    });

    test('refus : itinéraire sans train, sans gare, train déjà occupé', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final g = gare3(cablee: true);
      final s = session(g.c, DateTime.now);
      expect(s.missions.lancer(Itineraire('I1', 'x', null, [EtapeItineraire('GB'), EtapeItineraire('GR')])),
          contains('Choisis un train'));
      expect(s.missions.lancer(Itineraire('I1', 'x', null, [EtapeItineraire('GB'), EtapeItineraire('ZZ')], 'T1')),
          contains('introuvable'));
      expect(s.missions.lancer(Itineraire('I1', 'x', null, [EtapeItineraire('GB'), EtapeItineraire('GR')], 'T1')),
          contains('pas posé'));
      s.dispose();
    });


    testWidgets('éditeur d\'itinéraire : création de gare à gare, ajout d\'une étape', (t) async {
      final g = gare3(cablee: true);
      final c = g.c;
      t.view.physicalSize = const Size(1280, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          theme: construireTheme(Brightness.light),
          home: Scaffold(
              body: Builder(
                  builder: (ctx) => TextButton(
                      key: const ValueKey('ouvrir'), onPressed: () => editerItineraireGares(ctx, c), child: const Text('x'))))));
      await t.tap(find.byKey(const ValueKey('ouvrir')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('it-nom')), 'Navette');
      await t.ensureVisible(find.byKey(const ValueKey('it-ajout-gare')));
      await t.tap(find.byKey(const ValueKey('it-ajout-gare')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('it-gare-2')), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('it-enregistrer')));
      await t.tap(find.byKey(const ValueKey('it-enregistrer')));
      await t.pumpAndSettle();
      final it = c.layout.automatismes.itineraires.single;
      expect(it.nom, 'Navette');
      expect(it.gareAGare, isTrue);
      expect(it.etapes.length, 3);
      expect(resumeItineraire(c, it), contains('→'));
    });

    testWidgets('panneau : lancer puis arrêter un itinéraire ; l\'invité peut lancer sans modifier', (t) async {
      final g = gare3(cablee: true);
      final c = g.c;
      c.layout.automatismes.itineraires.add(Itineraire('I1', 'Navette', null, [EtapeItineraire('GB'), EtapeItineraire('GR')]));
      final s = SimSession(c, liaison: Liaison(periode: const Duration(hours: 1)), sonneur: FauxSonneur());
      s.placerTrain('T1', const PointVoie('R1', 0, 20));
      t.view.physicalSize = const Size(900, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Future<void> montrer(bool invite) => t.pumpWidget(MaterialApp(
          theme: construireTheme(Brightness.light),
          home: Scaffold(
              body: ListenableBuilder(
                  listenable: s,
                  builder: (ctx, _) => ListView(children: sectionsAutomatismes(ctx, s, invite: invite))))));
      await montrer(true);
      expect(find.byKey(const ValueKey('itineraire-I1')), findsOneWidget);
      expect(find.byKey(const ValueKey('itineraire-nouveau')), findsNothing);
      expect(find.byTooltip('Modifier'), findsNothing);
      await montrer(false);
      expect(find.byKey(const ValueKey('itineraire-nouveau')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('itineraire-I1'))); // un seul train posé : pas de question
      await t.pump();
      expect(s.missions.enCours('I1'), isTrue);
      expect(find.textContaining('Arrêter'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('itineraire-I1')));
      await t.pump();
      expect(s.missions.enCours('I1'), isFalse);
      s.dispose();
    });

    test('itinéraire enregistré avec le plan (étapes, mode, départ)', () {
      final it = Itineraire('I1', 'Boucle', null, [EtapeItineraire('G1', attente: 5), EtapeItineraire('G2', arret: false, vitesse: 30)],
          'T1', ModeItineraire.allerRetour, 10, 60, ChoixChemin.moinsAiguillages, {'S2'}, false, DepartItineraire.heure, 600);
      final b = Itineraire.fromJson(it.toJson());
      expect(b.gareAGare, isTrue);
      expect(b.etapes[0].attente, 5);
      expect(b.etapes[1].arret, isFalse);
      expect(b.etapes[1].vitesse, 30);
      expect(b.mode, ModeItineraire.allerRetour);
      expect(b.chemin, ChoixChemin.moinsAiguillages);
      expect(b.eviter, {'S2'});
      expect(b.reroutage, isFalse);
      expect(b.depart, DepartItineraire.heure);
      expect(b.heure, 600);
      // Ancien format inchangé.
      final vieux = Itineraire.fromJson(Itineraire('I2', 'Ancien', {'R3': 1}).toJson());
      expect(vieux.gareAGare, isFalse);
      expect(vieux.positions, {'R3': 1});
    });

    test('promenade : le mode auto libre choisit une branche libre', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final g = gare3(cablee: true);
      final c = g.c;
      var temps = DateTime(2026);
      final s = session(c, () => temps);
      final sid = c.topo.sectionsAlimentees.single;
      s.commanderSection(sid, pct: 0, avant: true);
      s.placerTrain('T1', const PointVoie('R1', 0, 20));
      expect(s.demarrerAuto(), isNull);
      for (var i = 0; i < 40; i++) {
        temps = temps.add(const Duration(milliseconds: 100));
        s.ticAuto();
      }
      // L'aiguillage est dans l'une de ses deux positions (jamais bloqué hors plage).
      expect(c.rail('S1')!.etat, inInclusiveRange(0, g.aig.etats.length - 1));
      expect(s.modeAuto, isTrue);
      s.dispose();
    });
  });

  group('2. planificateur d\'itinéraires', () {
    int etatDe(Gare3 g, int chemin) => g.aig.etats.indexWhere((e) => e.contains(chemin));

    test('tout droit puis dévié : les aiguillages sont déduits du trajet', () {
      final g = gare3();
      final dep = const PointVoie('R1', 0, 20, 1);
      final pl = Planificateur(g.v);
      final a = pl.chercher(dep, const Emplacement.surRail('Ra', 0, 100));
      final b = pl.chercher(dep, const Emplacement.surRail('Rb', 0, 100));
      expect(a, isNotNull);
      expect(b, isNotNull);
      expect(a!.aiguillages, {'S1': etatDe(g, 0)});
      expect(b!.aiguillages, {'S1': etatDe(g, 1)});
      expect(a.rails, containsAll(['R1', 'S1', 'Ra']));
      expect(b.longueur, greaterThan(100));
    });

    test('une position imposée par un autre train interdit le chemin', () {
      final g = gare3();
      final pl = Planificateur(g.v);
      final r = pl.chercher(const PointVoie('R1', 0, 20, 1), const Emplacement.surRail('Rb', 0, 100),
          imposes: {'S1': etatDe(g, 0)});
      expect(r, isNull);
      final ok = pl.chercher(const PointVoie('R1', 0, 20, 1), const Emplacement.surRail('Rb', 0, 100),
          imposes: {'S1': etatDe(g, 1)});
      expect(ok, isNotNull);
      expect(ok!.aiguillages, isEmpty); // déjà dans la bonne position : rien à commander
    });

    test('section bloquée : chemin refusé, mais l\'autre branche reste libre', () {
      final g = gare3(coupureB: true);
      final sb = g.c.topo.sectionParSegment[cleSegment('Rb', 0, 0)];
      final s1 = g.c.topo.sectionParSegment[cleSegment('R1', 0, 0)];
      expect(sb, isNotNull);
      expect(sb, isNot(s1));
      final pl = Planificateur(g.v);
      const dep = PointVoie('R1', 0, 20, 1);
      expect(pl.chercher(dep, const Emplacement.surRail('Rb', 0, 100), bloquees: {sb!}), isNull);
      expect(pl.chercher(dep, const Emplacement.surRail('Ra', 0, 100), bloquees: {sb}), isNotNull);
      // La section du départ ne bloque jamais.
      expect(pl.chercher(dep, const Emplacement.surRail('Ra', 0, 100), bloquees: {s1!}), isNotNull);
    });

    test('demi-tour : un train tourné vers le bout de voie repart dans l\'autre sens', () {
      final g = gare3();
      final pl = Planificateur(g.v);
      // Sur Ra, tourné vers l'extrémité libre : la cible R1 est derrière lui.
      // Ra est reliée à l'aiguillage par son connecteur « de » : le bout libre est « vers » (sens +1).
      const dep = PointVoie('Ra', 0, 100, 1);
      expect(pl.chercher(dep, const Emplacement.surRail('R1', 0, 100)), isNull);
      final via = pl.chercherVia(dep, [const Emplacement.surRail('R1', 0, 100)]);
      expect(via, isNotNull);
      expect(via!.demiTour, isTrue);
      expect(pl.chercherVia(dep, [const Emplacement.surRail('R1', 0, 100)], demiTourPermis: false), isNull);
    });

    test('plusieurs gares : les étapes se suivent', () {
      final g = gare3();
      final pl = Planificateur(g.v);
      final r = pl.chercherVia(const PointVoie('R1', 0, 20, 1),
          [const Emplacement.surRail('R1', 0, 150), const Emplacement.surRail('Rb', 0, 100)],
          demiTourPermis: false);
      expect(r, isNotNull);
      expect(r!.aiguillages, {'S1': etatDe(g, 1)});
    });
  });
  group('3. mode invité = simulation plein écran', () {
    testWidgets('menu : ni débogage, ni autre mode invité, ni sortie du plein écran', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-pilotage')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-vue')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-auto')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-lumieres')), findsOneWidget);
      for (final interdit in ['menu-debug', 'menu-invite', 'menu-quitter']) {
        expect(find.byKey(ValueKey(interdit)), findsNothing, reason: interdit);
      }
      expect(find.text('Quitter le mode invité'), findsOneWidget);
    });

    testWidgets('hors invité : le menu normal est inchangé', (t) async {
      await afficherSim(t, reseauTest());
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-debug')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-quitter')), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-sortie')), findsNothing);
    });

    testWidgets('sortie : appui long de 3 s, soulignement qui avance, appui court sans effet', (t) async {
      var sorti = false;
      await afficherSim(t, reseauTest(), invite: true, surSortie: () => sorti = true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      final centre = t.getCenter(find.byKey(const ValueKey('invite-sortie')));
      double souligne() => t.getSize(find.byKey(const ValueKey('invite-souligne'))).width;
      expect(souligne(), 0);
      // Simple toucher : rien.
      await t.tap(find.byKey(const ValueKey('invite-sortie')));
      await t.pump(const Duration(seconds: 1));
      expect(sorti, isFalse);
      expect(souligne(), 0);
      // Appui relâché avant 3 s : le soulignement avance puis repart de zéro.
      final court = await t.startGesture(centre);
      await t.pump(); // premier tick : l'animation démarre à ce moment
      await t.pump(const Duration(milliseconds: 1500));
      final moitie = souligne();
      expect(moitie, greaterThan(0));
      await t.pump(const Duration(milliseconds: 700));
      expect(souligne(), greaterThan(moitie));
      await court.up();
      await t.pump(const Duration(seconds: 2));
      expect(sorti, isFalse);
      expect(souligne(), 0);
      // Appui de 3 s : sortie.
      final long = await t.startGesture(centre);
      await t.pump();
      await t.pump(const Duration(milliseconds: 2500));
      expect(sorti, isFalse);
      await t.pump(const Duration(milliseconds: 700));
      expect(sorti, isTrue);
      await long.up();
    });

    testWidgets('pilotage invité : plus d\'onglets Trains ni Carte', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-pilotage')));
      await t.pumpAndSettle();
      final onglets = find.byKey(const ValueKey('onglets-pilotage'));
      expect(find.descendant(of: onglets, matching: find.text('Conduire')), findsOneWidget);
      expect(find.descendant(of: onglets, matching: find.text('Réseau')), findsOneWidget);
      expect(find.descendant(of: onglets, matching: find.text('Trains')), findsNothing);
      expect(find.descendant(of: onglets, matching: find.text('Carte')), findsNothing);
      // Aucun moyen de supprimer un train ni d'ouvrir le croquis.
      expect(find.textContaining('Supprimer'), findsNothing);
      expect(find.textContaining('Croquis'), findsNothing);
    });

    testWidgets('mode auto invité : seulement marche / arrêt', (t) async {
      await afficherSim(t, reseauTest(), invite: true);
      await t.tap(find.byKey(const ValueKey('flottant-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-auto')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('invite-auto')), findsOneWidget);
      expect(find.text('Gares'), findsNothing);
      expect(find.text('Sons'), findsNothing);
    });
  });

  group('4. découverte automatique de l\'autre appareil', () {
    test('lireReponseDecouverte : réponse de l\'appli', () {
      final a = lireReponseDecouverte(reponseDecouverte('PC-Antoine', 8765), '192.168.1.20');
      expect(a, isNotNull);
      expect(a!.hote, '192.168.1.20');
      expect(a.nom, 'PC-Antoine');
      expect(a.port, 8765);
    });

    test('lireReponseDecouverte : refuse tout le reste', () {
      expect(lireReponseDecouverte('bonjour', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"autre","port":1}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"reseaux","port":0}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('{"app":"reseaux","port":70000}', '10.0.0.2'), isNull);
      expect(lireReponseDecouverte('[1,2]', '10.0.0.2'), isNull);
    });

    test('nom absent : l\'adresse sert de nom, port absent : port par défaut', () {
      final a = lireReponseDecouverte('{"app":"reseaux"}', '10.0.0.7');
      expect(a!.nom, '10.0.0.7');
      expect(a.port, kPortSynchro);
    });

    test('un appareil qui attend est trouvé sans saisir son adresse (boucle locale)', () async {
      final srv = ServeurSynchro();
      await srv.demarrer(port: 0, portDecouverte: 48766);
      addTearDown(srv.arreter);
      expect(srv.decouvrable, isTrue);
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 900),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48766);
      expect(l, hasLength(1));
      expect(l.first.hote, '127.0.0.1');
      expect(l.first.port, srv.port);
    });

    test('personne n\'attend : liste vide, sans erreur', () async {
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 600),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48767);
      expect(l, isEmpty);
    });

    test('arrêter l\'attente coupe aussi la découverte', () async {
      final srv = ServeurSynchro();
      await srv.demarrer(port: 0, portDecouverte: 48768);
      await srv.arreter();
      expect(srv.decouvrable, isFalse);
      final l = await chercherAppareils(
          duree: const Duration(milliseconds: 600),
          cibles: [InternetAddress.loopbackIPv4],
          exclureLocaux: false,
          portDecouverte: 48768);
      expect(l, isEmpty);
    });
  });
}
