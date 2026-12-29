// V6.8 — Voie de garage : section courte en cul-de-sac, isolée par une coupure.
// Un train qui y entre en direction du fond est arrêté en douceur en 3 s (moins
// si la voie restante est trop courte). Détection automatique, forçable par
// section (voir Automatismes.garages). Pur calcul.
import 'dart:math' as math;

import '../model/layout.dart';
import 'topology.dart';

/// Au-delà, une section en cul-de-sac est une ligne, pas un garage.
const double kGarageMaxMm = 1500;

/// Durée de l'arrêt doux (s).
const double kGarageArretS = 3;

/// Marge gardée avant le fond de la voie (mm).
const double kGarageMargeMm = 30;

/// Section alimentée, avec au moins un bout de voie libre, une seule sortie vers
/// une autre section et au plus [kGarageMaxMm] de voie.
bool garageDetecte(Topologie topo, String section) {
  if (!topo.sectionsAlimentees.contains(section)) return false;
  var longueur = 0.0;
  final sorties = <String>{};
  final fonds = <String>{};
  for (final e in topo.sectionParSegment.entries) {
    if (e.value != section) continue;
    final s = topo.segments[e.key];
    if (s == null) continue;
    longueur += (s.t1 - s.t0).abs();
    final coupes = topo.coupuresParChemin[cleChemin(s.rail, s.chemin)]?.length ?? 0;
    final chemin = topo.extremites[cleChemin(s.rail, s.chemin)];
    if (chemin == null) continue;
    for (final bout in const [false, true]) {
      // Coupure au milieu du rail : la voie continue dans le segment voisin.
      if (bout ? s.index < coupes : s.index > 0) {
        final voisin = cleSegment(s.rail, s.chemin, s.index + (bout ? 1 : -1));
        if (topo.sectionParSegment[voisin] != section) {
          sorties.add('${s.rail}/${s.chemin}/${bout ? s.index : s.index - 1}');
        }
        continue;
      }
      final conn = bout ? chemin.$2 : chemin.$1;
      if (conn < 0) {
        fonds.add('${s.rail}/${s.chemin}/butoir');
        continue;
      }
      final cle = cleConn(s.rail, conn);
      final autre = topo.partenaire[cle];
      if (autre == null) {
        fonds.add(cle);
        continue;
      }
      final voisines = topo.sectionsAuConnecteur[autre.cle] ?? const <String>{};
      if (voisines.any((x) => x != section)) sorties.add(cle);
    }
  }
  return fonds.isNotEmpty && sorties.length == 1 && longueur <= kGarageMaxMm;
}

/// Choix de l'utilisateur, sinon détection.
bool estVoieDeGarage(Layout l, Topologie topo, String section) =>
    l.automatismes.garages[section] ?? garageDetecte(topo, section);

/// Arrêt en cours dans une voie de garage.
class ArretGarage {
  ArretGarage(this.train, this.depuis, this.pctDepart, this.pctMini, this.duree);
  final String train;
  final DateTime depuis;
  final double pctDepart, pctMini;

  /// Durée de la descente (s).
  final double duree;

  bool termine(DateTime t) => t.difference(depuis).inMicroseconds / 1e6 >= duree;

  /// Puissance maximale à l'instant [t] : descente linéaire jusqu'au seuil de
  /// roulage, puis zéro.
  double plafond(DateTime t) {
    final x = t.difference(depuis).inMicroseconds / 1e6 / duree;
    if (x >= 1) return 0;
    return pctDepart - (pctDepart - pctMini) * math.max(0, x);
  }
}

/// Durée de la descente : 3 s, raccourcie si le train (à [vitesse] mm/s)
/// risque d'atteindre le fond, à [distance] mm, avant la fin.
double dureeArretGarage(double vitesse, double distance) {
  if (vitesse <= 0) return kGarageArretS;
  // Pendant la descente, le train parcourt environ 65 % de vitesse × durée.
  final t = math.max(0, distance - kGarageMargeMm) / (vitesse * 0.65);
  return t.clamp(0.3, kGarageArretS).toDouble();
}
