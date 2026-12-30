// Voie de garage : section courte en cul-de-sac, isolée par une coupure.
// V7 : elle n'a plus sa propre sortie ; un relais placé sur une file la relie à
// la ligne voisine. Au repos le relais est ouvert : la voie est morte et la
// locomotive désactivée. Détection automatique, forçable par section (voir
// Automatismes.garages). Pur calcul.
import '../model/layout.dart';
import 'topology.dart';

/// Au-delà, une section en cul-de-sac est une ligne, pas un garage.
const double kGarageMaxMm = 1500;

/// Longueur, bouts de voie libres, sorties et sections voisines d'une section.
({double longueur, int fonds, int sorties, Set<String> voisines}) _abords(
    Topologie topo, String section) {
  var longueur = 0.0;
  final sorties = <String>{};
  final fonds = <String>{};
  final autres = <String>{};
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
        final x = topo.sectionParSegment[voisin];
        if (x != section) {
          sorties.add('${s.rail}/${s.chemin}/${bout ? s.index : s.index - 1}');
          if (x != null) autres.add(x);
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
      if (voisines.any((x) => x != section)) {
        sorties.add(cle);
        autres.addAll(voisines.where((x) => x != section));
      }
    }
  }
  return (longueur: longueur, fonds: fonds.length, sorties: sorties.length, voisines: autres);
}

/// Section alimentée, avec au moins un bout de voie libre, une seule sortie vers
/// une autre section et au plus [kGarageMaxMm] de voie.
bool garageDetecte(Topologie topo, String section) {
  if (!topo.sectionsAlimentees.contains(section)) return false;
  final a = _abords(topo, section);
  return a.fonds > 0 && a.sorties == 1 && a.longueur <= kGarageMaxMm;
}

/// Choix de l'utilisateur, sinon détection.
bool estVoieDeGarage(Layout l, Topologie topo, String section) =>
    l.automatismes.garages[section] ?? garageDetecte(topo, section);

/// Ligne qui alimente la voie de garage [section] à travers le relais : la
/// première section alimentée voisine qui n'est pas elle-même un garage (on
/// traverse les garages en enfilade). Null : pas de ligne à côté.
String? ligneDeGarage(Layout l, Topologie topo, String section) {
  if (!topo.sectionsAlimentees.contains(section) || !estVoieDeGarage(l, topo, section)) return null;
  final vues = {section};
  final file = [section];
  for (var i = 0; i < file.length; i++) {
    for (final x in _abords(topo, file[i]).voisines.toList()..sort(compareIds)) {
      if (!vues.add(x)) continue;
      if (topo.sectionsAlimentees.contains(x) && !estVoieDeGarage(l, topo, x)) return x;
      file.add(x);
    }
  }
  return null;
}
