// Forme de la table : des rectangles (mm), modèles de départ et contrôles.
import 'dart:ui';

import '../model/layout.dart';

const double kPasTable = 10; // grille de déplacement, mm
const double kTableMin = 50, kTableMax = 20000;

List<RectSupport> tableParDefaut() => Layout.nouveau('', '').support;

final Map<String, List<RectSupport> Function()> kModelesTable = {
  'En C (par défaut)': tableParDefaut,
  'Un rectangle': () => [RectSupport(0, 0, 2400, 1200)],
  'En L': () => [RectSupport(0, 0, 2400, 600), RectSupport(0, 600, 600, 1200)],
};

List<RectSupport> copierTable(Iterable<RectSupport> t) =>
    [for (final r in t) RectSupport(r.x, r.y, r.largeur, r.hauteur)];

bool memeTable(List<RectSupport> a, List<RectSupport> b) =>
    a.length == b.length &&
    [for (var i = 0; i < a.length; i++) i].every((i) =>
        a[i].x == b[i].x && a[i].y == b[i].y && a[i].largeur == b[i].largeur && a[i].hauteur == b[i].hauteur);

double aimanterTable(double v) => (v / kPasTable).round() * kPasTable;

Rect rectTable(RectSupport r) => Rect.fromLTWH(r.x, r.y, r.largeur, r.hauteur);

Rect? empriseTable(List<RectSupport> t) =>
    t.isEmpty ? null : t.map(rectTable).reduce((a, b) => a.expandToInclude(b));

/// Message d'erreur, ou null si la table est utilisable.
String? erreurTable(List<RectSupport> t) {
  if (t.isEmpty) return 'Ajoutez au moins un rectangle.';
  for (var i = 0; i < t.length; i++) {
    final r = t[i];
    if ([r.largeur, r.hauteur].any((v) => !(v >= kTableMin && v <= kTableMax))) {
      return 'Rectangle ${i + 1} : largeur et longueur entre ${kTableMin.round()} et ${kTableMax.round()} mm.';
    }
    if ([r.x, r.y].any((v) => !(v.abs() <= 50000))) return 'Rectangle ${i + 1} : position hors limites.';
  }
  return null;
}
