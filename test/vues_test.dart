// Tests d'interface : gestes du câblage (déplacement, rotation, fils) et
// palette de blocs.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/blocs/blocs_view.dart';
import 'package:reseaux/cablage/cablage_view.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/logic/routage.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/programme.dart';
import 'package:reseaux/screens/simulation_view.dart';
import 'package:reseaux/view3d/vue3d.dart';
import 'package:reseaux/theme/theme.dart';

EditorController controleur(Layout l) => EditorController(
    catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
    layout: l);

const taille = Size(1100, 700);

Future<void> afficher(WidgetTester t, Widget w, [Size s = taille]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: construireTheme(Brightness.light), home: Scaffold(body: w)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('câblage : déplacer, annuler, pivoter, relier, déplacer un segment', (t) async {
    final l = Layout(id: 't', nom: 't');
    l.cablage.composants.addAll([
      ComposantInstance(id: 'K1', type: 'arduino_mega', nom: 'Mega'),
      ComposantInstance(id: 'K2', type: 'l298n', nom: 'Pont', x: 399),
    ]);
    final c = controleur(l);
    await afficher(t, CablageView(c: c));
    ComposantInstance k(String id) => c.layout.cablage.composant(id)!;

    // Même calcul que « Ajuster la vue ».
    final r = k('K1').emprise.expandToInclude(k('K2').emprise);
    final e = math.min(taille.width / (r.width + 60), taille.height / (r.height + 60));
    Offset ecran(Offset m) => Offset(taille.width / 2, taille.height / 2) + (m - r.center) * e;

    // Glisser le corps (pas seulement l'en-tête) puis annuler.
    final depart = k('K1').centre;
    await t.dragFrom(ecran(depart), Offset(70 * e, 35 * e));
    await t.pumpAndSettle();
    expect(k('K1').x, closeTo(70, 7));
    expect(k('K1').y, closeTo(35, 7));
    c.annuler();
    await t.pumpAndSettle();
    expect(k('K1').x, 0);

    // Relier deux broches.
    await t.tapAt(ecran(k('K1').positionBroche('D22')!));
    await t.pump(const Duration(milliseconds: 500));
    await t.tapAt(ecran(k('K2').positionBroche('IN1')!));
    await t.pump(const Duration(milliseconds: 500));
    expect(c.layout.cablage.fils.length, 1);

    // Déplacer le segment vertical du fil sélectionné.
    List<Offset> trace() {
      final f = c.layout.cablage.fils.single;
      return tracerFil(
          BoutFil(k('K1').positionBroche('D22')!, k('K1').directionBroche('D22')),
          BoutFil(k('K2').positionBroche('IN1')!, k('K2').directionBroche('IN1')),
          f.points);
    }

    final t0 = trace();
    var i = 0;
    for (var n = 0; n + 1 < t0.length; n++) {
      if ((t0[n].dx - t0[n + 1].dx).abs() < 0.01) i = n;
    }
    final milieu = (t0[i] + t0[i + 1]) / 2;
    await t.dragFrom(ecran(milieu), Offset(49 * e, 0));
    await t.pumpAndSettle();
    final f = c.layout.cablage.fils.single;
    expect(f.points, isNotEmpty);
    expect(trace().any((p) => (p.dx - (milieu.dx + 49)).abs() <= 7), isTrue, reason: '${trace()}');

    // Le tracé manuel survit à la sauvegarde et suit le composant.
    expect(Fil.fromJson(f.toJson())!.points, f.points);
    await t.dragFrom(ecran(k('K2').centre), Offset(0, 70 * e));
    await t.pumpAndSettle();
    expect(trace().last, k('K2').positionBroche('IN1'));
    expect(c.layout.cablage.fils.single.points, isNotEmpty);

    // Rotation par le bouton.
    await t.tapAt(ecran(k('K2').centre));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Pivoter 90°'));
    await t.pumpAndSettle();
    expect(k('K2').rotation, 90);
    expect(trace().last, k('K2').positionBroche('IN1'));
    expect(t.takeException(), isNull);
  });

  testWidgets('blocs : une seule liste continue avec tous les blocs', (t) async {
    final l = Layout.nouveau('t', 't')..programmes.add(Programme(id: 'P1', nom: 'Essai'));
    final c = controleur(l);
    final s = SimSession(c);
    await afficher(t, BlocsView(c: c, session: s), const Size(1280, 4000));
    final liste = find.byKey(const ValueKey('palette-blocs'));
    expect(liste, findsOneWidget);
    expect(find.descendant(of: liste, matching: find.byType(Tooltip)), findsNWidgets(kBlocs.length));
    expect(t.takeException(), isNull);
  });

  testWidgets('simulation plein écran : trois boutons, 2D/3D, panneau de pilotage', (t) async {
    final c = controleur(Layout.nouveau('t', 't'));
    var plein = true;
    await afficher(
        t,
        StatefulBuilder(
            builder: (context, maj) => SimulationView(
                c: c, plein: plein, onPlein: (v) => maj(() => plein = v), onQuitter: () {})));
    expect(find.byKey(const ValueKey('flottant-menu')), findsOneWidget);
    for (final k in ['flottant-pilotage', 'flottant-vue', 'flottant-quitter', 'flottant-auto', 'flottant-debug']) {
      expect(find.byKey(ValueKey(k)), findsNothing);
    }
    expect(find.byType(IconButton), findsNothing);

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-vue')));
    await t.pumpAndSettle();
    expect(find.byType(Vue3D), findsOneWidget);
    expect(find.byTooltip('Recentrer'), findsNothing);
    // Les gestes orbitent toujours.
    await t.dragFrom(const Offset(600, 400), const Offset(150, 0));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-pilotage')));
    await t.pumpAndSettle();
    expect(find.text('TOUT ARRÊTER'), findsOneWidget);
    await t.tap(find.byTooltip('Replier'));
    await t.pumpAndSettle();
    expect(find.text('TOUT ARRÊTER'), findsNothing);

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-quitter')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('flottant-menu')), findsNothing);
    expect(find.byTooltip('Plein écran'), findsOneWidget);
    expect(find.byType(Vue3D), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('V3.1 : appui long sur un aiguillage = position suivante ; interrupteur lumières', (t) async {
    final l = Layout.nouveau('t', 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'jouef_aig_g', x: 400, y: 300));
    l.cablage.composants.addAll([
      ComposantInstance(id: 'M1', type: 'arduino_mega', nom: 'Mega'),
      ComposantInstance(id: 'L1', type: 'led', nom: 'Feu'),
    ]);
    // V3.2 : la lampe doit être câblée pour que l'interrupteur la commande.
    l.cablage.fils
      ..add(Fil('W1', const Borne.composant('M1', 'D13'), const Borne.composant('L1', 'A')))
      ..add(Fil('W2', const Borne.composant('M1', 'GND'), const Borne.composant('L1', 'K')));
    // V4.0.1 : l'aiguillage doit être câblé (relais + moteur) pour obéir.
    final aigD = controleur(Layout.nouveau('x', 'x')).def('jouef_aig_g');
    final pts = aigD.pointsElectriques;
    final commun = pts.firstWhere((p) => p.role == 'moteur_commun').id;
    final pos = pts.where((p) => p.role == 'moteur_pos').map((p) => p.id).toList();
    l.cablage.composants.add(ComposantInstance(id: 'AC', type: 'alim_16vac', nom: 'AC'));
    l.cablage.composants.add(ComposantInstance(id: 'RL', type: 'relais_2', nom: 'Relais'));
    var n = 10;
    void f(Borne a, Borne b) => l.cablage.fils.add(Fil('W${n++}', a, b));
    f(const Borne.composant('AC', 'AC1'), const Borne.composant('RL', 'COM1'));
    f(const Borne.composant('AC', 'AC1'), const Borne.composant('RL', 'COM2'));
    f(const Borne.composant('RL', 'NO1'), Borne.rail('R1', pos[0]));
    f(const Borne.composant('RL', 'NO2'), Borne.rail('R1', pos[1]));
    f(const Borne.composant('AC', 'AC2'), Borne.rail('R1', commun));
    f(const Borne.composant('M1', 'D4'), const Borne.composant('RL', 'IN1'));
    f(const Borne.composant('M1', 'D5'), const Borne.composant('RL', 'IN2'));
    final c = controleur(l);
    await afficher(
        t,
        StatefulBuilder(
            builder: (context, maj) =>
                SimulationView(c: c, plein: true, onPlein: (_) {}, onQuitter: () {})));
    final d = c.def('jouef_aig_g');
    final g = d.chemins.first.geom;
    final p = c.versEcran(g.poseAt(g.length / 2).toWorld(c.rail('R1')!.pose).offset);

    expect(c.rail('R1')!.etat, 0);
    await t.longPressAt(p);
    await t.pumpAndSettle();
    expect(c.rail('R1')!.etat, 1);
    await t.longPressAt(p);
    await t.pumpAndSettle();
    expect(c.rail('R1')!.etat, 0);
    // Un appui court ne change rien.
    await t.tapAt(p);
    await t.pumpAndSettle();
    expect(c.rail('R1')!.etat, 0);

    // Le panneau de pilotage n'a plus de sélecteur d'aiguillage.
    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-pilotage')));
    await t.pumpAndSettle();
    await t.tap(find.text('Réseau'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('aide-aiguillages')), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    await t.tap(find.byTooltip('Replier'));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('flottant-menu')));
    await t.pumpAndSettle();
    final inter = find.descendant(of: find.byKey(const ValueKey('menu-lumieres')), matching: find.byType(Switch));
    expect(tester(t, inter).value, isFalse);
    await t.tap(inter);
    await t.pumpAndSettle();
    expect(tester(t, inter).value, isTrue);
    await t.tap(inter);
    await t.pumpAndSettle();
    expect(tester(t, inter).value, isFalse);
    expect(t.takeException(), isNull);

    // V4.0.1 : sans câblage, l'appui long est refusé avec un message.
    c.appliquer(() => c.layout.cablage.fils.removeWhere((w) => w.a.element == 'RL' || w.b.element == 'RL'));
    await t.longPressAt(p);
    await t.pumpAndSettle(); // le message précédent sort, le nouveau entre
    expect(c.rail('R1')!.etat, 0);
    expect(find.textContaining('non câblé'), findsWidgets);
    await t.pumpAndSettle(const Duration(seconds: 4));
  });

  test('V3.2 : palette de fils étendue, sans doublon, « alternatif » en dernier', () {
    expect(kCouleursFils.length, greaterThanOrEqualTo(20));
    expect(kCouleursFils.toSet().length, kCouleursFils.length);
    expect(kCouleursFils.last, kCouleurFilAc);
    expect(kCouleursFilsBase.every(kCouleursFils.contains), isTrue);
    final f = Fil('W1', const Borne.composant('A', 'x'), const Borne.composant('B', 'y'), couleur: 0xFF123456);
    expect(couleursProposees(f).last, 0xFF123456, reason: 'couleur personnalisée conservée dans la liste');
  });

  testWidgets('V3.2 : couleur personnalisée par code hexadécimal', (t) async {
    int? resultat;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => resultat = await dialogueCouleur(ctx, 0xFF2E86C1),
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('couleur-hex')), '#FF8800');
    await t.pumpAndSettle();
    await t.tap(find.text('Valider'));
    await t.pumpAndSettle();
    expect(resultat, 0xFFFF8800);
  });
}

Switch tester(WidgetTester t, Finder f) => t.widget<Switch>(f);
