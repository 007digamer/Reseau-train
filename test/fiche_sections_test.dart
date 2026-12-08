// B11 (V3.2) : sections libres des fiches NFC (façon wiki).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/editor/editor_controller.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/fiche.dart';
import 'package:reseaux/model/trains.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/screens/fiche_page.dart';
import 'package:reseaux/services/fiches.dart';
import 'package:reseaux/theme/theme.dart';

class DepotMemoire extends DepotFiches {
  final Map<String, FicheTag> m = {};
  @override
  Future<List<FicheTag>> lister() async => m.values.toList();
  @override
  Future<FicheTag?> lire(String uid) async => m[normaliserUid(uid)];
  @override
  Future<void> sauver(FicheTag f) async => m[f.uid] = FicheTag.fromJson(f.toJson());
  @override
  Future<void> supprimer(String uid) async => m.remove(normaliserUid(uid));
  @override
  Future<String> ajouterImage(String uid, Uint8List octets, String extension) async => 'fichier:x.$extension';
  @override
  Future<Uint8List?> lireImage(String reference) async => null;
}

void main() {
  test('JSON : sections conservées dans l\'ordre ; anciennes fiches (sans sections) lisibles', () {
    final f = FicheTag('04A2B3C4', titre: 'T', histoire: 'H', sections: [
      SectionFiche('Technique', 'Moteur 5 pôles'),
      SectionFiche('', ''), // vide : non enregistrée
      SectionFiche('Anecdotes', 'Texte'),
    ]);
    final j = f.toJson();
    expect((j['sections'] as List).length, 2);
    final g = FicheTag.fromJson(j);
    expect(g.sections.map((s) => s.titre), ['Technique', 'Anecdotes']);
    expect(g.histoire, 'H');
    final ancien = FicheTag.fromJson({'uid': '04A2B3C4', 'titre': 'x', 'histoire': 'y'});
    expect(ancien.sections, isEmpty);
    expect(ancien.vide, isFalse);
    expect(FicheTag('04A2B3C4', sections: [SectionFiche('A')]).vide, isFalse);
  });

  testWidgets('modifier : ajouter, renommer, réordonner, supprimer ; la lecture affiche les sections', (t) async {
    t.view.physicalSize = const Size(1280, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final depot = DepotMemoire();
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: Layout(id: 't', nom: 't'));
    final suivi = SuiviFiche('04A2B3C4');
    await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Scaffold(
        body: FichePage(c: c, depot: depot, suivi: suivi, onOuvrirAutre: (_) {}),
      ),
    ));
    await t.pumpAndSettle();
    expect(suivi.edition, isTrue); // tag inconnu : page à remplir

    final ajouter = find.byKey(const ValueKey('fiche-ajouter-section'));
    await t.ensureVisible(ajouter);
    await t.tap(ajouter);
    await t.pumpAndSettle();
    await t.ensureVisible(ajouter);
    await t.tap(ajouter);
    await t.pumpAndSettle();
    final titres = find.widgetWithText(TextFormField, 'Titre de la section');
    expect(titres, findsNWidgets(2));
    await t.enterText(titres.at(0), 'Technique');
    await t.enterText(titres.at(1), 'Anecdotes');
    await t.enterText(find.widgetWithText(TextFormField, 'Texte').at(1), 'Livrée en 1975');
    await t.pump(const Duration(seconds: 1));
    expect(depot.m['04A2B3C4']!.sections.map((s) => s.titre), ['Technique', 'Anecdotes']);

    // Réordonner : monter la 2e.
    await t.ensureVisible(find.byKey(const ValueKey('section-monter-1')));
    await t.tap(find.byKey(const ValueKey('section-monter-1')));
    await t.pump(const Duration(seconds: 1));
    expect(depot.m['04A2B3C4']!.sections.map((s) => s.titre), ['Anecdotes', 'Technique']);

    // Supprimer la 1re.
    await t.ensureVisible(find.byKey(const ValueKey('section-supprimer-0')));
    await t.tap(find.byKey(const ValueKey('section-supprimer-0')));
    await t.pump(const Duration(seconds: 1));
    expect(depot.m['04A2B3C4']!.sections.map((s) => s.titre), ['Technique']);
  });

  testWidgets('lecture : les sections libres sont affichées avec leur titre', (t) async {
    t.view.physicalSize = const Size(1280, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final depot = DepotMemoire();
    depot.m['04A2B3C4'] = FicheTag('04A2B3C4', titre: 'BB 9201', histoire: 'Récit', sections: [
      SectionFiche('Technique', 'Moteur 5 pôles'),
    ]);
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: Layout(id: 't', nom: 't'));
    await t.pumpWidget(MaterialApp(
      theme: construireTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
            child: FichePage(c: c, depot: depot, suivi: SuiviFiche('04A2B3C4'), onOuvrirAutre: (_) {})),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Histoire'), findsOneWidget);
    expect(find.text('Technique'), findsOneWidget);
    expect(find.textContaining('Moteur 5 pôles'), findsOneWidget);
  });
}
