// V5.2 : profil en long adouci. L'altitude reste linéaire au milieu d'un rail ;
// près d'une jonction où la pente change, un raccord parabolique supprime
// l'angle (même pente des deux côtés). Purement visuel.
import 'dart:math' as math;

import '../logic/topology.dart';
import '../model/layout.dart';

/// Demi-longueur maximale du raccord (mm) de part et d'autre d'une jonction.
const double kRaccordPente = 140.0;

class ProfilZ {
  ProfilZ(this.l, this.def, this.topo) {
    for (final r in l.rails) {
      _rails[r.id] = r;
    }
  }

  final Layout l;
  final DefResolver def;
  final Topologie topo;
  final Map<String, RailInstance> _rails = {};

  /// Pente (mm/mm) et longueur du chemin vu depuis le connecteur [conn], en
  /// s'en éloignant. Aiguillage : le chemin actif est retenu.
  (double, double)? _depuis(RailInstance r, int conn) {
    final d = def(r.defId);
    final actifs = cheminsActifs(r, d);
    (double, double)? res;
    for (var i = 0; i < d.chemins.length; i++) {
      final ch = d.chemins[i];
      final len = ch.geom.length;
      if (len <= 0 || ch.vers < 0 || (ch.de != conn && ch.vers != conn)) continue;
      final autre = ch.de == conn ? ch.vers : ch.de;
      final p = ((altitudeConnecteur(l, r, autre) - altitudeConnecteur(l, r, conn)) / len, len);
      if (actifs.contains(i)) return p;
      res ??= p;
    }
    return res;
  }

  /// Altitude (mm, sans exagération) à l'abscisse [s] du chemin [chemin].
  double z(RailInstance r, int chemin, double s) {
    final d = def(r.defId);
    final ch = d.chemins[chemin];
    final len = ch.geom.length;
    final zde = altitudeConnecteur(l, r, ch.de);
    if (len <= 0) return zde;
    final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
    final pente = (zvers - zde) / len;
    var z = zde + pente * s;
    // Une plaque tournante reste plate.
    if (d.plaque != null || ch.vers < 0) return z;
    for (final (conn, dist, a) in [(ch.de, s, pente), (ch.vers, len - s, -pente)]) {
      final autre = topo.partenaire[cleConn(r.id, conn)];
      final v = autre == null ? null : _rails[autre.rail];
      if (v == null) continue;
      final b = _depuis(v, autre!.conn);
      if (b == null) continue;
      final demi = math.min(kRaccordPente, math.min(len, b.$2) / 2);
      if (dist < demi) z += (a + b.$1) * (demi - dist) * (demi - dist) / (4 * demi);
    }
    return z;
  }
}
