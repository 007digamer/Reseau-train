// V6 : retrouver le rayon et l'angle d'une courbe à partir de mesures sur la
// pièce réelle. Fonctions pures (testées sans interface). Unités : mm, degrés.
import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../model/geometry.dart';

/// Ligne de la voie sur laquelle la mesure est faite.
enum Repere { milieu, interieurRailExterieur, interieurRailInterieur, exterieurRailExterieur }

const Map<Repere, String> kLibellesRepere = {
  Repere.milieu: 'milieu de la voie',
  Repere.interieurRailExterieur: 'rail extérieur, face intérieure',
  Repere.interieurRailInterieur: 'rail intérieur, face intérieure',
  Repere.exterieurRailExterieur: 'rail extérieur, face extérieure',
};

/// Largeur approximative du champignon d'un rail HO, mm.
const double kLargeurRail = 1.0;

/// Écart radial du repère par rapport au milieu de la voie (+ vers l'extérieur).
double decalageRepere(Repere r, double voie) => switch (r) {
      Repere.milieu => 0,
      Repere.interieurRailExterieur => voie / 2,
      Repere.interieurRailInterieur => -voie / 2,
      Repere.exterieurRailExterieur => voie / 2 + kLargeurRail,
    };

typedef Courbe = ({double rayon, double angle});

/// Courbe (rayon au milieu de la voie) d'après la corde (bout à bout) et la
/// flèche (écart maximal entre la corde et l'arc). Null si incohérent.
Courbe? courbeDepuisCorde(double corde, double fleche, {double decalage = 0}) {
  if (corde <= 0 || fleche <= 0 || fleche > corde / 2) return null;
  final mesure = corde * corde / (8 * fleche) + fleche / 2;
  final angle = 2 * math.asin((corde / (2 * mesure)).clamp(-1.0, 1.0)) / kDegToRad;
  final rayon = mesure - decalage;
  if (rayon <= 0) return null;
  return (rayon: rayon, angle: angle);
}

/// Courbe d'après le nombre de pièces d'un cercle complet et son diamètre.
Courbe? courbeDepuisCercle(int pieces, double diametre, {double decalage = 0}) {
  if (pieces < 2 || diametre <= 0) return null;
  final rayon = diametre / 2 - decalage;
  if (rayon <= 0) return null;
  return (rayon: rayon, angle: 360 / pieces);
}

/// Courbe passant par trois points : [a] et [c] aux bouts, [b] entre les deux.
/// Null si les points sont (presque) alignés.
Courbe? courbeDepuisPoints(Offset a, Offset b, Offset c, {double decalage = 0}) {
  final d = 2 * (a.dx * (b.dy - c.dy) + b.dx * (c.dy - a.dy) + c.dx * (a.dy - b.dy));
  if (d.abs() < 1e-6) return null;
  final a2 = a.distanceSquared, b2 = b.distanceSquared, c2 = c.distanceSquared;
  final centre = Offset(
    (a2 * (b.dy - c.dy) + b2 * (c.dy - a.dy) + c2 * (a.dy - b.dy)) / d,
    (a2 * (c.dx - b.dx) + b2 * (a.dx - c.dx) + c2 * (b.dx - a.dx)) / d,
  );
  final mesure = (a - centre).distance;
  if (mesure > 5000) return null;
  double cap(Offset p) => math.atan2(p.dy - centre.dy, p.dx - centre.dx) / kDegToRad;
  final ac = normDeg(cap(c) - cap(a));
  final ab = normDeg(cap(b) - cap(a));
  final angle = ab <= ac ? ac : 360 - ac;
  final rayon = mesure - decalage;
  if (rayon <= 0 || angle <= 0) return null;
  return (rayon: rayon, angle: angle);
}

/// Angle courant (360 / n) le plus proche, ou null s'il n'y en a pas d'assez près.
double? angleStandard(double angle) {
  var mieux = 45.0;
  for (final n in const [8, 9, 10, 12, 16, 18, 24, 32, 36, 48, 72]) {
    final a = 360 / n;
    if ((a - angle).abs() < (mieux - angle).abs()) mieux = a;
  }
  return (mieux - angle).abs() <= math.max(1.0, mieux * 0.08) ? mieux : null;
}

/// Nombre affiché sans « .0 » inutile.
String nombre(double v, [int decimales = 2]) {
  final a = arrondi(v, decimales);
  return a == a.roundToDouble() ? '${a.round()}' : '$a';
}

double cordeDe(double rayon, double angle) => 2 * rayon * math.sin(angle * kDegToRad / 2);
double flecheDe(double rayon, double angle) => rayon * (1 - math.cos(angle * kDegToRad / 2));

double arrondi(double v, int decimales) {
  final f = math.pow(10, decimales);
  return (v * f).round() / f;
}
