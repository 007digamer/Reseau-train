// V6.6 : découpe le plan en un dessin par niveau (« niveaux séparés »).
// On se fie aux altitudes réelles des extrémités, pas au numéro de niveau :
// un rail posé au bout d'une rampe garde souvent le niveau de départ.
import 'dart:math' as math;

import '../model/layout.dart';
import 'topology.dart';

const double _kTol = 0.5; // mm

/// Raccord entre une voie du niveau et une voie de liaison (rampe).
class Liaison {
  const Liaison(this.rail, this.connecteur, this.vers, this.suivant);
  final String rail;
  final int connecteur;

  /// V6.7 : premier rail de la liaison, dessiné en pointillé.
  final String suivant;

  /// Altitude atteinte en suivant la liaison (mm).
  final double vers;
}

class CoucheNiveau {
  CoucheNiveau(this.altitude, this.titre);
  final double altitude;
  final String titre;

  /// Rails à cette altitude.
  final Set<String> pleins = {};

  /// Rampes qui partent de ce niveau ou y arrivent : dessinées estompées.
  final Set<String> pales = {};
  final List<Liaison> liaisons = [];

  /// Rails de liaison raccordés directement au niveau.
  Set<String> get suivants => {for (final l in liaisons) l.suivant};
}

List<CoucheNiveau> separerNiveaux(Layout l, DefResolver def, Topologie topo) {
  final rails = {for (final r in l.rails) r.id: r};
  final alts = <String, List<double>>{
    for (final r in l.rails)
      r.id: [for (final c in def(r.defId).connecteurs) altitudeConnecteur(l, r, c.id)],
  };
  double bas(String id) => alts[id]!.isEmpty ? 0 : alts[id]!.reduce(math.min);
  double haut(String id) => alts[id]!.isEmpty ? 0 : alts[id]!.reduce(math.max);
  bool plat(String id) => haut(id) - bas(id) <= _kTol;
  List<String> voisins(String id) => [
        for (final c in def(rails[id]!.defId).connecteurs)
          if (topo.partenaire[cleConn(id, c.id)] case final p? when rails.containsKey(p.rail)) p.rail,
      ];

  /// Ensembles de rails raccordés entre eux et vérifiant [garde].
  List<List<String>> groupes(bool Function(String) garde, bool Function(String, String) lie) {
    final vus = <String>{};
    final res = <List<String>>[];
    for (final id in rails.keys) {
      if (vus.contains(id) || !garde(id)) continue;
      final g = [id];
      vus.add(id);
      for (var i = 0; i < g.length; i++) {
        for (final v in voisins(g[i])) {
          if (!vus.contains(v) && garde(v) && lie(g[i], v)) {
            vus.add(v);
            g.add(v);
          }
        }
      }
      res.add(g);
    }
    return res;
  }

  final niveaux = [for (final n in l.niveaux) n.altitude];
  bool declare(double z) => niveaux.any((a) => (a - z).abs() <= _kTol);
  final altitudes = <double>[];
  void ajouter(double z) {
    if (!altitudes.any((a) => (a - z).abs() <= _kTol)) altitudes.add(z);
  }

  for (final id in rails.keys) {
    if (plat(id) && declare(bas(id))) ajouter(bas(id));
  }
  // Plateau hors niveau déclaré : voie plate sans voisin plus haut (ou plus bas).
  // Un palier au milieu d'une rampe a les deux et reste dans la liaison.
  for (final g in groupes(
      (id) => plat(id) && !declare(bas(id)), (a, b) => (bas(a) - bas(b)).abs() <= _kTol)) {
    final z = bas(g.first);
    final autour = [for (final id in g) ...voisins(id)];
    final monte = autour.any((v) => haut(v) > z + _kTol);
    final descend = autour.any((v) => bas(v) < z - _kTol);
    if (!(monte && descend)) ajouter(z);
  }

  bool surUnNiveau(String id) => plat(id) && altitudes.any((a) => (a - bas(id)).abs() <= _kTol);
  final rampes = groupes((id) => !surUnNiveau(id), (_, __) => true);
  // Rampe qui ne touche aucun niveau (en cours de montage) : on la montre quand même.
  for (final g in rampes) {
    final z0 = g.map(bas).reduce(math.min), z1 = g.map(haut).reduce(math.max);
    if (!altitudes.any((a) => a >= z0 - _kTol && a <= z1 + _kTol)) ajouter(z0);
  }
  altitudes.sort();

  final couches = <CoucheNiveau>[];
  for (final z in altitudes) {
    final noms = [
      for (final n in l.niveaux)
        if ((n.altitude - z).abs() <= _kTol) n.nom,
    ];
    final titre = '${noms.isEmpty ? 'Plateau' : noms.join(' / ')} (${z.toStringAsFixed(0)} mm)';
    final k = CoucheNiveau(z, titre);
    for (final id in rails.keys) {
      if (surUnNiveau(id) && (bas(id) - z).abs() <= _kTol) k.pleins.add(id);
    }
    for (final g in rampes) {
      final z0 = g.map(bas).reduce(math.min), z1 = g.map(haut).reduce(math.max);
      if (z < z0 - _kTol || z > z1 + _kTol) continue;
      k.pales.addAll(g);
      final vers = (z1 - z).abs() >= (z - z0).abs() ? z1 : z0;
      final dans = g.toSet();
      for (final id in k.pleins) {
        for (final c in def(rails[id]!.defId).connecteurs) {
          final p = topo.partenaire[cleConn(id, c.id)];
          if (p != null && dans.contains(p.rail)) k.liaisons.add(Liaison(id, c.id, vers, p.rail));
        }
      }
    }
    couches.add(k);
  }
  return couches;
}
