// V5.2 : réglages du mode automatique (arrêts en gare, horaires) et des sons
// (klaxons, annonces). Enregistrés dans le plan.

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];
double _d(dynamic v, double def) => v is num ? v.toDouble() : def;
double? _dn(dynamic v) => v is num ? v.toDouble() : null;
String _s(dynamic v, [String def = '']) => v is String ? v : def;
Set<String> _set(dynamic v) => {for (final e in _l(v)) '$e'};

/// Heure « HH:MM » -> minutes depuis minuit ; null si illisible.
int? lireHeure(String s) {
  final m = RegExp(r'^\s*(\d{1,2})\s*[:hH]\s*(\d{2})\s*$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  return h > 23 || min > 59 ? null : h * 60 + min;
}

String ecrireHeure(num minutes) {
  final m = minutes.floor() % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// Départ à heure fixe ; [train] null : pour tous les trains.
class Depart {
  final int minute;
  final String? train;
  const Depart(this.minute, [this.train]);
  Map<String, dynamic> toJson() => {'minute': minute, if (train != null) 'train': train};
  factory Depart.fromJson(Map<String, dynamic> j) =>
      Depart((j['minute'] as num?)?.toInt() ?? 0, j['train'] as String?);
}

class RegleGare {
  /// false : aucun train ne s'y arrête en mode auto.
  bool arret = true;

  /// Attente (s) ; null : valeur générale.
  double? attente;

  /// Durée aléatoire ajoutée (0 à n secondes) ; null : valeur générale.
  double? alea;

  /// Freinage retardé après le détecteur (s).
  double delaiFrein = 0;

  /// Distance avant le repère de la gare où le train doit s'arrêter (mm),
  /// pour un arrêt par position estimée.
  double marge = 30;

  /// Horaires : départs à heures fixes et/ou toutes les [cadence] minutes.
  final List<Depart> departs = [];
  int cadence = 0, decalage = 0;

  /// Annonces propres à la gare (vide : modèle général).
  String texteArrivee = '', texteDepart = '';

  /// Fichiers audio remplaçant l'annonce lue.
  String? fichierArrivee, fichierDepart;

  RegleGare();
  Map<String, dynamic> toJson() => {
        'arret': arret,
        'attente': attente,
        'alea': alea,
        'delai_frein': delaiFrein,
        'marge': marge,
        'departs': [for (final d in departs) d.toJson()],
        'cadence': cadence,
        'decalage': decalage,
        'texte_arrivee': texteArrivee,
        'texte_depart': texteDepart,
        'fichier_arrivee': fichierArrivee,
        'fichier_depart': fichierDepart,
      };
  factory RegleGare.fromJson(Map<String, dynamic> j) => RegleGare()
    ..arret = j['arret'] != false
    ..attente = _dn(j['attente'])
    ..alea = _dn(j['alea'])
    ..delaiFrein = _d(j['delai_frein'], 0)
    ..marge = _d(j['marge'], 30)
    ..departs.addAll([for (final e in _l(j['departs'])) Depart.fromJson(_m(e))])
    ..cadence = _d(j['cadence'], 0).round()
    ..decalage = _d(j['decalage'], 0).round()
    ..texteArrivee = _s(j['texte_arrivee'])
    ..texteDepart = _s(j['texte_depart'])
    ..fichierArrivee = j['fichier_arrivee'] as String?
    ..fichierDepart = j['fichier_depart'] as String?;
}

class RegleTrain {
  /// Ce train est conduit par le mode auto.
  bool auto = true;

  /// Puissance de croisière (%) ; null : celle de sa section au départ.
  double? vitesse;

  /// Attente propre au train (s) ; null : celle de la gare.
  double? attente;

  /// Progressivité (% de puissance par seconde) ; null : valeur générale.
  double? accel, frein;

  /// Gares sans arrêt pour ce train (express).
  final Set<String> sauter = {};

  /// Nom lu dans les annonces (vide : nom du train).
  String nomAnnonce = '';

  /// Klaxon : voir kKlaxons ; « fichier » utilise [fichierKlaxon].
  String klaxon = 'diesel';
  double hauteur = 1.0, duree = 1.0;
  String? fichierKlaxon;

  RegleTrain();
  Map<String, dynamic> toJson() => {
        'auto': auto,
        'vitesse': vitesse,
        'attente': attente,
        'accel': accel,
        'frein': frein,
        'sauter': sauter.toList(),
        'nom_annonce': nomAnnonce,
        'klaxon': klaxon,
        'hauteur': hauteur,
        'duree': duree,
        'fichier_klaxon': fichierKlaxon,
      };
  factory RegleTrain.fromJson(Map<String, dynamic> j) => RegleTrain()
    ..auto = j['auto'] != false
    ..vitesse = _dn(j['vitesse'])
    ..attente = _dn(j['attente'])
    ..accel = _dn(j['accel'])
    ..frein = _dn(j['frein'])
    ..sauter.addAll(_set(j['sauter']))
    ..nomAnnonce = _s(j['nom_annonce'])
    ..klaxon = _s(j['klaxon'], 'diesel')
    ..hauteur = _d(j['hauteur'], 1)
    ..duree = _d(j['duree'], 1)
    ..fichierKlaxon = j['fichier_klaxon'] as String?;
}

class ReglagesAuto {
  double attente = 8, alea = 0;
  double accel = 20, frein = 25; // % par seconde
  double vitesse = 40; // croisière par défaut (%)

  /// Horloge du réseau : départ à [heureDebut], [facteur] secondes du modèle
  /// par seconde réelle.
  bool horloge = false;
  int heureDebut = 8 * 60;
  double facteur = 10;

  final Map<String, RegleGare> gares = {};
  final Map<String, RegleTrain> trains = {};

  ReglagesAuto();
  RegleGare gare(String id) => gares.putIfAbsent(id, RegleGare.new);
  RegleTrain train(String id) => trains.putIfAbsent(id, RegleTrain.new);

  Map<String, dynamic> toJson() => {
        'attente': attente,
        'alea': alea,
        'accel': accel,
        'frein': frein,
        'vitesse': vitesse,
        'horloge': horloge,
        'heure_debut': heureDebut,
        'facteur': facteur,
        'gares': {for (final e in gares.entries) e.key: e.value.toJson()},
        'trains': {for (final e in trains.entries) e.key: e.value.toJson()},
      };
  factory ReglagesAuto.fromJson(dynamic v) {
    final j = _m(v);
    return ReglagesAuto()
      ..attente = _d(j['attente'], 8)
      ..alea = _d(j['alea'], 0)
      ..accel = _d(j['accel'], 20)
      ..frein = _d(j['frein'], 25)
      ..vitesse = _d(j['vitesse'], 40)
      ..horloge = j['horloge'] == true
      ..heureDebut = _d(j['heure_debut'], 480).round()
      ..facteur = _d(j['facteur'], 10)
      ..gares.addAll({for (final e in _m(j['gares']).entries) e.key: RegleGare.fromJson(_m(e.value))})
      ..trains.addAll({for (final e in _m(j['trains']).entries) e.key: RegleTrain.fromJson(_m(e.value))});
  }
}

const Map<String, String> kKlaxons = {
  'diesel': 'Diesel (deux tons)',
  'electrique': 'Électrique (aigu)',
  'vapeur': 'Sifflet à vapeur',
  'bip': 'Deux bips',
  'fichier': 'Mon fichier audio',
};

/// Annonce libre, lancée à la main.
class AnnonceLibre {
  String nom, texte;
  AnnonceLibre(this.nom, this.texte);
  Map<String, dynamic> toJson() => {'nom': nom, 'texte': texte};
  factory AnnonceLibre.fromJson(Map<String, dynamic> j) => AnnonceLibre(_s(j['nom']), _s(j['texte']));
}

class ReglagesSons {
  bool actif = true;
  double volume = 1.0, debit = 0.5, ton = 1.0;
  bool carillon = true;
  bool annonceArrivee = true, annonceDepart = true;
  bool klaxonDepart = true, klaxonArrivee = false;
  String modeleArrivee = '{train} entre en gare de {gare}.';
  String modeleDepart = 'Attention au départ du {train}, gare de {gare}.';

  /// Détecteurs au passage desquels le train klaxonne (passage à niveau).
  final Set<String> klaxonDetecteurs = {};
  final List<AnnonceLibre> libres = [];

  ReglagesSons();
  Map<String, dynamic> toJson() => {
        'actif': actif,
        'volume': volume,
        'debit': debit,
        'ton': ton,
        'carillon': carillon,
        'annonce_arrivee': annonceArrivee,
        'annonce_depart': annonceDepart,
        'klaxon_depart': klaxonDepart,
        'klaxon_arrivee': klaxonArrivee,
        'modele_arrivee': modeleArrivee,
        'modele_depart': modeleDepart,
        'klaxon_detecteurs': klaxonDetecteurs.toList(),
        'libres': [for (final a in libres) a.toJson()],
      };
  factory ReglagesSons.fromJson(dynamic v) {
    final j = _m(v), r = ReglagesSons();
    return r
      ..actif = j['actif'] != false
      ..volume = _d(j['volume'], 1).clamp(0.0, 1.0).toDouble()
      ..debit = _d(j['debit'], 0.5).clamp(0.1, 1.0).toDouble()
      ..ton = _d(j['ton'], 1).clamp(0.5, 2.0).toDouble()
      ..carillon = j['carillon'] != false
      ..annonceArrivee = j['annonce_arrivee'] != false
      ..annonceDepart = j['annonce_depart'] != false
      ..klaxonDepart = j['klaxon_depart'] != false
      ..klaxonArrivee = j['klaxon_arrivee'] == true
      ..modeleArrivee = _s(j['modele_arrivee'], r.modeleArrivee)
      ..modeleDepart = _s(j['modele_depart'], r.modeleDepart)
      ..klaxonDetecteurs.addAll(_set(j['klaxon_detecteurs']))
      ..libres.addAll([for (final e in _l(j['libres'])) AnnonceLibre.fromJson(_m(e))]);
  }
}

/// Remplace {train}, {gare}, {heure}, {attente} dans un texte d'annonce.
String remplirAnnonce(String modele, {String train = '', String gare = '', String heure = '', String attente = ''}) =>
    modele
        .replaceAll('{train}', train)
        .replaceAll('{gare}', gare)
        .replaceAll('{heure}', heure)
        .replaceAll('{attente}', attente);
