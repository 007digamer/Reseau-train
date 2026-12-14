// Géométrie de base. Conventions (identiques partout) :
// - unités : millimètres et degrés ;
// - repère : x vers la droite, y vers le BAS (comme l'écran) ;
// - cap : angle en degrés, 0 = +x, positif = sens horaire à l'écran.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

const double kDegToRad = math.pi / 180.0;

/// Écartement HO (entre faces internes des rails), mm.
const double kEcartement = 16.5;

/// Largeur dessinée du ballast / des traverses, mm.
const double kLargeurBallast = 30.0;

/// V5.3 : voie étroite HOe (écartement et ballast), mm.
const double kEcartementHoe = 9.0;
const double kLargeurBallastHoe = 18.0;

double normDeg(double a) {
  var r = a % 360.0;
  if (r < 0) r += 360.0;
  return r;
}

/// Différence signée a - b ramenée dans ]-180, 180].
double diffDeg(double a, double b) {
  var d = normDeg(a - b);
  if (d > 180.0) d -= 360.0;
  return d;
}

Offset rotateOffset(Offset p, double deg) {
  final c = math.cos(deg * kDegToRad), s = math.sin(deg * kDegToRad);
  return Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
}

class Pose {
  final double x;
  final double y;
  final double cap;
  const Pose(this.x, this.y, this.cap);

  Offset get offset => Offset(x, y);

  /// Cette pose est exprimée dans le repère [frame] : renvoie la pose monde.
  Pose toWorld(Pose frame) {
    final p = rotateOffset(Offset(x, y), frame.cap);
    return Pose(frame.x + p.dx, frame.y + p.dy, normDeg(cap + frame.cap));
  }

  static Offset worldToLocal(Offset w, Pose frame) =>
      rotateOffset(Offset(w.dx - frame.x, w.dy - frame.y), -frame.cap);

  /// Normale gauche (par rapport au sens du cap).
  Offset get normaleGauche {
    final th = cap * kDegToRad;
    return Offset(math.sin(th), -math.cos(th));
  }
}

enum PathKind { droit, courbe }

/// Un chemin de roulement élémentaire (droit ou arc de cercle).
class TrackPath {
  final Pose start; // cap = sens de parcours
  final PathKind kind;
  final double longueur; // droit
  final double rayon; // courbe
  final double angle; // courbe, degrés > 0
  final bool gauche; // courbe vers la gauche du sens de parcours

  const TrackPath.droit(this.start, this.longueur)
      : kind = PathKind.droit,
        rayon = 0,
        angle = 0,
        gauche = false;

  const TrackPath.courbe(this.start, this.rayon, this.angle, this.gauche)
      : kind = PathKind.courbe,
        longueur = 0;

  double get length =>
      kind == PathKind.droit ? longueur : rayon * angle * kDegToRad;

  static Offset _nL(double th) => Offset(math.sin(th), -math.cos(th));

  Offset get _centre {
    final n = _nL(start.cap * kDegToRad);
    return gauche
        ? Offset(start.x + rayon * n.dx, start.y + rayon * n.dy)
        : Offset(start.x - rayon * n.dx, start.y - rayon * n.dy);
  }

  Pose poseAt(double t) {
    final th0 = start.cap * kDegToRad;
    if (kind == PathKind.droit) {
      return Pose(start.x + t * math.cos(th0), start.y + t * math.sin(th0),
          start.cap);
    }
    final c = _centre;
    if (gauche) {
      final th = th0 - t / rayon;
      final n = _nL(th);
      return Pose(
          c.dx - rayon * n.dx, c.dy - rayon * n.dy, normDeg(th / kDegToRad));
    } else {
      final th = th0 + t / rayon;
      final n = _nL(th);
      return Pose(
          c.dx + rayon * n.dx, c.dy + rayon * n.dy, normDeg(th / kDegToRad));
    }
  }

  Pose get end => poseAt(length);

  List<Pose> samplePoses(double a, double b, {double pas = 4.0}) {
    final n = kind == PathKind.droit
        ? 1
        : math.max(1, ((b - a).abs() / pas).ceil());
    return List<Pose>.generate(n + 1, (i) => poseAt(a + (b - a) * i / n));
  }

  /// Point du chemin le plus proche de [p] : (distance, abscisse t).
  (double, double) nearest(Offset p) {
    final len = length;
    if (kind == PathKind.droit) {
      final th = start.cap * kDegToRad;
      final dx = math.cos(th), dy = math.sin(th);
      var u = (p.dx - start.x) * dx + (p.dy - start.y) * dy;
      if (u < 0) u = 0;
      if (u > len) u = len;
      final q = Offset(start.x + u * dx, start.y + u * dy);
      return ((p - q).distance, u);
    }
    final c = _centre;
    final v = p - c;
    final phi = math.atan2(v.dy, v.dx);
    final s0 = start.offset - c;
    final phi0 = math.atan2(s0.dy, s0.dx);
    var delta = gauche ? phi0 - phi : phi - phi0;
    delta = delta % (2 * math.pi);
    if (delta < 0) delta += 2 * math.pi;
    if (delta <= angle * kDegToRad) {
      return ((v.distance - rayon).abs(), delta * rayon);
    }
    final dStart = (p - start.offset).distance;
    final dEnd = (p - end.offset).distance;
    return dStart <= dEnd ? (dStart, 0.0) : (dEnd, len);
  }
}

Rect etendreRect(Rect? r, Offset p) {
  final pt = Rect.fromLTWH(p.dx, p.dy, 0, 0);
  return r == null ? pt : r.expandToInclude(pt);
}
