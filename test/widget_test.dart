// Tests unitaires du modèle (fichier nommé widget_test.dart pour que
// « flutter create . » ne génère pas son exemple par défaut).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseau_jouef/editor/editor_controller.dart';
import 'package:reseau_jouef/logic/topology.dart';
import 'package:reseau_jouef/model/catalogue.dart';
import 'package:reseau_jouef/model/migration.dart';
import 'package:reseau_jouef/version.dart';
import 'package:reseau_jouef/model/geometry.dart';
import 'package:reseau_jouef/model/layout.dart';
import 'package:reseau_jouef/model/track_def.dart';

final courbe = TrackDef.fromJson(
    {'id': 'c', 'gabarit': 'courbe', 'rayon': 358, 'angle': 30});
final droit = TrackDef.fromJson({'id': 'd', 'gabarit': 'droit', 'longueur': 222});
final aig = TrackDef.fromJson({
  'id': 'a', 'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600,
  'angle': 15, 'cote': 'gauche'
});

final plaque = TrackDef.fromJson({
  'id': 'p', 'gabarit': 'plaque_tournante', 'diametre': 200, 'diametre_fosse': 220,
  'pas': 15, 'sorties': [0, 12, 3]
});

TrackDef resoudre(String id) =>
    {'c': courbe, 'd': droit, 'a': aig, 'p': plaque}[id] ?? TrackDef.inconnu(id);

String lireCatalogueDefaut() => File('assets/catalogue/catalogue.json').readAsStringSync();

/// Place [d] pour que son connecteur [cd] rejoigne le connecteur [cp] de [p].
RailInstance accrocher(String id, TrackDef d, RailInstance p, int cp, [int cd = 0]) {
  final f = resoudre(p.defId).connecteurs[cp].pose.toWorld(p.pose);
  final c0 = d.connecteurs[cd].pose;
  final cap = normDeg(f.cap + 180 - c0.cap);
  final rot = rotateOffset(c0.offset, cap);
  return RailInstance(id: id, defId: d.id, x: f.x - rot.dx, y: f.y - rot.dy, cap: cap);
}

Layout ovale() {
  final l = Layout(id: 't', nom: 't');
  var r = RailInstance(id: 'R1', defId: 'c');
  l.rails.add(r);
  for (var i = 2; i <= 12; i++) {
    r = accrocher('R$i', courbe, r, 1);
    l.rails.add(r);
  }
  return l;
}

void main() {
  test('géométrie : courbe 30° R358', () {
    expect(courbe.connecteurs.length, 2);
    expect(courbe.chemins.first.geom.length, closeTo(358 * 30 * kDegToRad, 1e-6));
    final (dist, t) = courbe.chemins.first.geom.nearest(courbe.chemins.first.geom.poseAt(50).offset);
    expect(dist, closeTo(0, 1e-6));
    expect(t, closeTo(50, 1e-6));
  });

  test('aiguillage : 3 connecteurs, 2 états', () {
    expect(aig.connecteurs.length, 3);
    expect(aig.etats.length, 2);
  });

  test('cercle de 12 courbes : fermé, 1 section, pas de boucle de retournement', () {
    final l = ovale();
    final t = calculerTopologie(l, resoudre);
    expect(t.jonctions.length, 12);
    expect(l.sections.length, 1);
    expect(t.avertissements.where((a) => a.startsWith('Boucle')), isEmpty);
  });

  test('coupures : 2 coupures doubles -> 2 sections, ids stables', () {
    final l = ovale();
    calculerTopologie(l, resoudre);
    final idAvant = l.sections.single.id;
    l.coupures.add(Coupure('C1', const Emplacement.jonction('R1', 1)));
    l.coupures.add(Coupure('C2', const Emplacement.surRail('R7', 0, 90)));
    l.alimentations.add(Alimentation('A1', const Emplacement.surRail('R3', 0, 50)));
    final t = calculerTopologie(l, resoudre);
    expect(l.sections.length, 2);
    expect(l.sections.map((s) => s.id), contains(idAvant));
    expect(t.sectionParAlim['A1'], isNotNull);
  });

  test('aiguillage seul : pas de faux positif', () {
    final l = Layout(id: 't', nom: 't');
    l.rails.add(RailInstance(id: 'R1', defId: 'a'));
    final t = calculerTopologie(l, resoudre);
    expect(t.avertissements.where((x) => x.startsWith('Boucle')), isEmpty);
    expect(l.sections.length, 1);
  });

  test('JSON aller-retour', () {
    final l = ovale();
    calculerTopologie(l, resoudre);
    final l2 = Layout.fromJson(l.toJson());
    expect(l2.rails.length, 12);
    expect(l2.sections.length, 1);
  });

  // ------------------------------------------------------------ V1.2

  test('migration V1 -> 1.2 : notes, rails_custom fusionné, version', () {
    final v1 = {
      'format': 'reseau-jouef',
      'version': 1,
      'id': 'p1',
      'nom': 'Ancien',
      'rails': [
        {'id': 'R1', 'def': 'perso_x', 'x': 0, 'y': 0, 'cap': 0, 'niveau': 0}
      ],
      'rails_custom': {
        'perso_x': {'id': 'perso_x', 'gabarit': 'droit', 'longueur': 100}
      },
    };
    final m = migrerProjet(v1);
    expect(m['version_format'], kVersionFormat);
    expect(m['migre_depuis'], '1');
    expect(m.containsKey('rails_custom'), isFalse);
    expect((m['rails'] as List).first['notes'], '');
    expect((m['definitions'] as Map).containsKey('perso_x'), isTrue);
    final l = Layout.fromJson(v1);
    expect(l.rails.single.notes, '');
    expect(l.definitionsSecours.containsKey('perso_x'), isTrue);
    final j = l.toJson();
    expect(j['version_format'], kVersionFormat);
    expect(j.containsKey('rails_custom'), isFalse);
  });

  test('migration : format futur refusé', () {
    expect(() => migrerProjet({'format': 'reseau-jouef', 'version_format': '9.0'}),
        throwsFormatException);
  });

  test('plaque tournante : voies, états, conduction selon la position', () {
    expect(plaque.estPlaque, isTrue);
    expect(plaque.estAiguillage, isFalse);
    expect(plaque.connecteurs.length, 3);
    expect(plaque.etats.length, 3);
    int connVers(int idx) => plaque.connecteurs
        .firstWhere((c) => diffDeg(c.pose.cap, plaque.plaque!.angleSortie(idx)).abs() < 0.01)
        .id;
    final l = Layout(id: 't', nom: 't');
    final p = RailInstance(id: 'P', defId: 'p');
    l.rails
      ..add(p)
      ..add(accrocher('D0', droit, p, connVers(0)))
      ..add(accrocher('D3', droit, p, connVers(3)));
    var t = calculerTopologie(l, resoudre);
    expect(t.sectionParSegment['D0/0/0'], t.sectionParSegment['P/0/0']);
    expect(t.sectionParSegment['D3/0/0'], isNot(t.sectionParSegment['P/0/0']));
    // Les voies sont triées (0, 3, 12) : l'état de la voie 3 est son rang.
    p.etat = plaque.plaque!.sorties.indexOf(3);
    expect(p.etat, 1);
    t = calculerTopologie(l, resoudre);
    expect(t.sectionParSegment['D3/0/0'], t.sectionParSegment['P/1/0']);
    expect(t.sectionParSegment['D0/0/0'], isNot(t.sectionParSegment['P/1/0']));
  });

  test('catalogue par défaut : lisible, sans erreur, plaque et détection', () {
    final c = Catalogue.construire(lireCatalogueDefaut(), null);
    expect(c.erreurs, isEmpty);
    for (final id in ['jouef_droit', 'jouef_aig_g', 'roco_courbe_r2', 'melchior_droit']) {
      expect(c.existe(id), isTrue, reason: 'id V1 conservé : $id');
    }
    expect(c.parId['jouef_r070']!.estPlaque, isTrue);
    expect(c.parId['jouef_contact']!.capteur, 'contact');
    expect(c.parId['jouef_r8076']!.etats.length, 2);
    // Toute entrée non vérifiée explique ce qui manque.
    for (final d in c.rails.where((d) => d.aVerifier)) {
      expect(d.note, isNotNull, reason: d.id);
    }
  });

  test('catalogue utilisateur : surcharge, perso, comparaison', () {
    final defaut = jsonEncode({
      'format': 'catalogue-rails',
      'version_format': '1.2',
      'rails': [
        {'id': 'd1', 'nom': 'Droit', 'gabarit': 'droit', 'longueur': 100}
      ]
    });
    final util = jsonEncode({
      'format': 'catalogue-utilisateur',
      'version_format': '1.2',
      'rails': [
        {'id': 'd1', 'nom': 'Droit', 'gabarit': 'droit', 'longueur': 110},
        {'id': 'p1', 'nom': 'Perso', 'gabarit': 'courbe', 'rayon': 300, 'angle': 20}
      ]
    });
    final c = Catalogue.construire(defaut, util);
    expect(c.rails.length, 2);
    expect(c.estModifie('d1'), isTrue);
    expect(c.estPerso('p1'), isTrue);
    expect(c.parId['p1']!.custom, isTrue);
    expect(c.parId['d1']!.chemins.first.geom.length, closeTo(110, 1e-9));
    expect(memesDefinitions({'a': 1, 'b': 2.0}, {'b': 2, 'a': 1}), isTrue);
    expect(Catalogue.construire(defaut, null).estModifie('d1'), isFalse);
  });

  test('groupe : rotation, décalages fusionnés, duplication, annuler', () {
    final cat = Catalogue.construire(lireCatalogueDefaut(), null);
    final l = Layout(id: 't', nom: 't');
    l.rails
      ..add(RailInstance(id: 'R1', defId: 'jouef_droit'))
      ..add(RailInstance(id: 'R2', defId: 'jouef_droit', x: 300));
    final c = EditorController(catalogue: cat, layout: l);
    c.selection.addAll(['R1', 'R2']);
    c.tournerSelection(90);
    expect(c.rail('R1')!.cap, closeTo(90, 1e-9));
    c.annuler();
    expect(c.rail('R1')!.cap, closeTo(0, 1e-9));
    expect(c.rail('R2')!.x, closeTo(300, 1e-9));
    c.decalerSelection(1, 0);
    c.decalerSelection(10, 0);
    expect(c.rail('R2')!.x, closeTo(311, 1e-9));
    c.annuler(); // une seule étape pour les deux décalages
    expect(c.rail('R2')!.x, closeTo(300, 1e-9));
    c.dupliquerSelection();
    expect(c.layout.rails.length, 4);
    expect(c.selection.length, 2);
    c.annuler();
    expect(c.layout.rails.length, 2);
    c.selection
      ..clear()
      ..add('R1');
    c.repereOrigine = true;
    c.placerSelection(x: 50, y: 20, angle: 45);
    expect(c.rail('R1')!.x, closeTo(50, 1e-9));
    expect(c.rail('R1')!.cap, closeTo(45, 1e-9));
  });
}
