// V6.7 — « Ranger le câblage » : modules replacés en colonnes à côté de la
// table, zones de couleur autour des groupes, et chemin des fils autour de la
// table. Aucune dépendance à l'interface : testable.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../model/cablage.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'extensions.dart';
import 'routage.dart';
import 'topology.dart';

const double _marge = 30, _titre = 22, _ecartV = 42, _ecartBlocs = 46;

/// Emprise de la table (supports), sinon des rails ; null si le plan est vide.
Rect? tableDe(Layout l, DefResolver def) {
  Rect? r;
  for (final s in l.support) {
    final x = Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur);
    r = r == null ? x : r.expandToInclude(x);
  }
  if (r != null) return r;
  for (final rail in l.rails) {
    final x = Rect.fromCircle(center: Offset(rail.x, rail.y), radius: def(rail.defId).rayonEnglobant);
    r = r == null ? x : r.expandToInclude(x);
  }
  return r;
}

/// Coudes d'un fil qui contourne la table : de la broche [broche] (module à
/// droite de la table) au point [plan], par le haut ou le bas selon le plus
/// proche. [voie] : une voie par réseau, les fils d'un réseau restent groupés.
List<Offset> cheminGaine(Offset broche, Offset plan, Rect table, int voie) {
  final ecart = 40 + voie * 9.0;
  final x = table.right + ecart;
  final y = plan.dy < table.center.dy ? table.top - ecart : table.bottom + ecart;
  return [Offset(x, broche.dy), Offset(x, y), Offset(plan.dx, y)];
}

class _Bloc {
  _Bloc(this.nom, {this.zone});
  final String nom;
  final ZoneCablage? zone;
  final List<ComposantInstance> modules = [], cartes = [];
}

const Map<String, String> _nomsCategories = {
  'relais': 'Relais',
  'puissance': 'Traction',
  'sortie': 'Feux et sorties',
  'entree': 'Boutons et capteurs',
  'extension': 'Extensions de broches',
  'carte': 'Carte',
  'alimentation': 'Alimentations',
};

/// Replace les modules et les zones. Les zones faites à la main gardent leurs
/// composants ; les zones créées par un rangement précédent sont refaites.
/// [pointPlan] : position d'une borne de rail ou d'alimentation.
void rangerCablage(Layout l, DefResolver def, Offset? Function(Borne) pointPlan,
    {bool composants = true, bool zones = true}) {
  final cab = l.cablage;
  for (final f in cab.fils) {
    f.points = [];
  }
  if (!composants) return;
  cab.zones.removeWhere((z) => z.auto);
  final table = tableDe(l, def) ?? const Rect.fromLTWH(0, 0, 1000, 600);
  final connus = [for (final k in cab.composants) if (k.def != null) k];
  if (connus.isEmpty) return;
  final parId = {for (final k in connus) k.id: k};

  // ---- voisins et cibles sur le plan
  final voisins = <String, List<String>>{for (final k in connus) k.id: []};
  final cibles = <String, List<Offset>>{for (final k in connus) k.id: []};
  final rails = <String, Set<String>>{for (final k in connus) k.id: {}};
  for (final f in cab.fils) {
    for (final (ici, autre) in [(f.a, f.b), (f.b, f.a)]) {
      if (ici.genre != GenreBorne.composant || !parId.containsKey(ici.element)) continue;
      if (autre.genre == GenreBorne.composant) {
        if (parId.containsKey(autre.element)) voisins[ici.element]!.add(autre.element);
      } else {
        final p = pointPlan(autre);
        if (p != null) cibles[ici.element]!.add(p);
        if (autre.genre == GenreBorne.rail) rails[ici.element]!.add(autre.element);
      }
    }
  }

  // ---- groupes
  final blocs = <String, _Bloc>{};
  final reste = <ComposantInstance>[];
  for (final k in connus) {
    final z = cab.zoneDe(k);
    if (z == null) {
      reste.add(k);
      continue;
    }
    final b = blocs[z.id] ??= _Bloc(z.nom, zone: z);
    (k.def!.estCarte ? b.cartes : b.modules).add(k);
  }
  final parCarte = extensionsDe(l).isNotEmpty;
  final cartes = [for (final k in connus) if (k.def!.estCarte) k];
  if (parCarte) {
    final principale = carteMaitre(l) ?? (cartes.isEmpty ? null : cartes.first);
    final maitre = <String, String>{for (final k in cartes) k.id: k.id};
    // Chaque module va avec la carte à laquelle il a le plus de fils, sinon
    // avec celle de ses voisins.
    for (var tour = 0; tour < 4; tour++) {
      for (final k in connus) {
        if (maitre.containsKey(k.id) || k.def!.categorie == 'alimentation') continue;
        final n = <String, int>{};
        for (final v in voisins[k.id]!) {
          final m = tour == 0 ? (parId[v]!.def!.estCarte ? v : null) : maitre[v];
          if (m != null) n.update(m, (x) => x + 1, ifAbsent: () => 1);
        }
        if (n.isNotEmpty) maitre[k.id] = n.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      }
    }
    for (final k in reste) {
      final alim = k.def!.categorie == 'alimentation';
      final m = alim ? null : parId[maitre[k.id] ?? principale?.id];
      final b = alim || m == null
          ? (blocs['alim'] ??= _Bloc(alim ? 'Alimentations' : 'Divers'))
          : (blocs['c${m.id}'] ??= _Bloc(m.nom));
      (k.def!.estCarte ? b.cartes : b.modules).add(k);
    }
  } else {
    for (final k in reste) {
      final cat = k.def!.categorie;
      final b = blocs[cat] ??= _Bloc(_nomsCategories[cat] ?? 'Divers');
      (k.def!.estCarte ? b.cartes : b.modules).add(k);
    }
  }

  // ---- colonnes : modules près de la table, cartes ensuite, alimentations au bout
  double hauteurCible(ComposantInstance k) {
    final c = cibles[k.id]!;
    return c.isEmpty ? double.infinity : c.fold(0.0, (s, p) => s + p.dy) / c.length;
  }

  for (final b in blocs.values) {
    b.modules.sort((x, y) {
      final c = hauteurCible(x).compareTo(hauteurCible(y));
      return c != 0 ? c : x.nom.compareTo(y.nom);
    });
  }
  bool alimentations(_Bloc b) =>
      b.cartes.isEmpty && b.modules.every((k) => k.def!.categorie == 'alimentation');
  final liste = blocs.values.toList();
  double cibleBloc(_Bloc b) {
    final h = [for (final k in b.modules) hauteurCible(k)].where((v) => v.isFinite).toList();
    return h.isEmpty ? double.infinity : h.reduce((x, y) => x + y) / h.length;
  }

  liste.sort((x, y) => cibleBloc(x).compareTo(cibleBloc(y)));
  final fin = [for (final b in liste) if (alimentations(b)) b];
  final principaux = [for (final b in liste) if (!alimentations(b)) b];
  final largeurModules = <double>[
    0,
    for (final b in principaux)
      for (final k in b.modules) k.def!.largeur,
  ].reduce(math.max);
  // Couloir assez large pour les fils qui le traversent.
  final entre = cab.fils.where((f) {
    final a = parId[f.a.element], b = parId[f.b.element];
    return a != null && b != null && a.def!.estCarte != b.def!.estCarte;
  }).length;
  final couloir = (entre * 4.0 + 90).clamp(150.0, 520.0);
  final hauteurMax = math.max(1500.0, table.height);

  // Les lignes de la gaine passent à droite de la table : on laisse la place.
  final nbGaines = math.min(30, cab.fils.where((f) => f.a.genre != f.b.genre).length);
  final x0 = table.right + 70 + nbGaines * 9;
  final xCartes = x0 + (largeurModules == 0 ? 0 : largeurModules + couloir);

  var y = table.top;
  var droite = x0;
  void poser(ComposantInstance k, double x, double y) {
    k.rotation = 0;
    k.x = aimanterValeur(x);
    k.y = aimanterValeur(y);
    droite = math.max(droite, k.emprise.right);
  }

  double empiler(List<ComposantInstance> ks, double x, double y0) {
    var y = y0;
    for (final k in ks) {
      poser(k, x, y);
      y += k.def!.hauteur + _ecartV;
    }
    return ks.isEmpty ? y0 : y - _ecartV;
  }

  // Sans carte dans les groupes de modules, la carte est à leur hauteur, à droite.
  final avecModules = [for (final b in principaux) if (b.modules.isNotEmpty) b];
  final seulesCartes = [for (final b in principaux) if (b.modules.isEmpty) b];
  var colonne = 0.0; // décalage des sous-colonnes quand la hauteur déborde
  for (final b in avecModules) {
    final haut = y + _titre + _marge;
    if (haut - table.top > hauteurMax && y > table.top) {
      y = table.top;
      colonne = droite - x0 + couloir;
    }
    final h = y + _titre + _marge;
    final basModules = empiler(b.modules, x0 + colonne, h);
    final basCartes = empiler(b.cartes, xCartes + colonne, h);
    y = math.max(basModules, basCartes) + _marge + _ecartBlocs;
  }
  var yc = table.top;
  final xSeules = math.max(xCartes + colonne, avecModules.isEmpty ? x0 : droite + couloir);
  for (final b in seulesCartes) {
    yc = empiler(b.cartes, xSeules, yc + _titre + _marge) + _marge + _ecartBlocs;
  }
  var ya = table.top;
  final xAlim = droite + couloir;
  for (final b in fin) {
    ya = empiler(b.modules, xAlim, ya + _titre + _marge) + _marge + _ecartBlocs;
  }

  // ---- sens des modules : les broches regardent ce qu'elles raccordent
  for (final k in connus) {
    var score = 0;
    for (final f in cab.fils) {
      for (final (ici, autre) in [(f.a, f.b), (f.b, f.a)]) {
        if (ici.genre != GenreBorne.composant || ici.element != k.id) continue;
        final dir = k.directionBroche(ici.broche);
        final cible = autre.genre == GenreBorne.composant ? parId[autre.element]?.centre : pointPlan(autre);
        if (dir == null || cible == null) continue;
        final dx = cible.dx - k.centre.dx;
        if (dx.abs() > 1) score += (dir.dx > 0) == (dx > 0) ? 1 : -1;
      }
    }
    if (score < 0) k.rotation = 180;
  }

  // ---- zones de couleur
  var n = cab.zones.length;
  final videsY = <double>[y];
  for (final b in blocs.values) {
    final ks = [...b.modules, ...b.cartes];
    if (ks.isEmpty) continue;
    var r = ks.first.emprise;
    for (final k in ks) {
      r = r.expandToInclude(k.emprise);
    }
    r = Rect.fromLTRB(r.left - _marge, r.top - _marge - _titre, r.right + _marge, r.bottom + _marge);
    var z = b.zone;
    if (z == null) {
      if (!zones) continue;
      var i = 1;
      while (cab.zones.any((e) => e.id == 'Z$i')) {
        i++;
      }
      z = ZoneCablage('Z$i', b.nom, 0, 0, 0, 0, couleur: _couleurs[n++ % _couleurs.length], auto: true);
      // Une zone avec une carte d'extension ne doit câbler que ses éléments :
      // on lui donne les sections qu'elle dessert déjà.
      if (b.cartes.any(estExtension)) {
        final servis = {for (final k in ks) ...rails[k.id]!};
        z.sections.addAll([
          for (final s in l.sections)
            if (s.rails.any(servis.contains)) s.id
        ]);
      }
      cab.zones.add(z);
    }
    z
      ..x = r.left
      ..y = r.top
      ..largeur = r.width
      ..hauteur = r.height;
  }
  // Zones faites à la main restées vides : sous le reste.
  for (final z in cab.zones) {
    if (blocs.containsKey(z.id) || z.auto) continue;
    z
      ..x = x0 - _marge
      ..y = videsY.last;
    videsY.add(z.y + z.hauteur + _ecartBlocs);
  }
}

const List<int> _couleurs = [0xFF2E86C1, 0xFF27AE60, 0xFFE67E22, 0xFF8E44AD, 0xFFC0392B, 0xFF16A085];
