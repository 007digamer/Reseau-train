// Éléments des extensions posés sur un plan. Ils sont gardés dans
// « Layout.addons » sous forme JSON brute : ce que cette application ne connaît
// pas (extension absente, champ d'une version plus récente) est conservé.
//
// { "<addon>": { "version": "1.0.0",
//                "elements": [ {"id": "E1", "type": "…", "x": 0, "y": 0, "cap": 0} ] } }
import 'dart:math' as math;
import 'dart:ui';

import 'api.dart';
import 'registre.dart';

/// Vue sur l'entrée JSON d'un élément : les écritures modifient le plan.
class ElementPose {
  ElementPose(this.addon, this.j, this.type);
  final String addon;
  final Map<String, dynamic> j;
  final TypeElement type;

  String get id => '${j['id']}';

  /// Identifiant unique sur le plan.
  String get cle => '$addon/$id';

  double get x => _d(j['x']);
  double get y => _d(j['y']);
  double get cap => _d(j['cap']);
  Offset get position => Offset(x, y);

  void placer(Offset p, [double? nouveauCap]) {
    j['x'] = p.dx;
    j['y'] = p.dy;
    if (nouveauCap != null) j['cap'] = nouveauCap % 360;
  }

  static double _d(Object? v) => v is num ? v.toDouble() : 0;
}

Offset _tourner(Offset o, double deg) {
  final a = deg * math.pi / 180;
  final c = math.cos(a), s = math.sin(a);
  return Offset(o.dx * c - o.dy * s, o.dx * s + o.dy * c);
}

List<dynamic> _liste(Object? entree) {
  final l = entree is Map ? entree['elements'] : null;
  return l is List ? l : const [];
}

/// Éléments dont l'extension et le type sont disponibles, dans l'ordre de dessin.
List<ElementPose> elementsPoses(Map<String, dynamic> addons) {
  final res = <ElementPose>[];
  for (final e in addons.entries) {
    for (final j in _liste(e.value)) {
      if (j is! Map<String, dynamic>) continue;
      final t = Registre.type(e.key, '${j['type']}');
      if (t != null) res.add(ElementPose(e.key, j, t));
    }
  }
  return res;
}

/// Nombre d'éléments présents dans le plan mais non affichables ici.
int elementsMasques(Map<String, dynamic> addons) {
  var total = 0;
  for (final e in addons.values) {
    total += _liste(e).length;
  }
  return total - elementsPoses(addons).length;
}

ElementPose? elementParCle(Map<String, dynamic> addons, String? cle) {
  if (cle == null) return null;
  for (final e in elementsPoses(addons)) {
    if (e.cle == cle) return e;
  }
  return null;
}

/// Ajoute un élément et renvoie sa vue.
ElementPose ajouterElement(Map<String, dynamic> addons, Addon a, TypeElement t, Offset p, {double cap = 0}) {
  final entree = addons.putIfAbsent(a.id, () => <String, dynamic>{}) as Map<String, dynamic>;
  entree['version'] = a.version;
  final liste = entree.putIfAbsent('elements', () => <dynamic>[]) as List;
  final pris = {for (final j in liste) if (j is Map) '${j['id']}'};
  var n = 1;
  while (pris.contains('E$n')) {
    n++;
  }
  final j = <String, dynamic>{'id': 'E$n', 'type': t.id, 'x': p.dx, 'y': p.dy, 'cap': cap % 360};
  liste.add(j);
  return ElementPose(a.id, j, t);
}

void supprimerElement(Map<String, dynamic> addons, ElementPose e) {
  final entree = addons[e.addon];
  final liste = _liste(entree);
  liste.removeWhere((j) => j is Map && '${j['id']}' == e.id);
  if (liste.isEmpty) addons.remove(e.addon);
}

/// Élément le plus haut sous le point [monde] (tolérance en mm).
ElementPose? elementSousPoint(Map<String, dynamic> addons, Offset monde, double tol) {
  for (final e in elementsPoses(addons).reversed) {
    final l = _tourner(monde - e.position, -e.cap);
    if (l.dx.abs() <= e.type.longueur / 2 + tol && l.dy.abs() <= e.type.largeur / 2 + tol) return e;
  }
  return null;
}

/// Extrémités de [e] dans le repère du plan : (point, direction sortante).
List<(Offset, double)> extremitesMonde(ElementPose e) => [
      for (final x in e.type.extremites) (e.position + _tourner(Offset(x.x, x.y), e.cap), (x.cap + e.cap) % 360),
    ];

/// Position et cap qui raccordent [e] à l'extrémité de [autre] la plus proche,
/// à moins de [seuil] mm ; null si aucune n'est assez près.
(Offset, double)? accroche(ElementPose e, Iterable<ElementPose> autres, double seuil) {
  (Offset, double)? res;
  var meilleur = seuil;
  final miennes = extremitesMonde(e);
  for (final a in autres) {
    if (a.cle == e.cle || a.addon != e.addon) continue;
    for (final (p, capSortant) in extremitesMonde(a)) {
      for (var i = 0; i < miennes.length; i++) {
        final d = (miennes[i].$1 - p).distance;
        if (d >= meilleur) continue;
        final local = e.type.extremites[i];
        final cap = (capSortant + 180 - local.cap) % 360;
        meilleur = d;
        res = (p - _tourner(Offset(local.x, local.y), cap), cap);
      }
    }
  }
  return res;
}

/// Première extrémité de [e] sans voisin raccordé, pour enchaîner les éléments.
(Offset, double)? extremiteLibre(ElementPose e, Iterable<ElementPose> autres) {
  final occupees = [
    for (final a in autres)
      if (a.cle != e.cle) ...extremitesMonde(a).map((x) => x.$1)
  ];
  for (final x in extremitesMonde(e).reversed) {
    if (occupees.every((p) => (p - x.$1).distance > 1)) return x;
  }
  return null;
}
