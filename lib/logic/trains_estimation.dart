// V2 — Préparation de l'affichage simplifié des trains : distance entre rails
// détecteurs et estimation de la vitesse moyenne entre deux déclenchements.
// L'affichage de la vue 2D/3D utilise `positionEstimee` (stub : pastille posée
// sur le dernier détecteur franchi, avancée à la vitesse estimée).
import '../model/layout.dart';
import '../model/trains.dart';
import 'topology.dart';

class _Arete {
  final String vers;
  final double poids;
  const _Arete(this.vers, this.poids);
}

/// Distance (mm) entre les milieux de deux rails, en suivant la voie ;
/// null si non reliés. Estimation : plus court chemin entre connecteurs +
/// demi-longueur de chaque rail.
double? distanceEntreRails(Layout l, DefResolver def, Topologie t, String a, String b) {
  if (a == b) return 0;
  final adj = <String, List<_Arete>>{};
  void lier(String x, String y, double w) {
    adj.putIfAbsent(x, () => []).add(_Arete(y, w));
    adj.putIfAbsent(y, () => []).add(_Arete(x, w));
  }

  RailInstance? ra, rb;
  for (final r in l.rails) {
    if (r.id == a) ra = r;
    if (r.id == b) rb = r;
    final d = def(r.defId);
    for (final ch in d.chemins) {
      if (ch.vers >= 0) lier(cleConn(r.id, ch.de), cleConn(r.id, ch.vers), ch.geom.length);
    }
  }
  if (ra == null || rb == null) return null;
  for (final j in t.jonctions) {
    lier(j.a.cle, j.b.cle, 0);
  }
  double longueur(RailInstance r) {
    final d = def(r.defId);
    return d.chemins.isEmpty ? 0 : d.chemins.first.geom.length;
  }

  final dist = <String, double>{};
  final file = <String>[];
  for (final c in def(ra.defId).connecteurs) {
    final k = cleConn(ra.id, c.id);
    dist[k] = 0;
    file.add(k);
  }
  final cibles = {for (final c in def(rb.defId).connecteurs) cleConn(rb.id, c.id)};
  double? meilleur;
  // Dijkstra simple (réseaux de quelques centaines de nœuds).
  final fait = <String>{};
  while (file.isNotEmpty) {
    file.sort((x, y) => dist[x]!.compareTo(dist[y]!));
    final x = file.removeAt(0);
    if (!fait.add(x)) continue;
    if (cibles.contains(x)) {
      meilleur = dist[x];
      break;
    }
    for (final e in adj[x] ?? const <_Arete>[]) {
      final n = dist[x]! + e.poids;
      if (n < (dist[e.vers] ?? double.infinity)) {
        dist[e.vers] = n;
        file.add(e.vers);
      }
    }
  }
  if (meilleur == null) return null;
  return meilleur + (longueur(ra) + longueur(rb)) / 2;
}

/// Estime la vitesse d'un train à partir des déclenchements successifs de
/// rails détecteurs.
class EstimateurTrain {
  EstimateurTrain(this.train, this.layout, this.def, this.topo);
  final TrainSimple train;
  final Layout layout;
  final DefResolver def;
  final Topologie topo;

  String? dernierRail;
  double dernierTemps = 0;
  double vitesseMmS = 0;
  final List<String> historique = [];

  /// À appeler à chaque activation d'un rail détecteur par ce train.
  /// Retourne la vitesse estimée (mm/s) si deux détecteurs distincts ont été
  /// franchis à moins de [fenetre] secondes l'un de l'autre.
  double? activation(String rail, double t, {double fenetre = 180}) {
    double? v;
    if (dernierRail != null && dernierRail != rail && t > dernierTemps && t - dernierTemps <= fenetre) {
      final d = distanceEntreRails(layout, def, topo, dernierRail!, rail);
      if (d != null && d > 0) {
        v = d / (t - dernierTemps);
        vitesseMmS = v;
        train.vitesseMmS = v;
      }
    }
    historique.add('${t.toStringAsFixed(1)} s : $rail${v == null ? '' : ' (≈ ${v.round()} mm/s)'}');
    dernierRail = rail;
    dernierTemps = t;
    return v;
  }

  /// Distance parcourue depuis le dernier détecteur à l'instant [t].
  double distanceDepuisDernier(double t) =>
      dernierRail == null ? 0 : vitesseMmS * (t - dernierTemps).clamp(0, double.infinity);

  /// Vitesse à l'échelle HO 1:87 en km/h équivalent (indication).
  double get kmhReel => vitesseMmS * 87 / 1e6 * 3600;
}
