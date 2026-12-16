// V5 : vitesses apprises d'un train. Une mesure = distance entre deux ILS /
// temps entre leurs déclenchements, à une puissance donnée. Modèle utilisé pour
// les puissances non mesurées : v = gain × (puissance − seuil de démarrage).
import 'dart:math' as math;

import '../model/trains.dart';

/// Seuil de démarrage supposé tant que deux puissances n'ont pas été mesurées.
const double kSeuilDefaut = 15;

int palier(double pct) => (pct / 5).round().clamp(1, 20).toInt() * 5;

String cleTroncon(String de, String vers) => '$de>$vers';

double _moyenne(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;

/// Puissance (%) sous laquelle le train ne roule pas, déduite des tronçons
/// mesurés à au moins deux puissances.
double seuilDemarrage(TrainSimple t) {
  final seuils = <double>[];
  var mini = 100;
  for (final m in t.mesures.values) {
    if (m.isEmpty) continue;
    final a = m.keys.reduce(math.min), b = m.keys.reduce(math.max);
    mini = math.min(mini, a);
    final va = m[a]!, vb = m[b]!;
    if (a != b && vb > va) seuils.add(a - va * (b - a) / (vb - va));
  }
  final s = seuils.isEmpty ? kSeuilDefaut : _moyenne(seuils);
  return s.clamp(0.0, math.max(0, mini - 5).toDouble()).toDouble();
}

/// Vitesse attendue (mm/s) sur [troncon] à [pct] % ; null si rien n'est appris.
double? vitesseEstimee(TrainSimple t, String? troncon, double pct) {
  if (pct <= 0) return 0;
  Map<int, double>? m;
  if (troncon != null) {
    m = t.mesures[troncon];
    final direct = m?[palier(pct)];
    if (direct != null) return direct;
    if (m == null) {
      final i = troncon.indexOf('>');
      m = t.mesures[cleTroncon(troncon.substring(i + 1), troncon.substring(0, i))];
    }
  }
  // Tronçon connu (ou son inverse), sinon moyenne de tous les tronçons.
  final sources = m != null && m.isNotEmpty ? [m] : [for (final x in t.mesures.values) if (x.isNotEmpty) x];
  if (sources.isEmpty) return null;
  final p0 = seuilDemarrage(t);
  final gain = _moyenne([
    for (final s in sources) _moyenne([for (final e in s.entries) e.value / math.max(5, e.key - p0)])
  ]);
  return gain * math.max(0, pct - p0);
}

/// Enregistre une mesure (moyenne avec la précédente du même palier).
void apprendre(TrainSimple t, String troncon, double pct, double vitesse) {
  final p = palier(pct);
  final p0 = seuilDemarrage(t);
  // Ramène la mesure à la valeur exacte du palier.
  final v = pct > p0 + 1 && p > p0 + 1 ? vitesse * (p - p0) / (pct - p0) : vitesse;
  final m = t.mesures.putIfAbsent(troncon, () => {});
  m[p] = m[p] == null ? v : (m[p]! + v) / 2;
}

/// Échelle HO : mm/s du modèle -> km/h à l'échelle 1:87.
double kmhEchelle(double mmS) => mmS * 87 * 3.6 / 1000;

/// V5.5 : vitesse moyenne apprise par palier de puissance (moyenne des
/// tronçons mesurés), triée par puissance croissante.
List<(int, double)> vitessesMoyennes(TrainSimple t) {
  final somme = <int, List<double>>{};
  for (final m in t.mesures.values) {
    for (final e in m.entries) {
      somme.putIfAbsent(e.key, () => []).add(e.value);
    }
  }
  return [for (final k in (somme.keys.toList()..sort())) (k, _moyenne(somme[k]!))];
}
