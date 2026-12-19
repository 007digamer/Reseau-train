// V5.9 : recherche d'un chemin entre deux points de la voie, en choisissant la
// position des aiguillages (au lieu de suivre leur position actuelle).
//
// Le chemin respecte : une seule position par aiguillage sur tout le chemin,
// les sections interdites ou occupées, et des aiguillages déjà réservés par
// un autre train (positions imposées). Prise en talon : on passe, comme dans
// `PlanVoie`, sans exiger de position.
import 'dart:math' as math;

import '../model/automatismes.dart' show ChoixChemin;
import '../model/layout.dart';
import 'parcours.dart';
import 'topology.dart';

/// Résultat : ce qu'il faut régler et où le train arrive.
class PlanChemin {
  /// Aiguillage (ou plaque) -> position à commander, dans l'ordre de rencontre.
  final Map<String, int> aiguillages;
  final double longueur;

  /// Sections traversées (départ compris).
  final Set<String> sections;

  /// Rails traversés, dans l'ordre.
  final List<String> rails;

  /// Point d'arrivée, orienté dans le sens de marche.
  final PointVoie arrivee;

  /// Le train est parti dans le sens inverse de sa marche actuelle.
  final bool demiTour;
  const PlanChemin(this.aiguillages, this.longueur, this.sections, this.rails, this.arrivee, {this.demiTour = false});
}

class _Noeud {
  final String rail;
  final int chemin;
  final int sens;
  final double tEntree;
  final double cumul; // distance parcourue avant d'entrer dans ce chemin
  final double cout;
  final Map<String, int> affectes;
  final List<String> ordre; // rails dont la position a été choisie (ordre de rencontre)
  final List<String> rails;
  final Set<String> sections; // sections des chemins déjà parcourus en entier
  final bool partiel; // chemin qui traverse une section bloquée : on ne peut qu'y atteindre la cible
  _Noeud(this.rail, this.chemin, this.sens, this.tEntree, this.cumul, this.cout, this.affectes, this.ordre, this.rails,
      this.sections, this.partiel);
}

class _Entree {
  final double cout;
  final _Noeud? noeud; // non nul : à développer
  final PlanChemin? fin; // non nul : chemin complet trouvé
  _Entree(this.cout, {this.noeud, this.fin});
}

/// File de priorité (tas binaire) sur le coût.
class _Tas {
  final List<_Entree> _a = [];
  bool get estVide => _a.isEmpty;

  void ajouter(_Entree e) {
    _a.add(e);
    var i = _a.length - 1;
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_a[p].cout <= _a[i].cout) break;
      final x = _a[p];
      _a[p] = _a[i];
      _a[i] = x;
      i = p;
    }
  }

  _Entree retirer() {
    final top = _a.first;
    final dernier = _a.removeLast();
    if (_a.isNotEmpty) {
      _a[0] = dernier;
      var i = 0;
      while (true) {
        final g = 2 * i + 1, d = g + 1;
        var m = i;
        if (g < _a.length && _a[g].cout < _a[m].cout) m = g;
        if (d < _a.length && _a[d].cout < _a[m].cout) m = d;
        if (m == i) break;
        final x = _a[m];
        _a[m] = _a[i];
        _a[i] = x;
        i = m;
      }
    }
    return top;
  }
}

class Planificateur {
  Planificateur(this.v) {
    for (final r in v.layout.rails) {
      _rails[r.id] = r;
    }
  }
  final PlanVoie v;
  final Map<String, RailInstance> _rails = {};

  /// Surcoût (mm) d'un aiguillage supplémentaire quand on cherche « moins d'aiguillages ».
  static const double penaliteAiguillage = 1500;

  /// Surcoût (mm) d'un demi-tour au départ.
  static const double penaliteDemiTour = 400;
  static const double penaliteChangement = 5;
  static const int maxNoeuds = 30000;

  /// Cherche un chemin de [depart] à l'emplacement [cible]. [bloquees] : sections
  /// à éviter (autres trains, sections interdites) ; [imposes] : aiguillages dont
  /// la position ne peut pas changer (réservés par un autre train). Les sections
  /// du point de départ ne bloquent jamais (le train y est déjà).
  PlanChemin? chercher(PointVoie depart, Emplacement cible,
      {Set<String> bloquees = const {},
      Map<String, int> imposes = const {},
      Map<String, int> actuels = const {},
      ChoixChemin choix = ChoixChemin.plusCourt,
      double maxMm = 60000}) {
    final cibles = v.ciblesDe(cible);
    if (cibles.isEmpty || !_rails.containsKey(depart.rail)) return null;
    final interdites = bloquees.difference(v.sectionsDe(depart.rail, depart.chemin, depart.t, depart.t));
    final tas = _Tas();
    final meilleurs = <String, double>{};
    var vus = 0;

    String signature(String rail, int chemin, int sens, Map<String, int> a) {
      final cles = a.keys.toList()..sort();
      return '$rail/$chemin/$sens|${[for (final k in cles) '$k=${a[k]}'].join(',')}';
    }

    tas.ajouter(_Entree(0,
        noeud: _Noeud(depart.rail, depart.chemin, depart.sens, depart.t, 0, 0, Map.of(imposes), [], [depart.rail], {},
            false)));

    while (!tas.estVide && vus < maxNoeuds) {
      final e = tas.retirer();
      if (e.fin != null) return e.fin;
      final n = e.noeud!;
      vus++;
      final d = v.def(_rails[n.rail]!.defId);
      final ch = d.chemins[n.chemin];
      final fin = n.sens > 0 ? ch.geom.length : 0.0;

      // La cible est-elle sur ce morceau de chemin ?
      for (final c in cibles) {
        if (c.$1 != n.rail || c.$2 != n.chemin) continue;
        if ((c.$3 - n.tEntree) * n.sens < -0.01 || (fin - c.$3) * n.sens < -0.01) continue;
        final dernier = v.sectionsDe(n.rail, n.chemin, n.tEntree, c.$3);
        if (dernier.any(interdites.contains)) continue;
        final dist = (c.$3 - n.tEntree).abs();
        tas.ajouter(_Entree(n.cout + dist,
            fin: PlanChemin({for (final r in n.ordre) r: n.affectes[r]!}, n.cumul + dist, {...n.sections, ...dernier},
                n.rails, PointVoie(n.rail, n.chemin, c.$3, n.sens))));
      }
      if (n.partiel) continue;

      // Suite : connecteur de sortie.
      final conn = n.sens > 0 ? ch.vers : ch.de;
      if (conn < 0) continue;
      final longueurTroncon = (fin - n.tEntree).abs();
      final cumul = n.cumul + longueurTroncon;
      if (cumul > maxMm) continue;
      final autre = v.topo.partenaire[cleConn(n.rail, conn)];
      if (autre == null || !_rails.containsKey(autre.rail)) continue;
      final sectionsAvant = {...n.sections, ...v.sectionsDe(n.rail, n.chemin, n.tEntree, fin)};
      final dB = v.def(_rails[autre.rail]!.defId);
      final candidats = <(int, int)>[];
      for (var pi = 0; pi < dB.chemins.length; pi++) {
        if (dB.chemins[pi].de == autre.conn) candidats.add((pi, 1));
        if (dB.chemins[pi].vers == autre.conn) candidats.add((pi, -1));
      }
      if (candidats.isEmpty) continue;

      // Variantes possibles : (chemin, sens, position imposée ou null).
      final variantes = <(int, int, int?)>[];
      if (dB.etats.isEmpty) {
        variantes.add((candidats.first.$1, candidats.first.$2, null));
      } else {
        final choisir = candidats.length > 1 || dB.selonEtat;
        for (final x in candidats) {
          if (!choisir) {
            variantes.add((x.$1, x.$2, null));
            continue;
          }
          for (var s = 0; s < dB.etats.length; s++) {
            if (dB.etats[s].contains(x.$1)) variantes.add((x.$1, x.$2, s));
          }
        }
      }

      for (final (pi, sens, etat) in variantes) {
        var ordre = n.ordre;
        var nouveaux = n.affectes;
        var surcout = 0.0;
        if (etat != null) {
          final deja = n.affectes[autre.rail];
          if (deja != null && deja != etat) continue; // une seule position par aiguillage
          if (deja == null) {
            nouveaux = {...n.affectes, autre.rail: etat};
            ordre = [...n.ordre, autre.rail];
            if (choix == ChoixChemin.moinsAiguillages) surcout = penaliteAiguillage;
            // À coût égal, on préfère ne pas manœuvrer l'aiguillage.
            final a = actuels[autre.rail];
            if (a != null && a != etat) surcout += penaliteChangement;
          }
        }
        final geom = dB.chemins[pi].geom;
        final tEntree = sens > 0 ? 0.0 : geom.length;
        final tSortie = sens > 0 ? geom.length : 0.0;
        final secs = v.sectionsDe(autre.rail, pi, tEntree, tSortie);
        var partiel = false;
        if (secs.any(interdites.contains)) {
          // Chemin qui ne vaut que s'il contient la cible (arrêt avant la section bloquée).
          if (!cibles.any((c) => c.$1 == autre.rail && c.$2 == pi)) continue;
          partiel = true;
        }
        final cle = signature(autre.rail, pi, sens, nouveaux) + (partiel ? 'p' : '');
        final cout = n.cout + longueurTroncon + surcout;
        final connu = meilleurs[cle];
        if (connu != null && connu <= cout) continue;
        meilleurs[cle] = cout;
        tas.ajouter(_Entree(cout,
            noeud: _Noeud(autre.rail, pi, sens, tEntree, cumul, cout, nouveaux, ordre, [...n.rails, autre.rail],
                sectionsAvant, partiel)));
      }
    }
    return null;
  }

  /// Chemin de [depart] jusqu'à la dernière cible de [cibles], en passant
  /// par les précédentes. Les positions d'aiguillages se cumulent (une seule par
  /// aiguillage sur l'ensemble). Le train peut aussi partir en sens inverse
  /// (demi-tour), au prix d'une pénalité ; [demiTourPermis] = faux l'interdit.
  PlanChemin? chercherVia(PointVoie depart, List<Emplacement> cibles,
      {Set<String> bloquees = const {},
      Map<String, int> imposes = const {},
      Map<String, int> actuels = const {},
      ChoixChemin choix = ChoixChemin.plusCourt,
      bool demiTourPermis = true}) {
    if (cibles.isEmpty) return null;
    PlanChemin? sens(PointVoie p, bool demi) {
      var courant = p;
      final affectes = Map<String, int>.of(imposes);
      final nouveaux = <String, int>{};
      var longueur = demi ? penaliteDemiTour : 0.0;
      final secs = <String>{};
      final rails = <String>[];
      PointVoie? arrivee;
      for (final c in cibles) {
        final r = chercher(courant, c, bloquees: bloquees, imposes: affectes, actuels: actuels, choix: choix);
        if (r == null) return null;
        for (final e in r.aiguillages.entries) {
          affectes[e.key] = e.value;
          nouveaux[e.key] = e.value;
        }
        longueur += r.longueur;
        secs.addAll(r.sections);
        rails.addAll(r.rails);
        arrivee = r.arrivee;
        courant = r.arrivee;
      }
      return PlanChemin(nouveaux, longueur, secs, rails, arrivee!, demiTour: demi);
    }

    final droit = sens(depart, false);
    if (!demiTourPermis) return droit;
    final inverse = sens(depart.demiTour, true);
    if (droit == null) return inverse;
    if (inverse == null) return droit;
    return inverse.longueur < droit.longueur ? inverse : droit;
  }
}

/// Probabilité de choix égale entre les positions libres d'un aiguillage.
int choisirAuHasard(List<int> libres, math.Random r) => libres[r.nextInt(libres.length)];
