// V6.7 : blocs au glisser-déposer, niveaux, rangement, fils, noms, documents.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/blocs/blocs_view.dart';
import 'package:reseaux/cablage/cablage_view.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/editor/vue_niveaux.dart';
import 'package:reseaux/logic/autocablage.dart';
import 'package:reseaux/logic/niveaux_separes.dart';
import 'package:reseaux/logic/rangement.dart';
import 'package:reseaux/logic/routage.dart';
import 'package:reseaux/logic/sim_session.dart';
import 'package:reseaux/model/cablage.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/document.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/programme.dart';
import 'package:reseaux/services/documents.dart';
import 'package:reseaux/theme/theme.dart';

EditorController controleur(Layout l) => EditorController(
    catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
    layout: l);

Future<void> afficher(WidgetTester t, Widget w, [Size s = const Size(1100, 700)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: construireTheme(Brightness.light), home: Scaffold(body: w)));
  await t.pumpAndSettle();
}

/// Sol, rampe de deux rails, plateau à 60 mm.
EditorController montee() {
  final c = controleur(Layout(id: 't', nom: 't', niveaux: [Niveau(0, 'Sol', 0)]));
  final cn = c.catalogue.parId['jouef_droit']!.connecteurs;
  final pas = (cn[1].pose.offset - cn[0].pose.offset).distance;
  const z = [(0.0, 0.0), (0.0, 30.0), (30.0, 60.0), (60.0, 60.0)];
  c.appliquer(() {
    for (var i = 0; i < z.length; i++) {
      c.layout.rails.add(RailInstance(
          id: 'R${i + 1}', defId: 'jouef_droit', x: i * pas, y: 100, altitudes: {0: z[i].$1, 1: z[i].$2}));
    }
  });
  return c;
}

void main() {
  test('rangement : modules hors de la table, sans chevauchement, dans des zones', () {
    final l = Layout.nouveau('t', 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'jouef_contact', x: 100, y: 100));
    l.rails.add(RailInstance(id: 'R2', defId: 'jouef_aig_g', x: 100, y: 500));
    l.rails.add(RailInstance(id: 'R3', defId: 'jouef_aig_g', x: 400, y: 500));
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
    final c = controleur(l);
    final r = autocabler(c.layout, c.def, c.topo);
    c.appliquer(() {
      c.layout.cablage.composants
        ..clear()
        ..addAll(r.cablage.composants);
      c.layout.cablage.fils
        ..clear()
        ..addAll(r.cablage.fils);
    });
    final cab = c.layout.cablage;
    Offset? point(Borne b) {
      final rail = b.genre == GenreBorne.rail ? c.rail(b.element) : null;
      return rail == null ? const Offset(100, 100) : Offset(rail.x, rail.y);
    }

    rangerCablage(c.layout, c.def, point);
    final table = tableDe(c.layout, c.def)!;
    final ks = cab.composants;
    expect(ks.length, greaterThan(2));
    for (var i = 0; i < ks.length; i++) {
      expect(ks[i].emprise.left, greaterThan(table.right), reason: ks[i].nom);
      expect(cab.zoneDe(ks[i]), isNotNull, reason: ks[i].nom);
      for (var j = i + 1; j < ks.length; j++) {
        expect(ks[i].emprise.overlaps(ks[j].emprise), isFalse, reason: '${ks[i].nom} / ${ks[j].nom}');
      }
    }
    expect(cab.fils.every((f) => f.points.isEmpty), isTrue);
    final zones = cab.zones.length;
    rangerCablage(c.layout, c.def, point);
    expect(cab.zones.length, zones);
  });

  test('un fil du même tronc suit le segment déplacé', () {
    const a = Offset(100, 0), b = Offset(100, 200);
    const trace = [Offset(0, 0), Offset(100, 0), Offset(100, 140), Offset(250, 140)];
    expect(segmentConfondu(trace, a, b), 1);
    expect(segmentConfondu(trace, const Offset(50, 0), const Offset(50, 200)), -1);
    expect(suivreTronc(trace, a, b, 154), const [Offset(154, 0), Offset(154, 140)]);
  });

  test('un coude posé à la main suit le rail déplacé', () {
    final l = Layout(id: 't', nom: 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'jouef_droit', x: 100, y: 100));
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R1', 0, 20)));
    l.cablage.composants.add(ComposantInstance(id: 'K1', type: 'l298n', nom: 'Pont', x: 800));
    final c = controleur(l);
    Offset ancre() {
      final p = c.poseEmplacement(l.alimentations.single.pos)!;
      return p.offset + p.normaleGauche * 9;
    }

    final avant = ancre();
    final f = Fil('W1', const Borne.alimentation('A1', 'g'), const Borne.composant('K1', 'OUT1'),
        points: [avant + const Offset(0, -200)]);
    l.cablage.fils.add(f);
    c.appliquer(() => l.rails.single.x += 100);
    expect((ancre() - avant).dx, closeTo(100, 0.01));
    expect(f.points.first.dx, closeTo(avant.dx + 100, 0.01));
  });

  testWidgets('blocs : glisser dans une boucle, depuis la palette puis le script', (t) async {
    final toujours = Bloc.nouveau('toujours');
    final script = Script(blocs: [Bloc.nouveau('demarrage'), toujours, Bloc.nouveau('si')]);
    final l = Layout.nouveau('t', 't')..programmes.add(Programme(id: 'P1', nom: 'Essai', scripts: [script]));
    final c = controleur(l);
    await afficher(t, BlocsView(c: c, session: SimSession(c)), const Size(1280, 4000));
    Finder place(int i) => find.byKey(ValueKey('slot-${identityHashCode(toujours.corps)}-$i'));

    Future<void> glisser(Finder de, Finder vers) async {
      final g = await t.startGesture(t.getCenter(de));
      await g.moveBy(const Offset(20, 0));
      await t.pump();
      await g.moveTo(t.getCenter(vers));
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
    }

    await glisser(find.byKey(const ValueKey('palette-attendre')), place(0));
    expect(toujours.corps.map((b) => b.type), ['attendre']);
    await glisser(find.text('Si').last, place(1));
    expect(toujours.corps.map((b) => b.type), ['attendre', 'si']);
    expect(script.blocs.map((b) => b.type), ['demarrage', 'toujours']);
    expect(t.takeException(), isNull);
  });

  testWidgets('niveaux : rail suivant, choix des niveaux, déplacement lié', (t) async {
    final c = montee();
    final k = separerNiveaux(c.layout, c.def, c.topo);
    expect(k[0].suivants, {'R2'});
    expect(k[1].suivants, {'R3'});
    await afficher(t, VueNiveaux(c: c, onFermer: () {}));
    await t.tap(find.byKey(const ValueKey('niveaux-synchro')));
    await t.pumpAndSettle();
    expect(c.niveauxSynchro, isFalse);
    await t.tap(find.byKey(const ValueKey('niveau-puce-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('niveau-dessin-0')), findsNothing);
    expect(find.byKey(const ValueKey('niveau-dessin-60')), findsOneWidget);
    // Au moins un niveau reste affiché.
    await t.tap(find.byKey(const ValueKey('niveau-puce-60')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('niveau-dessin-60')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('câblage : le nom est pris sans la touche Entrée', (t) async {
    final l = Layout(id: 't', nom: 't');
    l.cablage.composants.add(ComposantInstance(id: 'K1', type: 'l298n', nom: 'Pont'));
    final c = controleur(l);
    await afficher(t, CablageView(c: c));
    String nom() => c.layout.cablage.composant('K1')!.nom;
    const champ = ValueKey('nom|K1');

    // Toucher ailleurs sur le dessin.
    await t.tapAt(const Offset(550, 350));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(champ), 'Traction');
    await t.tapAt(const Offset(30, 660));
    await t.pumpAndSettle();
    expect(nom(), 'Traction');

    // Fermeture de la vue.
    await t.tapAt(const Offset(550, 350));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(champ), 'Voie 2');
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    expect(nom(), 'Voie 2');
  });

  test('documents : recherche sans accents et enregistrement', () async {
    final dossier = Directory.systemTemp.createTempSync('docs');
    addTearDown(() => dossier.deleteSync(recursive: true));
    final source = File('${dossier.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
    final depot = DepotDocuments(dossier: Directory('${dossier.path}/documents')..createSync());
    await depot.charger();
    final d = depot.nouveau('Notice BB 9004');
    final p = await depot.ajouterPage(d, source.path);
    p.texte = 'Entretien\nGraisser les engrenages après 20 heures.';
    await depot.sauver();

    final relu = DepotDocuments(dossier: Directory('${dossier.path}/documents'));
    await relu.charger();
    final r = chercher(relu.documents, 'apres ENGRENAGES');
    expect(r.single.page, 0);
    expect(r.single.extrait, contains('engrenages'));
    expect(chercher(relu.documents, '9004').single.page, -1);
    expect(chercher(relu.documents, 'caténaire'), isEmpty);
    await relu.supprimer(relu.documents.single);
    expect(File(relu.chemin(p)).existsSync(), isFalse);
  });
}
