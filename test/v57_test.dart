// V5.7 : tutoriels (prise en main et guide complet à arborescence).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/screens/debug_flottant.dart';
import 'package:reseaux/theme/theme.dart';
import 'package:reseaux/tutoriel/contenu_tutoriel.dart';
import 'package:reseaux/tutoriel/guide_flottant.dart';
import 'package:reseaux/tutoriel/tutoriel_base.dart';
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
      expect(kVersionApp, 'V5.7');
      expect(kVersionFormat, '5.7');
    });

    test('prise en main : étapes complètes', () {
      expect(kEtapesBase.length, greaterThanOrEqualTo(8));
      for (final e in kEtapesBase) {
        expect(e.titre.trim(), isNotEmpty);
        expect(e.texte.trim(), isNotEmpty);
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
      for (final e in kEtapesBase) {
        verifier(e.titre, e.texte);
        for (final p in e.points) {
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

  group('prise en main', () {
    testWidgets('parcourt toutes les étapes puis se ferme', (t) async {
      taille(t, const Size(1280, 800));
      await t.pumpWidget(appli(
          home: Builder(
              builder: (c) => Scaffold(
                  body: Center(
                      child: TextButton(
                          key: const ValueKey('ouvrir'),
                          onPressed: () => ouvrirTutorielBase(c),
                          child: const Text('go')))))));
      await t.tap(find.byKey(const ValueKey('ouvrir')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('tuto-base')), findsOneWidget);
      expect(find.text(kEtapesBase.first.titre), findsOneWidget);
      // « Précédent » inactif à la première étape.
      expect(t.widget<TextButton>(find.byKey(const ValueKey('tuto-precedent'))).onPressed, isNull);

      for (var i = 1; i < kEtapesBase.length; i++) {
        await t.tap(find.byKey(const ValueKey('tuto-suivant')));
        await t.pumpAndSettle();
        expect(find.text(kEtapesBase[i].titre), findsOneWidget, reason: 'étape ${i + 1}');
      }
      expect(find.text('Terminer'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tuto-precedent')));
      await t.pumpAndSettle();
      expect(find.text(kEtapesBase[kEtapesBase.length - 2].titre), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tuto-suivant')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('tuto-suivant')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('tuto-base')), findsNothing);
    });

    testWidgets('s\'affiche aussi sur un écran étroit, sans débordement', (t) async {
      taille(t, const Size(400, 700));
      await t.pumpWidget(appli(
          home: Builder(
              builder: (c) => Scaffold(
                  body: Center(
                      child: TextButton(
                          key: const ValueKey('ouvrir'),
                          onPressed: () => ouvrirTutorielBase(c),
                          child: const Text('go')))))));
      await t.tap(find.byKey(const ValueKey('ouvrir')));
      await t.pumpAndSettle();
      for (var i = 0; i < kEtapesBase.length - 1; i++) {
        expect(t.takeException(), isNull);
        await t.tap(find.byKey(const ValueKey('tuto-suivant')));
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const ValueKey('tuto-fermer')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('tuto-base')), findsNothing);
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
  });
}
