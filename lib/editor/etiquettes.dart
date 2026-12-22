// V6.1 : les noms écrits sur le plan suivent le zoom.
import 'dart:math' as math;

/// Taille (px écran) d'un nom posé sur le plan : [base] au zoom normal
/// (0,4 px/mm et au-delà), proportionnelle en dessous, `null` (masqué) quand
/// elle deviendrait illisible.
double? tailleEtiquette(double echelle, {double base = 11}) {
  final t = base * math.min(1.0, echelle / 0.4);
  return t < 5 ? null : t;
}
