// V2 — Câblage : composants posés (cartes, modules, lampes…) et fils entre
// bornes. Une borne est une broche de composant, un point électrique d'un
// rail posé (bobine d'aiguillage, entrée de plaque, signal de détecteur…) ou
// une borne d'un point d'alimentation (rail gauche « g » / droit « d »).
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
  double x, y; // coin haut-gauche, mm (même repère que le plan)
  final Map<String, dynamic> params;

  ComposantInstance(
      {required this.id,
      required this.type,
      required this.nom,
      this.x = 0,
      this.y = 0,
      Map<String, dynamic>? params})
      : params = params ?? {};

  ComposantDef? get def => definitionComposant(type, params);

  Map<String, dynamic> toJson() =>
      {'id': id, 'type': type, 'nom': nom, 'x': x, 'y': y, 'params': params};

  factory ComposantInstance.fromJson(Map<String, dynamic> j) => ComposantInstance(
        id: '${j['id']}',
        type: (j['type'] as String?) ?? 'perso',
        nom: (j['nom'] as String?) ?? '${j['id']}',
        x: _d(j['x']),
        y: _d(j['y']),
        params: _m(j['params']),
      );
}

/// Couleurs de fils proposées (ARGB).
const List<int> kCouleursFils = [
  0xFFC0392B, // rouge
  0xFF2C3E50, // noir
  0xFF2E86C1, // bleu
  0xFF27AE60, // vert
  0xFFE67E22, // orange
  0xFF8E44AD, // violet
  0xFFF1C40F, // jaune
  0xFF7F8C8D, // gris
];

class Fil {
  final String id; // W1…
  final Borne a;
  final Borne b;
  int couleur; // ARGB
  Fil(this.id, this.a, this.b, {this.couleur = 0xFF2E86C1});

  bool touche(Borne x) => a == x || b == x;

  Map<String, dynamic> toJson() =>
      {'id': id, 'a': a.toJson(), 'b': b.toJson(), 'couleur': couleur};

  static Fil? fromJson(Map<String, dynamic> j) {
    final a = Borne.fromJson(j['a']), b = Borne.fromJson(j['b']);
    if (a == null || b == null) return null;
    final c = j['couleur'];
    return Fil('${j['id']}', a, b, couleur: c is num ? c.toInt() : 0xFF2E86C1);
  }
}

class Cablage {
  final List<ComposantInstance> composants;
  final List<Fil> fils;
  Cablage({List<ComposantInstance>? composants, List<Fil>? fils})
      : composants = composants ?? [],
        fils = fils ?? [];

  bool get vide => composants.isEmpty && fils.isEmpty;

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
      };

  factory Cablage.fromJson(dynamic v) {
    final j = _m(v);
    return Cablage(
      composants: _l(j['composants']).map((e) => ComposantInstance.fromJson(_m(e))).toList(),
      fils: [
        for (final e in _l(j['fils']))
          if (Fil.fromJson(_m(e)) case final f?) f
      ],
    );
  }
}
