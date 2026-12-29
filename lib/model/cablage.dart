// V2 — Câblage : composants posés (cartes, modules, lampes…) et fils entre
// bornes. Une borne est une broche de composant, un point électrique d'un
// rail posé (bobine d'aiguillage, entrée de plaque, signal de détecteur…) ou
// une borne d'un point d'alimentation (rail gauche « g » / droit « d »).
import 'dart:ui' show Offset, Rect;

import 'composants.dart';

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

enum GenreBorne { composant, rail, alimentation }

class Borne {
  final GenreBorne genre;
  final String element; // id du composant, du rail ou de l'alimentation
  final String broche; // id de broche, de point électrique, ou g / d

  const Borne.composant(this.element, this.broche) : genre = GenreBorne.composant;
  const Borne.rail(this.element, this.broche) : genre = GenreBorne.rail;
  const Borne.alimentation(this.element, this.broche) : genre = GenreBorne.alimentation;

  /// Clé unique : « K1:D22 », « R5#m0 », « A1@g ».
  String get cle => switch (genre) {
        GenreBorne.composant => '$element:$broche',
        GenreBorne.rail => '$element#$broche',
        GenreBorne.alimentation => '$element@$broche',
      };

  @override
  bool operator ==(Object o) => o is Borne && o.cle == cle;
  @override
  int get hashCode => cle.hashCode;
  @override
  String toString() => cle;

  Map<String, dynamic> toJson() => switch (genre) {
        GenreBorne.composant => {'composant': element, 'broche': broche},
        GenreBorne.rail => {'rail': element, 'point': broche},
        GenreBorne.alimentation => {'alimentation': element, 'borne': broche},
      };

  static Borne? fromJson(dynamic v) {
    final j = _m(v);
    if (j['composant'] is String && j['broche'] != null) {
      return Borne.composant(j['composant'] as String, '${j['broche']}');
    }
    if (j['rail'] is String && j['point'] != null) {
      return Borne.rail(j['rail'] as String, '${j['point']}');
    }
    if (j['alimentation'] is String && j['borne'] != null) {
      return Borne.alimentation(j['alimentation'] as String, '${j['borne']}');
    }
    return null;
  }
}

class ComposantInstance {
  final String id; // K1, K2…
  final String type; // arduino_mega, l298n, … ou perso
  String nom;
  double x, y; // coin haut-gauche (non tourné), mm, repère du plan
  int rotation; // 0, 90, 180, 270 : autour du centre, sens horaire
  final Map<String, dynamic> params;

  ComposantInstance(
      {required this.id,
      required this.type,
      required this.nom,
      this.x = 0,
      this.y = 0,
      this.rotation = 0,
      Map<String, dynamic>? params})
      : params = params ?? {};

  ComposantDef? get def => definitionComposant(type, params);

  Offset get _demi {
    final d = def;
    return d == null ? Offset.zero : Offset(d.largeur / 2, d.hauteur / 2);
  }

  Offset get centre => Offset(x, y) + _demi;

  /// Point local (origine en haut à gauche, non tourné) → repère du plan.
  Offset versMonde(Offset local) => centre + tournerQuart(local - _demi, rotation);

  Offset versLocal(Offset monde) => tournerQuart(monde - centre, 360 - rotation) + _demi;

  /// Rectangle occupé (rotation comprise).
  Rect get emprise {
    final d = _demi;
    final h = rotation % 180 == 0 ? d : Offset(d.dy, d.dx);
    return Rect.fromCenter(center: centre, width: h.dx * 2, height: h.dy * 2);
  }

  Offset? positionBroche(String broche) {
    final p = def?.positionBroche(broche);
    return p == null ? null : versMonde(Offset(p.$1, p.$2));
  }

  /// Direction (unitaire) dans laquelle un fil quitte la broche.
  Offset? directionBroche(String broche) {
    final b = def?.broche(broche);
    return b == null ? null : tournerQuart(Offset(b.droite ? 1 : -1, 0), rotation);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'nom': nom,
        'x': x,
        'y': y,
        if (rotation != 0) 'rotation': rotation,
        'params': params
      };

  factory ComposantInstance.fromJson(Map<String, dynamic> j) => ComposantInstance(
        id: '${j['id']}',
        type: (j['type'] as String?) ?? 'perso',
        nom: (j['nom'] as String?) ?? '${j['id']}',
        x: _d(j['x']),
        y: _d(j['y']),
        rotation: ((_d(j['rotation']) / 90).round() * 90) % 360,
        params: _m(j['params']),
      );
}

/// Couleurs de fils proposées (ARGB).
const List<int> kCouleursFils = [
  ...kCouleursFilsBase,
  0xFF6E4B2E, // marron
  0xFFFFFFFF, // blanc
  0xFFBDC3C7, // gris clair
  0xFF1ABC9C, // turquoise
  0xFF5DADE2, // bleu clair
  0xFF1B4F72, // bleu marine
  0xFF82E0AA, // vert clair
  0xFF145A32, // vert foncé
  0xFFF8C471, // sable
  0xFFFF5733, // rouge orangé
  0xFF7B241C, // bordeaux
  0xFFC39BD3, // lilas
  0xFFF06292, // rose clair
  0xFF424949, // anthracite
  0xFFD4AC0D, // moutarde
  kCouleurFilAc, // rose : 16 V alternatif (toujours en dernier)
];

/// Huit couleurs de base : distribuées tour à tour aux nouveaux fils.
const List<int> kCouleursFilsBase = [
  0xFFC0392B, // rouge
  0xFF2C3E50, // noir
  0xFF2E86C1, // bleu
  0xFF27AE60, // vert
  0xFFE67E22, // orange
  0xFF8E44AD, // violet
  0xFFF1C40F, // jaune
  0xFF7F8C8D, // gris
];

/// Couleur par défaut des fils reliés à la source 16 V alternatif.
const int kCouleurFilAc = 0xFFD81B60;

class Fil {
  final String id; // W1…
  final Borne a;
  final Borne b;
  int couleur; // ARGB
  /// Coudes posés à la main (de a vers b), mm. Vide : tracé automatique.
  List<Offset> points;

  /// V4.6 : coché dans l'assistant de montage.
  bool monte;
  Fil(this.id, this.a, this.b, {this.couleur = 0xFF2E86C1, List<Offset>? points, this.monte = false})
      : points = points ?? [];

  bool touche(Borne x) => a == x || b == x;

  Map<String, dynamic> toJson() => {
        'id': id,
        'a': a.toJson(),
        'b': b.toJson(),
        'couleur': couleur,
        if (monte) 'monte': true,
        if (points.isNotEmpty) 'points': [for (final p in points) [p.dx, p.dy]],
      };

  static Fil? fromJson(Map<String, dynamic> j) {
    final a = Borne.fromJson(j['a']), b = Borne.fromJson(j['b']);
    if (a == null || b == null) return null;
    final c = j['couleur'];
    return Fil('${j['id']}', a, b, monte: j['monte'] == true, couleur: c is num ? c.toInt() : 0xFF2E86C1, points: [
      for (final p in _l(j['points']))
        if (p is List && p.length >= 2) Offset(_d(p[0]), _d(p[1]))
    ]);
  }
}

/// V5.9 : zone rectangulaire du câblage (« village », « montagne »…). Un
/// composant appartient à la zone qui contient son centre ; une carte
/// n'alimente (câblage automatique) que les composants de sa propre zone.
class ZoneCablage {
  final String id; // Z1, Z2…
  String nom;
  double x, y, largeur, hauteur; // mm, repère du plan de câblage
  int couleur; // ARGB

  /// Sections (cantons) du plan desservies par cette zone : leurs aiguillages,
  /// détecteurs, feux et passages sont câblés sur les cartes de la zone.
  final Set<String> sections;

  /// V6.7 : créée par « Ranger » (recréée au rangement suivant tant qu'on ne
  /// l'a ni modifiée ni déplacée).
  bool auto;
  ZoneCablage(this.id, this.nom, this.x, this.y, this.largeur, this.hauteur,
      {this.couleur = 0xFF2E86C1, Set<String>? sections, this.auto = false})
      : sections = sections ?? {};

  Rect get rect => Rect.fromLTWH(x, y, largeur, hauteur);
  bool contient(Offset p) => rect.contains(p);

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'x': x,
        'y': y,
        'largeur': largeur,
        'hauteur': hauteur,
        'couleur': couleur,
        if (sections.isNotEmpty) 'sections': sections.toList()..sort(),
        if (auto) 'auto': true,
      };
  factory ZoneCablage.fromJson(Map<String, dynamic> j) => ZoneCablage(
        '${j['id']}',
        '${j['nom'] ?? j['id']}',
        _d(j['x']),
        _d(j['y']),
        _d(j['largeur'], 200),
        _d(j['hauteur'], 150),
        couleur: j['couleur'] is num ? (j['couleur'] as num).toInt() : 0xFF2E86C1,
        sections: {for (final e in _l(j['sections'])) '$e'},
        auto: j['auto'] == true,
      );
}

class Cablage {
  final List<ComposantInstance> composants;
  final List<Fil> fils;

  /// V5.9 : zones rectangulaires.
  final List<ZoneCablage> zones;
  Cablage({List<ComposantInstance>? composants, List<Fil>? fils, List<ZoneCablage>? zones})
      : composants = composants ?? [],
        fils = fils ?? [],
        zones = zones ?? [];

  bool get vide => composants.isEmpty && fils.isEmpty;

  /// Zone qui contient le centre de [k] (la plus petite si elles se recouvrent).
  ZoneCablage? zoneDe(ComposantInstance k) {
    ZoneCablage? res;
    for (final z in zones) {
      if (!z.contient(k.centre)) continue;
      if (res == null || z.largeur * z.hauteur < res.largeur * res.hauteur) res = z;
    }
    return res;
  }

  ComposantInstance? composant(String id) {
    for (final c in composants) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Fil> filsDe(Borne b) => fils.where((f) => f.touche(b)).toList();

  /// Supprime les fils dont une borne référence un élément disparu.
  void nettoyer(bool Function(Borne) existe) =>
      fils.removeWhere((f) => !existe(f.a) || !existe(f.b));

  Map<String, dynamic> toJson() => {
        'composants': composants.map((c) => c.toJson()).toList(),
        'fils': fils.map((f) => f.toJson()).toList(),
        if (zones.isNotEmpty) 'zones': zones.map((z) => z.toJson()).toList(),
      };

  factory Cablage.fromJson(dynamic v) {
    final j = _m(v);
    return Cablage(
      composants: _l(j['composants']).map((e) => ComposantInstance.fromJson(_m(e))).toList(),
      fils: [
        for (final e in _l(j['fils']))
          if (Fil.fromJson(_m(e)) case final f?) f
      ],
      zones: [for (final e in _l(j['zones'])) ZoneCablage.fromJson(_m(e))],
    );
  }
}

/// Rotation exacte d'un vecteur par quarts de tour (sens horaire à l'écran).
Offset tournerQuart(Offset v, int degres) => switch (degres % 360) {
      90 => Offset(-v.dy, v.dx),
      180 => Offset(-v.dx, -v.dy),
      270 => Offset(v.dy, -v.dx),
      _ => v,
    };
