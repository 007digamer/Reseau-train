// V4.6 : itinéraires, feux de signalisation, cantons (anti-collision) et
// résultats du test du matériel. Enregistrés dans le plan.
import 'layout.dart' show Emplacement;

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];
Map<String, int> _etats(dynamic v) => {
      for (final e in _m(v).entries)
        if (e.value is num) e.key: (e.value as num).toInt()
    };

class Itineraire {
  final String id;
  String nom;

  /// Aiguillage -> position demandée, dans l'ordre de commande.
  final Map<String, int> positions;
  Itineraire(this.id, this.nom, [Map<String, int>? positions]) : positions = positions ?? {};
  Map<String, dynamic> toJson() => {'id': id, 'nom': nom, 'positions': positions};
  factory Itineraire.fromJson(Map<String, dynamic> j) =>
      Itineraire('${j['id']}', '${j['nom'] ?? j['id']}', _etats(j['positions']));
}

/// Feu à trois couleurs posé le long d'une voie.
class Feu {
  final String id;
  String nom;
  Emplacement pos;
  bool aGauche; // côté de la voie (dans le sens du chemin)
  /// Rouge tant qu'un de ces détecteurs est actif.
  final Set<String> detecteurs;

  /// Rouge tant que ce canton (section) est occupé.
  String? canton;

  /// Rouge si l'aiguillage n'est pas dans cette position.
  final Map<String, int> exige;

  /// Orange (ralentir) si l'aiguillage est dans cette position.
  final Map<String, int> ralentir;

  /// Feu suivant : orange quand il est au rouge.
  String? suivant;

  Feu(this.id, this.nom, this.pos,
      {this.aGauche = true,
      Set<String>? detecteurs,
      this.canton,
      Map<String, int>? exige,
      Map<String, int>? ralentir,
      this.suivant})
      : detecteurs = detecteurs ?? {},
        exige = exige ?? {},
        ralentir = ralentir ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        ...pos.toJson(),
        'a_gauche': aGauche,
        'detecteurs': detecteurs.toList(),
        'canton': canton,
        'exige': exige,
        'ralentir': ralentir,
        'suivant': suivant,
      };
  factory Feu.fromJson(Map<String, dynamic> j) => Feu(
        '${j['id']}',
        '${j['nom'] ?? j['id']}',
        Emplacement.fromJson(j),
        aGauche: j['a_gauche'] != false,
        detecteurs: {for (final d in _l(j['detecteurs'])) '$d'},
        canton: j['canton'] as String?,
        exige: _etats(j['exige']),
        ralentir: _etats(j['ralentir']),
        suivant: j['suivant'] as String?,
      );
}

/// Canton suivant, valable quand les aiguillages sont dans ces positions.
class Suite {
  String section;
  final Map<String, int> si;
  Suite(this.section, [Map<String, int>? si]) : si = si ?? {};
  Map<String, dynamic> toJson() => {'section': section, 'si': si};
  factory Suite.fromJson(Map<String, dynamic> j) => Suite('${j['section']}', _etats(j['si']));
}

/// Canton : une section alimentée, ses détecteurs et ce qui la suit.
class Canton {
  final String section;
  final Set<String> detecteurs;

  /// false : occupé tant qu'un détecteur est actif (détection de courant).
  /// true : un passage (rail de contact) l'occupe jusqu'au passage dans le
  /// canton suivant.
  bool parImpulsion;
  final List<Suite> suites;
  Canton(this.section, {Set<String>? detecteurs, this.parImpulsion = true, List<Suite>? suites})
      : detecteurs = detecteurs ?? {},
        suites = suites ?? [];
  Map<String, dynamic> toJson() => {
        'section': section,
        'detecteurs': detecteurs.toList(),
        'par_impulsion': parImpulsion,
        'suites': [for (final s in suites) s.toJson()],
      };
  factory Canton.fromJson(Map<String, dynamic> j) => Canton(
        '${j['section']}',
        detecteurs: {for (final d in _l(j['detecteurs'])) '$d'},
        parImpulsion: j['par_impulsion'] != false,
        suites: [for (final s in _l(j['suites'])) Suite.fromJson(_m(s))],
      );
}

class Automatismes {
  final List<Itineraire> itineraires;
  final List<Feu> feux;
  final List<Canton> cantons;
  bool antiCollision;

  /// Test du matériel : clé de l'élément -> « ok » ou « ko ».
  final Map<String, String> tests;

  Automatismes(
      {List<Itineraire>? itineraires,
      List<Feu>? feux,
      List<Canton>? cantons,
      this.antiCollision = false,
      Map<String, String>? tests})
      : itineraires = itineraires ?? [],
        feux = feux ?? [],
        cantons = cantons ?? [],
        tests = tests ?? {};

  Feu? feu(String id) {
    for (final f in feux) {
      if (f.id == id) return f;
    }
    return null;
  }

  Canton? canton(String section) {
    for (final c in cantons) {
      if (c.section == section) return c;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'itineraires': [for (final i in itineraires) i.toJson()],
        'feux': [for (final f in feux) f.toJson()],
        'cantons': [for (final c in cantons) c.toJson()],
        'anti_collision': antiCollision,
        'tests': tests,
      };

  factory Automatismes.fromJson(dynamic v) {
    final j = _m(v);
    return Automatismes(
      itineraires: [for (final e in _l(j['itineraires'])) Itineraire.fromJson(_m(e))],
      feux: [for (final e in _l(j['feux'])) Feu.fromJson(_m(e))],
      cantons: [for (final e in _l(j['cantons'])) Canton.fromJson(_m(e))],
      antiCollision: j['anti_collision'] == true,
      tests: {for (final e in _m(j['tests']).entries) e.key: '${e.value}'},
    );
  }
}
