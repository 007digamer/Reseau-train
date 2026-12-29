// V4.6 : itinéraires, feux de signalisation, cantons (anti-collision) et
// résultats du test du matériel. Enregistrés dans le plan.
import 'conduite.dart';
import 'horaires.dart';
import 'layout.dart' show Emplacement;

export 'conduite.dart';
export 'horaires.dart';

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];
Map<String, int> _etats(dynamic v) => {
      for (final e in _m(v).entries)
        if (e.value is num) e.key: (e.value as num).toInt()
    };

/// V5.9 : comment l'itinéraire se répète.
enum ModeItineraire { uneFois, boucle, allerRetour }

/// V5.9 : critère du chemin entre deux gares.
enum ChoixChemin { plusCourt, moinsAiguillages }

/// V5.9 : quand l'itinéraire démarre.
enum DepartItineraire { maintenant, heure, detecteur }

double? _dn(dynamic v) => v is num ? v.toDouble() : null;
double _dd(dynamic v, double def) => v is num ? v.toDouble() : def;

/// V5.9 : une étape d'un itinéraire de gare à gare.
class EtapeItineraire {
  String gare; // identifiant de la gare

  /// Faux : simple point de passage (le train ne s'arrête pas).
  bool arret;

  /// Attente à cette gare (s) ; null : celle de l'itinéraire.
  double? attente;

  /// Vitesse (% de croisière) du tronçon qui mène à cette étape ; null : celle de l'itinéraire.
  double? vitesse;
  EtapeItineraire(this.gare, {this.arret = true, this.attente, this.vitesse});
  Map<String, dynamic> toJson() => {
        'gare': gare,
        if (!arret) 'arret': false,
        if (attente != null) 'attente': attente,
        if (vitesse != null) 'vitesse': vitesse,
      };
  factory EtapeItineraire.fromJson(Map<String, dynamic> j) => EtapeItineraire('${j['gare']}',
      arret: j['arret'] != false, attente: _dn(j['attente']), vitesse: _dn(j['vitesse']));
}

/// Itinéraire. Ancien format (V4.6) : [positions] d'aiguillages à commander.
/// V5.9 : de gare à gare ([etapes], au moins deux) ; les aiguillages sont
/// réglés automatiquement le long du chemin trouvé.
class Itineraire {
  final String id;
  String nom;

  /// Aiguillage -> position demandée, dans l'ordre de commande (ancien format).
  final Map<String, int> positions;

  /// V5.9 : gares à desservir, dans l'ordre.
  final List<EtapeItineraire> etapes;

  /// V5.9 : train affecté ; null : choisi au lancement.
  String? train;
  ModeItineraire mode;

  /// V5.9 : attente (s) et vitesse (% de croisière) par défaut ; null : réglages du mode auto.
  double? attente, vitesse;
  ChoixChemin chemin;

  /// V5.9 : sections (cantons) à ne jamais emprunter.
  final Set<String> eviter;

  /// V5.9 : chercher un autre chemin quand le chemin prévu est occupé (sinon : attendre).
  bool reroutage;
  DepartItineraire depart;

  /// V5.9 : minute du jour du départ (départ « heure », horloge du réseau).
  int heure;

  /// V5.9 : détecteur dont l'activation lance l'itinéraire (départ « détecteur »).
  String? detecteur;

  Itineraire(this.id, this.nom,
      [Map<String, int>? positions,
      List<EtapeItineraire>? etapes,
      this.train,
      this.mode = ModeItineraire.uneFois,
      this.attente,
      this.vitesse,
      this.chemin = ChoixChemin.plusCourt,
      Set<String>? eviter,
      this.reroutage = true,
      this.depart = DepartItineraire.maintenant,
      this.heure = 480,
      this.detecteur])
      : positions = positions ?? {},
        etapes = etapes ?? [],
        eviter = eviter ?? {};

  /// Itinéraire de gare à gare (V5.9) ; sinon ancien itinéraire d'aiguillages.
  bool get gareAGare => etapes.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'positions': positions,
        if (gareAGare) ...{
          'etapes': [for (final e in etapes) e.toJson()],
          if (train != null) 'train': train,
          'mode': mode.name,
          if (attente != null) 'attente': attente,
          if (vitesse != null) 'vitesse': vitesse,
          'chemin': chemin.name,
          if (eviter.isNotEmpty) 'eviter': eviter.toList()..sort(),
          'reroutage': reroutage,
          'depart': depart.name,
          'heure': heure,
          if (detecteur != null) 'detecteur': detecteur,
        },
      };

  factory Itineraire.fromJson(Map<String, dynamic> j) => Itineraire(
      '${j['id']}',
      '${j['nom'] ?? j['id']}',
      _etats(j['positions']),
      [for (final e in _l(j['etapes'])) if (e is Map) EtapeItineraire.fromJson(_m(e))],
      j['train'] as String?,
      ModeItineraire.values.where((x) => x.name == j['mode']).firstOrNull ?? ModeItineraire.uneFois,
      _dn(j['attente']),
      _dn(j['vitesse']),
      ChoixChemin.values.where((x) => x.name == j['chemin']).firstOrNull ?? ChoixChemin.plusCourt,
      {for (final e in _l(j['eviter'])) '$e'},
      j['reroutage'] != false,
      DepartItineraire.values.where((x) => x.name == j['depart']).firstOrNull ?? DepartItineraire.maintenant,
      _dd(j['heure'], 480).round(),
      j['detecteur'] as String?);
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

/// V4.6 : point d'intérêt posé sur une voie (arrêt possible d'un train).
/// Un seul train par section : l'arrêter = arrêter la section.
class Gare {
  final String id;
  String nom;
  Emplacement pos;

  /// Détecteur (rail ou point) dont l'activation arrête la section ; null : arrêt à la main.
  String? detecteur;
  Gare(this.id, this.nom, this.pos, {this.detecteur});
  Map<String, dynamic> toJson() => {'id': id, 'nom': nom, ...pos.toJson(), 'detecteur': detecteur};
  factory Gare.fromJson(Map<String, dynamic> j) =>
      Gare('${j['id']}', '${j['nom'] ?? j['id']}', Emplacement.fromJson(j), detecteur: j['detecteur'] as String?);
}

/// V4.6 : détecteur posé n'importe où sur une voie ; câblé comme un bouton
/// poussoir (une borne sur une E/S, l'autre à la masse).
class PointDetecteur {
  final String id;
  String nom;
  Emplacement pos;
  /// V5.1 : capteur Hall analogique KY-035 au lieu d'un contact (ILS).
  bool hall;
  PointDetecteur(this.id, this.nom, this.pos, {this.hall = false});
  Map<String, dynamic> toJson() => {'id': id, 'nom': nom, ...pos.toJson(), if (hall) 'capteur': 'ky035'};
  factory PointDetecteur.fromJson(Map<String, dynamic> j) =>
      PointDetecteur('${j['id']}', '${j['nom'] ?? j['id']}', Emplacement.fromJson(j), hall: j['capteur'] == 'ky035');
}

/// V5.4 : passage à niveau posé sur une voie. Un détecteur d'un côté le ferme,
/// un détecteur de l'autre côté le rouvre après [delai] secondes.
class PassageNiveau {
  final String id;
  String nom;
  Emplacement pos;
  final Set<String> coteA, coteB;
  int angleOuvert, angleFerme; // servos, degrés
  int delai; // s après le détecteur de sortie
  int delaiMax; // s : réouverture de secours (0 = jamais)
  PassageNiveau(this.id, this.nom, this.pos,
      {Set<String>? coteA,
      Set<String>? coteB,
      this.angleOuvert = 90,
      this.angleFerme = 0,
      this.delai = 3,
      this.delaiMax = 60})
      : coteA = coteA ?? {},
        coteB = coteB ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        ...pos.toJson(),
        'cote_a': coteA.toList(),
        'cote_b': coteB.toList(),
        'angle_ouvert': angleOuvert,
        'angle_ferme': angleFerme,
        'delai': delai,
        'delai_max': delaiMax,
      };
  factory PassageNiveau.fromJson(Map<String, dynamic> j) {
    int n(String k, int d) => j[k] is num ? (j[k] as num).toInt() : d;
    return PassageNiveau(
      '${j['id']}',
      '${j['nom'] ?? j['id']}',
      Emplacement.fromJson(j),
      coteA: {for (final d in _l(j['cote_a'])) '$d'},
      coteB: {for (final d in _l(j['cote_b'])) '$d'},
      angleOuvert: n('angle_ouvert', 90).clamp(0, 180),
      angleFerme: n('angle_ferme', 0).clamp(0, 180),
      delai: n('delai', 3),
      delaiMax: n('delai_max', 60),
    );
  }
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
  final List<Gare> gares;
  final List<PointDetecteur> points;
  final List<PassageNiveau> passages; // V5.4
  bool antiCollision;

  /// Test du matériel : clé de l'élément -> « ok » ou « ko ».
  final Map<String, String> tests;

  /// V6.8 : voies de garage forcées par section (absent = détection automatique).
  final Map<String, bool> garages;

  /// V5.2 : mode auto / horaires et sons.
  final ReglagesAuto auto;
  final ReglagesSons sons;

  /// V5.8 : conduite à la main (progressivité, ralentissements, incertitude).
  final ReglagesConduite conduite;

  Automatismes(
      {ReglagesAuto? auto,
      ReglagesSons? sons,
      ReglagesConduite? conduite,
      List<Itineraire>? itineraires,
      List<Feu>? feux,
      List<Canton>? cantons,
      List<Gare>? gares,
      List<PointDetecteur>? points,
      List<PassageNiveau>? passages,
      this.antiCollision = false,
      Map<String, String>? tests,
      Map<String, bool>? garages})
      : auto = auto ?? ReglagesAuto(),
        sons = sons ?? ReglagesSons(),
        conduite = conduite ?? ReglagesConduite(),
        itineraires = itineraires ?? [],
        feux = feux ?? [],
        cantons = cantons ?? [],
        gares = gares ?? [],
        points = points ?? [],
        passages = passages ?? [],
        tests = tests ?? {},
        garages = garages ?? {};

  Feu? feu(String id) {
    for (final f in feux) {
      if (f.id == id) return f;
    }
    return null;
  }

  PointDetecteur? point(String id) {
    for (final d in points) {
      if (d.id == id) return d;
    }
    return null;
  }

  PassageNiveau? passage(String id) {
    for (final x in passages) {
      if (x.id == id) return x;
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
        'gares': [for (final g in gares) g.toJson()],
        'detecteurs_poses': [for (final d in points) d.toJson()],
        if (passages.isNotEmpty) 'passages_niveau': [for (final x in passages) x.toJson()],
        'anti_collision': antiCollision,
        'tests': tests,
        if (garages.isNotEmpty) 'voies_de_garage': garages,
        'auto': auto.toJson(),
        'sons': sons.toJson(),
        if (!conduite.parDefaut) 'conduite': conduite.toJson(),
      };

  factory Automatismes.fromJson(dynamic v) {
    final j = _m(v);
    return Automatismes(
      auto: ReglagesAuto.fromJson(j['auto']),
      sons: ReglagesSons.fromJson(j['sons']),
      conduite: ReglagesConduite.fromJson(j['conduite']),
      itineraires: [for (final e in _l(j['itineraires'])) Itineraire.fromJson(_m(e))],
      feux: [for (final e in _l(j['feux'])) Feu.fromJson(_m(e))],
      cantons: [for (final e in _l(j['cantons'])) Canton.fromJson(_m(e))],
      gares: [for (final e in _l(j['gares'])) Gare.fromJson(_m(e))],
      points: [for (final e in _l(j['detecteurs_poses'])) PointDetecteur.fromJson(_m(e))],
      passages: [for (final e in _l(j['passages_niveau'])) PassageNiveau.fromJson(_m(e))],
      antiCollision: j['anti_collision'] == true,
      tests: {for (final e in _m(j['tests']).entries) e.key: '${e.value}'},
      garages: {for (final e in _m(j['voies_de_garage']).entries) e.key: e.value == true},
    );
  }
}
