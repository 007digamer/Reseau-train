// NFC : présence du tag, fiches enregistrées par UID, ouverture automatique de
// la fiche sans réouverture ni écrasement.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseau_jouef/editor/editor_controller.dart';
import 'package:reseau_jouef/logic/guide_nfc.dart';
import 'package:reseau_jouef/logic/presence_tag.dart';
import 'package:reseau_jouef/model/catalogue.dart';
import 'package:reseau_jouef/model/fiche.dart';
import 'package:reseau_jouef/model/layout.dart';
import 'package:reseau_jouef/screens/fiche_page.dart';
import 'package:reseau_jouef/screens/nfc_view.dart';
import 'package:reseau_jouef/services/fiches.dart';
import 'package:reseau_jouef/services/liaison.dart';
import 'package:reseau_jouef/services/nfc.dart';
import 'package:reseau_jouef/theme/theme.dart';

class FauxLecteur implements TransportSerie {
  final ctl = StreamController<String>.broadcast(sync: true);
  @override
  Future<List<PortSerie>> lister() async => const [PortSerie('0', 'Carte test')];
  @override
  Future<void> ouvrir(PortSerie p, int baud) async {}
  @override
  Stream<String> get texte => ctl.stream;
  @override
  Future<void> ecrire(String t) async {}
  @override
  Future<void> fermer() async {}
}

class DepotMemoire extends DepotFiches {
  final fiches = <String, Map<String, dynamic>>{};
  @override
  Future<List<FicheTag>> lister() async => [for (final j in fiches.values) FicheTag.fromJson(j)];
  @override
  Future<FicheTag?> lire(String uid) async => fiches[uid] == null ? null : FicheTag.fromJson(fiches[uid]!);
  @override
  Future<void> sauver(FicheTag f) async {
    fiches[f.uid] = f.toJson();
    await Future<void>.value();
    notifyListeners();
  }

  @override
  Future<void> supprimer(String uid) async => fiches.remove(uid);
  @override
  Future<String> ajouterImage(String uid, Uint8List octets, String extension) async => 'fichier:img_x.$extension';
  @override
  Future<Uint8List?> lireImage(String reference) async => null;
}

void main() {
  test('présence : un tag qui reste posé n\'« arrive » qu\'une fois', () {
    final p = PresenceTag();
    final t0 = DateTime(2026);
    DateTime t(int ms) => t0.add(Duration(milliseconds: ms));
    expect(p.lire('AA', t(0)), isTrue);
    for (var i = 1; i <= 20; i++) {
      expect(p.lire('AA', t(i * 1200)), isFalse);
    }
    expect(p.lire('BB', t(24300)), isTrue);
    expect(p.present(t(27000)), isNull);
    expect(p.lire('BB', t(27000)), isTrue);
  });

  test('fiches : enregistrement par UID, images, export et import', () async {
    final a = await Directory.systemTemp.createTemp('fiches');
    final b = await Directory.systemTemp.createTemp('fiches');
    addTearDown(() async {
      await a.delete(recursive: true);
      await b.delete(recursive: true);
    });
    final d = DepotFichiers(() async => a);
    final ref = await d.ajouterImage('04a2b3c4', Uint8List.fromList([1, 2, 3]), 'PNG');
    final f = FicheTag('04:a2:b3:c4',
        titre: 'BB 9201', histoire: '## Début\nTexte', infos: [InfoFiche('Marque', 'Jouef')], images: [ref],
        liens: [LienFiche('Page', 'exemple.fr')], modifie: DateTime(2026, 5));
    await d.sauver(f);
    final lu = (await d.lire('04A2B3C4'))!;
    expect(lu.titre, 'BB 9201');
    expect(lu.infos.single.valeur, 'Jouef');
    expect(await d.lire('FFFFFFFF'), isNull);

    final autre = DepotFichiers(() async => b);
    expect(await autre.importerTout(await d.exporterTout()), 1);
    final copie = (await autre.lire('04A2B3C4'))!;
    expect(await autre.lireImage(copie.images.single), [1, 2, 3]);
    expect(await autre.importerTout(await d.exporterTout()), 0); // pas plus récente
    await d.supprimer('04A2B3C4');
    expect(await d.lister(), isEmpty);
    expect(await d.lireImage(ref), isNull);
  });

  test('liens et câblage', () {
    expect('${adresseLien('exemple.fr/a')}', 'https://exemple.fr/a');
    expect(adresseLien('file:///etc/passwd'), isNull);
    expect(adresseLien('javascript:alert(1)'), isNull);
    expect([for (final l in cablagePn532('arduino_mega')) l.carte], ['5V', 'GND', 'D20', 'D21', 'D2', 'D3']);
    expect([for (final l in cablagePn532('arduino_uno')) l.carte], ['5V', 'GND', 'A4', 'A5', 'D2', 'D3']);
    expect([for (final l in cablagePn532('esp32')) l.carte], ['3V3', 'GND', 'GPIO21', 'GPIO22', 'GPIO4', 'GPIO13']);
  });

  testWidgets('onglet NFC : fiche ouverte à l\'arrivée du tag, saisie préservée', (t) async {
    t.view.physicalSize = const Size(1100, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final lecteur = FauxLecteur();
    final liaison = Liaison(fabrique: (_) => lecteur);
    final depot = DepotMemoire();
    var heure = DateTime(2026);
    final c = EditorController(
        catalogue: Catalogue.construire(File('assets/catalogue/catalogue.json').readAsStringSync(), null),
        layout: Layout(id: 't', nom: 't'));
    Widget vue(bool actif) => MaterialApp(
        theme: construireTheme(Brightness.light),
        home: Scaffold(body: NfcView(c: c, actif: actif, liaison: liaison, depot: depot, horloge: () => heure)));
    Future<void> attendre() async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> lire(String uid) async {
      heure = heure.add(const Duration(milliseconds: 300));
      lecteur.ctl.add('UID:$uid\n');
      await attendre();
    }

    await t.pumpWidget(vue(true));
    await attendre();
    lecteur.ctl.add('PRET Reseaux 3\n');
    await attendre();
    expect(liaison.prete, isTrue);
    expect(find.text('Approchez un tag'), findsOneWidget);

    // Tag inconnu : page vierge à remplir ; laissée vide, rien n'est créé.
    await lire('04A2B3C4');
    expect(find.byType(FichePage), findsOneWidget);
    expect(depot.fiches, isEmpty);
    await t.enterText(find.byKey(const ValueKey('fiche-titre')), 'Locomotive');
    await t.pump(const Duration(seconds: 1));
    expect(depot.fiches['04A2B3C4']!['titre'], 'Locomotive');

    // Le même tag reste posé : une seule page, saisie intacte.
    for (var i = 0; i < 5; i++) {
      await lire('04A2B3C4');
    }
    expect(find.byType(FichePage), findsOneWidget);
    expect(find.text('Locomotive'), findsOneWidget);

    // Autre tag pendant la saisie : proposé, pas imposé.
    await lire('11223344');
    expect(find.textContaining('Autre tag posé : 11223344'), findsOneWidget);
    expect(find.text('Locomotive'), findsOneWidget);
    await t.tap(find.text('Ignorer'));
    await attendre();

    // Page fermée, tag toujours posé : elle ne se rouvre pas.
    await lire('04A2B3C4');
    await t.tap(find.byTooltip('Fermer la fiche'));
    await t.pumpAndSettle();
    await lire('04A2B3C4');
    await lire('04A2B3C4');
    expect(find.byType(FichePage), findsNothing);

    // Retiré puis reposé : la fiche enregistrée s'ouvre, en lecture.
    heure = heure.add(const Duration(seconds: 5));
    await lire('04A2B3C4');
    expect(find.byType(FichePage), findsOneWidget);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.text('Locomotive'), findsOneWidget);
    await t.tap(find.byTooltip('Fermer la fiche'));
    await t.pumpAndSettle();

    // Onglet quitté : plus d'ouverture.
    await t.pumpWidget(vue(false));
    heure = heure.add(const Duration(seconds: 5));
    await lire('55667788');
    expect(find.byType(FichePage), findsNothing);

    await t.pumpWidget(const SizedBox());
    unawaited(liaison.deconnecter());
    await t.pump(const Duration(seconds: 1));
  });
}
