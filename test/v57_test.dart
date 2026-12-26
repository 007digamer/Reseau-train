// V5.7 : tutoriels (prise en main et guide complet à arborescence).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/screens/debug_flottant.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/tutoriel/contenu_tutoriel.dart';
import 'package:reseaux/tutoriel/guide_flottant.dart';
import 'package:reseaux/tutoriel/ancres.dart';
import 'package:reseaux/tutoriel/visite.dart';
import 'package:reseaux/tutoriel/visites_contenu.dart';
import 'package:reseaux/version.dart';

Widget appli({required Widget home}) => MaterialApp(
      theme: construireTheme(Brightness.light),
      builder: coucheDebug,
      home: home,
    );

void taille(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  group('contenu', () {
    test('version', () {
      expect(kVersionApp, 'V6.5.2');
      expect(kVersionFormat, '6.5');
    });

    test('visites : prise en main complète, chapitres existants', () {
      expect(visiteBase().etapes.length, greaterThanOrEqualTo(12));
      expect(kVisitesChapitre.length, greaterThanOrEqualTo(20));
      for (final id in kVisitesChapitre.keys) {
        expect(trouverChapitre(kGuide, id), isNotNull, reason: 'chapitre inconnu : $id');
        final v = kVisitesChapitre[id]!();
        expect(v.etapes, isNotEmpty, reason: id);
        for (final e in v.etapes) {
          expect(e.titre.trim(), isNotEmpty, reason: id);
          expect(e.texte.trim(), isNotEmpty, reason: id);
          expect('**'.allMatches(e.texte).length.isEven, isTrue, reason: '** non refermé : ${e.titre}');
          // Une étape « touche… » doit pouvoir détecter le geste.
          if (e.consigne != null) expect(e.fait, isNotNull, reason: e.titre);
        }
      }
    });

    test('guide : identifiants uniques, chapitres non vides', () {
      final tous = aplatir(kGuide);
      expect(tous.length, greaterThan(25));
      final ids = tous.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'identifiants en double');
      for (final c in tous) {
        expect(c.titre.trim(), isNotEmpty, reason: c.id);
        expect(c.blocs, isNotEmpty, reason: 'chapitre vide : ${c.id}');
        for (final b in c.blocs) {
          if (b.type == TypeBloc.puces || b.type == TypeBloc.etapes) {
            expect(b.items, isNotEmpty, reason: c.id);
          } else {
            expect(b.texte.trim(), isNotEmpty, reason: c.id);
          }
        }
      }
    });

    test('guide : les chapitres principaux couvrent toute l\'application', () {
      final racines = kGuide.enfants.map((c) => c.id).toList();
      expect(racines,
          containsAll(['demarrer', 'conception', 'simulation', 'cablage', 'blocs', 'trains', 'materiel']));
    });

    test('guide : recherche et ancêtres', () {
      expect(trouverChapitre(kGuide, 'cablage.auto')?.titre, 'Câblage automatique');
      expect(trouverChapitre(kGuide, 'nexiste.pas'), isNull);
      expect(ancetres(kGuide, 'cablage.auto'), ['cablage']);
      expect(ancetres(kGuide, 'cablage'), isEmpty);
    });

    test('textes : pas de gras non refermé', () {
      void verifier(String id, String t) =>
          expect('**'.allMatches(t).length.isEven, isTrue, reason: '** non refermé dans $id : $t');
      for (final e in visiteBase().etapes) {
        verifier(e.titre, e.texte);
        for (final p in e.puces) {
          verifier(e.titre, p);
        }
      }
      for (final c in aplatir(kGuide)) {
        for (final b in c.blocs) {
          verifier(c.id, b.texte);
          for (final i in b.items) {
            verifier(c.id, i);
          }
        }
      }
    });
  });

  group('visites : parcours', () {
    tearDown(() {
      arreterVisite();
      tutoOnglet.value = null;
      tutoPlein.value = false;
      tutoPilotage.value = 0;
    });

    String titre(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('visite-titre'))).data!;

    testWidgets('éclaire, bloque le reste, avance seule quand le geste est fait', (t) async {
      taille(t, const Size(1000, 700));
      var compteur = 0;
      await t.pumpWidget(appli(
          home: Scaffold(
              body: Stack(children: [
        Positioned(
            left: 100,
            top: 100,
            child: AncreTuto('t-a',
                child: ElevatedButton(
                    key: const ValueKey('a'), onPressed: () => compteur += 1, child: const Text('A')))),
        Positioned(
            left: 500,
            top: 400,
            child: AncreTuto('t-b',
                child: ElevatedButton(
                    key: const ValueKey('b'), onPressed: () => compteur += 10, child: const Text('B')))),
      ]))));
      var fait = false;
      lancerVisite(Visite([
        EtapeVisite(titre: 'Intro', texte: 'Bienvenue'),
        EtapeVisite(titre: 'Voici B', texte: 'Regarde', ancre: 't-b'),
        EtapeVisite(titre: 'Touche A', texte: 'À toi', ancre: 't-a', consigne: 'Touche A', fait: () => fait),
        EtapeVisite(titre: 'Fin', texte: 'Bravo'),
      ]));
      await t.pump();
      expect(titre(t), 'Intro');

      // Rien ne passe sous le voile.
      await t.tap(find.byKey(const ValueKey('a')), warnIfMissed: false);
      expect(compteur, 0);

      await t.tap(find.byKey(const ValueKey('visite-suivant')));
      await t.pump();
      expect(titre(t), 'Voici B');
      // B est éclairé mais l'étape n'est pas « à jouer » : toujours bloqué.
      await t.tap(find.byKey(const ValueKey('b')), warnIfMissed: false);
      expect(compteur, 0);

      await t.tap(find.byKey(const ValueKey('visite-suivant')));
      await t.pump();
      expect(titre(t), 'Touche A');
      expect(find.byKey(const ValueKey('visite-passer')), findsOneWidget);
      // B reste bloqué, A laisse passer le toucher.
      await t.tap(find.byKey(const ValueKey('b')), warnIfMissed: false);
      expect(compteur, 0);
      await t.tap(find.byKey(const ValueKey('a')));
      expect(compteur, 1);
      // Le geste est détecté : passage automatique.
      fait = true;
      await t.pump(const Duration(milliseconds: 300));
      expect(titre(t), 'Fin');
      await t.tap(find.byKey(const ValueKey('visite-suivant')));
      await t.pump();
      expect(visiteActive.value, isNull);
      expect(find.byKey(const ValueKey('visite-bulle')), findsNothing);
    });

    testWidgets('saute l\'étape déjà faite et celle à ignorer ; Précédent revient', (t) async {
      taille(t, const Size(1000, 700));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      lancerVisite(Visite([
        EtapeVisite(titre: 'Déjà fait', texte: 'x', ancre: 'rien', consigne: 'c', fait: () => true),
        EtapeVisite(titre: 'Un', texte: 'x'),
        EtapeVisite(titre: 'Absent', texte: 'x', ignorer: () => true),
        EtapeVisite(titre: 'Deux', texte: 'x'),
      ]));
      await t.pump();
      expect(titre(t), 'Un');
      expect(find.byKey(const ValueKey('visite-precedent')), findsNothing);
      await t.tap(find.byKey(const ValueKey('visite-suivant')));
      await t.pump();
      expect(titre(t), 'Deux');
      expect(find.text('Terminer'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('visite-precedent')));
      await t.pump();
      expect(titre(t), 'Un');
      await t.tap(find.byKey(const ValueKey('visite-quitter')));
      await t.pump();
      expect(visiteActive.value, isNull);
    });

    testWidgets('étape sur un élément absent : message, bulle centrée, pas de plantage', (t) async {
      taille(t, const Size(400, 700));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      lancerVisite(Visite([EtapeVisite(titre: 'Fantôme', texte: 'x', ancre: 'nexiste-pas')]));
      await t.pump();
      expect(find.text('Cet élément n\'est pas affiché pour le moment.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('la prise en main démarre sans plantage à chaque écran', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      for (final o in <int?>[null, 0, 1, 2]) {
        tutoOnglet.value = o;
        lancerVisite(visiteBase());
        await t.pump();
        expect(find.byKey(const ValueKey('visite-bulle')), findsOneWidget);
        // Parcourt tout (étapes « à jouer » passées avec « Passer »).
        for (var k = 0; k < 40 && visiteActive.value != null; k++) {
          final suivant = find.byKey(const ValueKey('visite-suivant'));
          final passer = find.byKey(const ValueKey('visite-passer'));
          if (suivant.evaluate().isNotEmpty) {
            await t.tap(suivant);
          } else if (passer.evaluate().isNotEmpty) {
            await t.tap(passer);
          } else {
            break; // détour « pour continuer » : rien à passer
          }
          await t.pump(const Duration(milliseconds: 150));
          expect(t.takeException(), isNull);
        }
        arreterVisite();
        await t.pump();
      }
    });

    test('détours : où aller si on n\'est pas au bon endroit', () {
      EtapeVisite e(Ctx c, {int? pilotage, bool menu = false}) =>
          EtapeVisite(titre: 't', texte: 't', ctx: c, pilotage: pilotage, menu: menu);
      // Bon écran : pas de détour.
      expect(detourVers(e(Ctx.aucun), Ctx.accueil), isNull);
      expect(detourVers(e(Ctx.accueil), Ctx.accueil), isNull);
      expect(detourVers(e(Ctx.projet), Ctx.trains), isNull);
      expect(detourVers(e(Ctx.simulationQuelconque), Ctx.simulationFenetre), isNull);
      // Sur l'accueil, il faut ouvrir un réseau (aucun affiché ici : « Nouveau réseau »).
      expect(detourVers(e(Ctx.simulation), Ctx.accueil)!.ancre, 'accueil-nouveau');
      // Dans un réseau, retour à l'accueil.
      expect(detourVers(e(Ctx.accueil), Ctx.conception)!.ancre, 'barre-retour');
      // Mauvais onglet.
      expect(detourVers(e(Ctx.simulation), Ctx.conception)!.ancre, 'onglet-1');
      expect(detourVers(e(Ctx.trains), Ctx.simulationFenetre)!.ancre, 'onglet-2');
      expect(detourVers(e(Ctx.conception), Ctx.trains)!.ancre, 'onglet-0');
      // Plein écran : d'abord le menu, pour en sortir.
      expect(detourVers(e(Ctx.conception), Ctx.simulation)!.ancre, 'flottant-menu');
      expect(detourVers(e(Ctx.simulation), Ctx.simulationFenetre)!.ancre, 'sim-col-plein');
      // Menu requis mais fermé.
      expect(detourVers(e(Ctx.simulation, menu: true), Ctx.simulation)!.ancre, 'flottant-menu');
      // Panneau de pilotage requis mais fermé.
      expect(detourVers(e(Ctx.simulation, pilotage: 0), Ctx.simulation)!.ancre, 'flottant-menu');
      expect(detourVers(e(Ctx.simulationFenetre, pilotage: 2), Ctx.simulationFenetre)!.ancre, 'sim-col-pilotage');
    });

    test('contexte actuel selon les notifiers', () {
      tutoOnglet.value = null;
      expect(contexteActuel(), Ctx.accueil);
      tutoOnglet.value = 0;
      expect(contexteActuel(), Ctx.conception);
      tutoOnglet.value = 2;
      expect(contexteActuel(), Ctx.trains);
      tutoOnglet.value = 1;
      tutoPlein.value = true;
      expect(contexteActuel(), Ctx.simulation);
      tutoPlein.value = false;
      expect(contexteActuel(), Ctx.simulationFenetre);
    });

    test('ancres : segments et absence', () {
      expect(rectAncre('nexiste-pas'), isNull);
      expect(rectAncre('nexiste-pas#1/4'), isNull);
      expect(ancrePresente('a-b|c-d'), isNull);
      enregistrerAncreDyn('dyn-test', () => const Rect.fromLTWH(100, 50, 400, 40));
      addTearDown(() => retirerAncreDyn('dyn-test'));
      expect(rectAncre('dyn-test'), const Rect.fromLTWH(100, 50, 400, 40));
      expect(rectAncre('dyn-test#1/4'), const Rect.fromLTWH(200, 50, 100, 40));
      expect(ancrePresente('rien|dyn-test'), 'dyn-test');
    });
  });

  group('guide complet', () {
    setUp(() {
      guideVisible.value = false;
      guideChapitre.value = 'demarrer';
    });

    testWidgets('fenêtre flottante : arborescence, navigation, réduction', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(home: const Scaffold(body: Center(child: Text('accueil')))));
      expect(find.byKey(const ValueKey('guide-fenetre')), findsNothing);

      ouvrirGuide();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-fenetre')), findsOneWidget);
      // L'application reste visible dessous.
      expect(find.text('accueil'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, '1. Démarrer');

      // Un chapitre racine se déplie.
      expect(find.byKey(const ValueKey('guide-noeud-conception')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('guide-noeud-conception')));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, '2. Conception');
      expect(find.byKey(const ValueKey('guide-noeud-conception.rails')), findsOneWidget);

      // Une feuille.
      await t.tap(find.byKey(const ValueKey('guide-noeud-conception.rails')));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, 'Poser et assembler des rails');

      // La flèche replie sans changer de chapitre.
      await t.tap(find.byKey(const ValueKey('guide-fleche-conception')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-noeud-conception.rails')), findsNothing);
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, 'Poser et assembler des rails');

      // Suivant / Précédent suivent l'ordre de lecture.
      final liste = aplatir(kGuide);
      final i = liste.indexWhere((c) => c.id == 'conception.rails');
      await t.tap(find.byKey(const ValueKey('guide-suivant')));
      await t.pumpAndSettle();
      expect(guideChapitre.value, liste[i + 1].id);
      await t.tap(find.byKey(const ValueKey('guide-precedent')));
      await t.pumpAndSettle();
      expect(guideChapitre.value, 'conception.rails');

      // Réduction en pastille, puis retour.
      await t.tap(find.byKey(const ValueKey('guide-reduire')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-fenetre')), findsNothing);
      expect(find.byKey(const ValueKey('guide-agrandir')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('guide-agrandir')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-fenetre')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('guide-fermer')));
      await t.pumpAndSettle();
      expect(guideVisible.value, isFalse);
      expect(find.byKey(const ValueKey('guide-fenetre')), findsNothing);
    });

    testWidgets('ouvre directement un chapitre et déplie ses parents', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      ouvrirGuide('materiel.debug');
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, 'Fenêtre de débogage');
      expect(find.byKey(const ValueKey('guide-noeud-materiel.debug')), findsOneWidget);
      guideVisible.value = false;
      await t.pumpAndSettle();
    });

    testWidgets('tous les chapitres s\'affichent sans erreur', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      ouvrirGuide();
      await t.pumpAndSettle();
      for (final c in aplatir(kGuide)) {
        guideChapitre.value = c.id;
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: c.id);
        expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, c.titre);
      }
      guideVisible.value = false;
      await t.pumpAndSettle();
    });

    testWidgets('fenêtre étroite : un seul volet, bouton d\'arborescence', (t) async {
      taille(t, const Size(420, 760));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      ouvrirGuide();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-arbre')), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-arbre-liste')), findsNothing);
      await t.tap(find.byKey(const ValueKey('guide-arbre')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-arbre-liste')), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('guide-noeud-trains')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('guide-noeud-trains')));
      await t.pumpAndSettle();
      // Le choix d'un chapitre ramène sur sa page.
      expect(find.byKey(const ValueKey('guide-arbre-liste')), findsNothing);
      expect(t.widget<Text>(find.byKey(const ValueKey('guide-titre'))).data, '6. Trains et NFC');
      guideVisible.value = false;
      await t.pumpAndSettle();
    });

    testWidgets('« Me montrer à l\'écran » : masque le guide pendant la visite, le rend après', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(home: const Scaffold(body: SizedBox.expand())));
      ouvrirGuide('demarrer.accueil');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-montrer')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('guide-montrer')));
      await t.pump();
      expect(visiteActive.value, isNotNull);
      expect(find.byKey(const ValueKey('visite-bulle')), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-fenetre')), findsNothing);
      await t.tap(find.byKey(const ValueKey('visite-quitter')));
      await t.pumpAndSettle();
      expect(visiteActive.value, isNull);
      expect(find.byKey(const ValueKey('guide-fenetre')), findsOneWidget);
      // Un chapitre sans visite n'a pas le bouton.
      guideChapitre.value = 'astuces';
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-montrer')), findsNothing);
      guideVisible.value = false;
      await t.pumpAndSettle();
    });
  });
}
