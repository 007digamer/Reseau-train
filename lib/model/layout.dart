// Modèle du réseau (projet). Tout est en millimètres / degrés.
// Format V3.0 : version_format "3.0" (V2 : "2.0", V1.2 : "1.2") ; migration des fichiers V1 dans
// migration.dart (appelée par Layout.fromJson).
import '../version.dart';
import 'automatismes.dart';
import 'cablage.dart';
import 'geometry.dart';
import 'migration.dart';
import 'options_croquis.dart';
import 'programme.dart';
import 'trains.dart';

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
int? _i(dynamic v) => v is num ? v.toInt() : null;
Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

/// V6.2 : jeu des jonctions (mm). Jusqu'à [kJeuMin] le raccord est exact.
const double kJeuMin = 1, kJeuDefaut = 5, kJeuMax = 10;

class Niveau {
  int id;
  String nom;
  double altitude; // mm
  Niveau(this.id, this.nom, this.altitude);

  Map<String, dynamic> toJson() =>
      {'id': id, 'nom': nom, 'altitude_mm': altitude};
  factory Niveau.fromJson(Map<String, dynamic> j) => Niveau(
      _i(j['id']) ?? 0, (j['nom'] as String?) ?? 'Niveau', _d(j['altitude_mm']));
}

class RectSupport {
  double x, y, largeur, hauteur;
  RectSupport(this.x, this.y, this.largeur, this.hauteur);
  Map<String, dynamic> toJson() =>
      {'x': x, 'y': y, 'largeur': largeur, 'hauteur': hauteur};
  factory RectSupport.fromJson(Map<String, dynamic> j) => RectSupport(
      _d(j['x']), _d(j['y']), _d(j['largeur'], 1000), _d(j['hauteur'], 600));
}

/// Commande d'aiguillage (moteur électrique).
class Commande {
  String type; // aucune | solenoide | servo
  String? interfaceId;
  int? sortie;
  Commande({this.type = 'solenoide', this.interfaceId, this.sortie});
  Map<String, dynamic> toJson() =>
      {'type': type, 'interface': interfaceId, 'sortie': sortie};
  factory Commande.fromJson(Map<String, dynamic> j) => Commande(
      type: (j['type'] as String?) ?? 'solenoide',
      interfaceId: j['interface'] as String?,
      sortie: _i(j['sortie']));
}

class RailInstance {
  final String id;
  final String defId;
  double x, y, cap;
  int niveau;
  final Map<int, double> altitudes; // par connecteur ; absent = altitude du niveau
  String ouvrage; // aucun | pont | tunnel
  int etat; // index de l'état (aiguillage)
  String? coeur; // surcharge : isolant | metal ; null = valeur du catalogue
  Commande? commande;
  String notes; // V1.2 : texte libre
  /// V2 : réglages libres (ex. « ms_par_pas » d'une plaque tournante).
  final Map<String, dynamic> params;

  RailInstance({
    required this.id,
    required this.defId,
    this.x = 0,
    this.y = 0,
    this.cap = 0,
    this.niveau = 0,
    Map<int, double>? altitudes,
    this.ouvrage = 'aucun',
    this.etat = 0,
    this.coeur,
    this.commande,
    this.notes = '',
    Map<String, dynamic>? params,
  })  : altitudes = altitudes ?? {},
        params = params ?? {};

  Pose get pose => Pose(x, y, cap);

  Map<String, dynamic> toJson() => {
        'id': id,
        'def': defId,
        'x': x,
        'y': y,
        'cap': cap,
        'niveau': niveau,
        'altitudes': {for (final e in altitudes.entries) '${e.key}': e.value},
        'ouvrage': ouvrage,
        'etat': etat,
        'coeur': coeur,
        'commande': commande?.toJson(),
        'notes': notes,
        if (params.isNotEmpty) 'params': params,
      };

  factory RailInstance.fromJson(Map<String, dynamic> j) {
    final alt = <int, double>{};
    _m(j['altitudes']).forEach((k, v) {
      final c = int.tryParse(k);
      if (c != null && v is num) alt[c] = v.toDouble();
    });
    return RailInstance(
      id: j['id'] as String,
      defId: j['def'] as String,
      x: _d(j['x']),
      y: _d(j['y']),
      cap: _d(j['cap']),
      niveau: _i(j['niveau']) ?? 0,
      altitudes: alt,
      ouvrage: (j['ouvrage'] as String?) ?? 'aucun',
      etat: _i(j['etat']) ?? 0,
      coeur: j['coeur'] as String?,
      commande: j['commande'] is Map ? Commande.fromJson(_m(j['commande'])) : null,
      notes: (j['notes'] as String?) ?? '',
      params: _m(j['params']),
    );
  }
}

/// Position d'un marqueur : à une jonction (rail + connecteur)
/// ou sur un rail (rail + chemin + abscisse t en mm).
class Emplacement {
  final String rail;
  final int? connecteur;
  final int? chemin;
  final double? t;

  const Emplacement.jonction(this.rail, int c)
      : connecteur = c,
        chemin = null,
        t = null;
  const Emplacement.surRail(this.rail, int ch, double tt)
      : connecteur = null,
        chemin = ch,
        t = tt;

  bool get surJonction => connecteur != null;

  Map<String, dynamic> toJson() => surJonction
      ? {'rail': rail, 'connecteur': connecteur}
      : {'rail': rail, 'chemin': chemin, 't': t};

  factory Emplacement.fromJson(Map<String, dynamic> j) {
    final c = _i(j['connecteur']);
    if (c != null) return Emplacement.jonction(j['rail'] as String, c);
    return Emplacement.surRail(
        j['rail'] as String, _i(j['chemin']) ?? 0, _d(j['t']));
  }
}

class Coupure {
  final String id;
  Emplacement pos;
  String type; // double (2 files isolées) | simple (1 file, retour commun)
  /// V2 : file coupée d'une coupure simple, vue dans le sens du chemin
  /// (à une jonction : dans le sens sortant du rail) — gauche | droite.
  String file;
  Coupure(this.id, this.pos, {this.type = 'double', this.file = 'gauche'});
  Map<String, dynamic> toJson() =>
      {'id': id, 'type': type, if (type == 'simple') 'file': file, ...pos.toJson()};
  factory Coupure.fromJson(Map<String, dynamic> j) => Coupure(
      j['id'] as String, Emplacement.fromJson(j),
      type: (j['type'] as String?) ?? 'double',
      file: j['file'] == 'droite' ? 'droite' : 'gauche');
}

class Alimentation {
  final String id;
  Emplacement pos;
  String? interfaceId;
  int? sortie; // canal / sortie de l'interface
  /// V2 : polarité — « g » : la file gauche (dans le sens du chemin) est le +,
  /// « d » : la file droite est le +.
  String polarite;
  Alimentation(this.id, this.pos, {this.interfaceId, this.sortie, this.polarite = 'g'});
  Map<String, dynamic> toJson() => {
        'id': id,
        'interface': interfaceId,
        'sortie': sortie,
        'polarite': polarite,
        ...pos.toJson()
      };
  factory Alimentation.fromJson(Map<String, dynamic> j) => Alimentation(
      j['id'] as String, Emplacement.fromJson(j),
      interfaceId: j['interface'] as String?,
      sortie: _i(j['sortie']),
      polarite: j['polarite'] == 'd' ? 'd' : 'g');
}

class InterfaceArduino {
  final String id;
  String nom;
  String carte; // uno | mega | esp32
  String liaison; // usb | wifi
  String adresse; // port COM ou adresse IP
  InterfaceArduino(this.id,
      {this.nom = 'Arduino',
      this.carte = 'mega',
      this.liaison = 'usb',
      this.adresse = ''});
  Map<String, dynamic> toJson() =>
      {'id': id, 'nom': nom, 'carte': carte, 'liaison': liaison, 'adresse': adresse};
  factory InterfaceArduino.fromJson(Map<String, dynamic> j) =>
      InterfaceArduino(j['id'] as String,
          nom: (j['nom'] as String?) ?? 'Arduino',
          carte: (j['carte'] as String?) ?? 'mega',
          liaison: (j['liaison'] as String?) ?? 'usb',
          adresse: (j['adresse'] as String?) ?? '');
}

/// Section d'alimentation (calculée). Identifiant stable conservé
/// d'un calcul à l'autre par recouvrement des segments.
class Section {
  final String id;
  String nom;
  int couleur;
  List<String> segments; // clés "rail/chemin/index"
  List<String> rails;
  List<String> alimentations;
  Section(
      {required this.id,
      required this.nom,
      required this.couleur,
      List<String>? segments,
      List<String>? rails,
      List<String>? alimentations})
      : segments = segments ?? [],
        rails = rails ?? [],
        alimentations = alimentations ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'couleur': couleur,
        'rails': rails,
        'segments': segments,
        'alimentations': alimentations,
      };
  factory Section.fromJson(Map<String, dynamic> j) => Section(
      id: j['id'] as String,
      nom: (j['nom'] as String?) ?? j['id'] as String,
      couleur: _i(j['couleur']) ?? 0,
      segments: _l(j['segments']).map((e) => '$e').toList(),
      rails: _l(j['rails']).map((e) => '$e').toList(),
      alimentations: _l(j['alimentations']).map((e) => '$e').toList());
}

class Layout {
  static const String format = 'reseaux';

  /// Format des plans enregistrés avant la V3, toujours lus.
  static const String formatAncien = 'reseau-jouef';

  String id;
  String nom;
  DateTime modifie;
  final List<Niveau> niveaux;
  final List<RectSupport> support;
  bool supportAVerifier;
  final List<RailInstance> rails;
  final List<Coupure> coupures;
  final List<Alimentation> alimentations;
  final List<Section> sections;
  final List<InterfaceArduino> interfaces;
  /// Copie des définitions des types utilisés (portabilité du fichier ;
  /// en V1.2 les anciens « rails_custom » y sont fusionnés).
  final Map<String, Map<String, dynamic>> definitionsSecours;
  final Map<String, int> compteurs;
  double tensionMinV, tensionMaxV;

  /// V3.2 : tension maximale admise sur les rails (HO : 12 V). La simulation
  /// et le croquis plafonnent la tension de rail à cette valeur.
  double tensionRailMaxV;

  /// V6.5.2 : tension de démarrage des trains. Toute consigne non nulle part de
  /// cette tension (1 %) et monte jusqu'au maximum (100 %) ; 0 = désactivé.
  double tensionDemarrageV;

  /// V6.2 : écart maximal (mm) absorbé par les éclisses entre deux rails.
  double jeuJonction;

  /// V3.2 : carte visée par le croquis de pilotage (arduino_uno, arduino_mega,
  /// esp32, autre) ; null = celle du câblage.
  String? carteCible;

  /// V4.6 : lecteur NFC inclus dans le croquis, liaison par pont ESP32.
  bool avecNfc;
  bool pontEsp32;

  /// V5.6 : réglages du croquis à téléverser (Wi-Fi, temps, fonctions, PN532).
  final OptionsCroquis croquis;

  final Automatismes automatismes;

  /// V2.
  Cablage cablage;
  final List<Programme> programmes;
  final List<TrainSimple> trains;
  final List<TagNfc> tags;

  /// V7.2 : données des extensions, par identifiant, en JSON brut (voir
  /// addons/elements.dart). Conservées même si l'extension est absente.
  final Map<String, dynamic> addons;

  Layout({
    required this.id,
    required this.nom,
    DateTime? modifie,
    List<Niveau>? niveaux,
    List<RectSupport>? support,
    this.supportAVerifier = true,
    List<RailInstance>? rails,
    List<Coupure>? coupures,
    List<Alimentation>? alimentations,
    List<Section>? sections,
    List<InterfaceArduino>? interfaces,
    Map<String, Map<String, dynamic>>? definitionsSecours,
    Map<String, int>? compteurs,
    this.tensionMinV = 10,
    this.tensionMaxV = 16,
    this.tensionRailMaxV = 12,
    this.tensionDemarrageV = 6,
    this.jeuJonction = kJeuDefaut,
    this.carteCible,
    this.avecNfc = false,
    this.pontEsp32 = false,
    OptionsCroquis? croquis,
    Automatismes? automatismes,
    Cablage? cablage,
    List<Programme>? programmes,
    List<TrainSimple>? trains,
    List<TagNfc>? tags,
    Map<String, dynamic>? addons,
  })  : addons = addons ?? {},
        croquis = croquis ?? OptionsCroquis(),
        automatismes = automatismes ?? Automatismes(),
        cablage = cablage ?? Cablage(),
        programmes = programmes ?? [],
        trains = trains ?? [],
        tags = tags ?? [],
        modifie = modifie ?? DateTime.now(),
        niveaux = niveaux ?? [Niveau(0, 'Niveau 0', 0)],
        support = support ?? [],
        rails = rails ?? [],
        coupures = coupures ?? [],
        alimentations = alimentations ?? [],
        sections = sections ?? [],
        interfaces = interfaces ?? [],
        definitionsSecours = definitionsSecours ?? {},
        compteurs = compteurs ?? {};

  /// Nouveau plan : support en C (3 rectangles), cotes provisoires.
  factory Layout.nouveau(String id, String nom) => Layout(
        id: id,
        nom: nom,
        support: [
          RectSupport(0, 0, 2400, 600),
          RectSupport(0, 600, 600, 1200),
          RectSupport(0, 1800, 2400, 600),
        ],
        supportAVerifier: true,
      );

  Map<String, dynamic> toJson() => {
        'format': format,
        'version_format': kVersionFormat,
        'application': '$kNomApp $kVersionApp',
        'id': id,
        'nom': nom,
        'modifie': modifie.toIso8601String(),
        'jeu_jonction_mm': jeuJonction,
        'unites': {'longueur': 'mm', 'angle': 'degre', 'repere': 'x droite, y bas, cap horaire'},
        'niveaux': niveaux.map((e) => e.toJson()).toList(),
        'support': {
          'à_vérifier': supportAVerifier,
          'rectangles': support.map((e) => e.toJson()).toList(),
        },
        'rails': rails.map((e) => e.toJson()).toList(),
        'coupures': coupures.map((e) => e.toJson()).toList(),
        'alimentations': alimentations.map((e) => e.toJson()).toList(),
        'sections': sections.map((e) => e.toJson()).toList(),
        'interfaces': interfaces.map((e) => e.toJson()).toList(),
        'electrique': {
          'tension_alimentation_V': {'min': tensionMinV, 'max': tensionMaxV},
          'tension_rail_max_V': tensionRailMaxV,
          'tension_demarrage_V': tensionDemarrageV,
          if (carteCible != null) 'carte_cible': carteCible,
          if (avecNfc) 'lecteur_nfc': true,
          if (pontEsp32) 'pont_esp32': true,
          if (croquis.toJson().isNotEmpty) 'croquis': croquis.toJson(),
          'puissance': 'à définir (1 canal pont en H par section)',
        },
        'capteurs': <dynamic>[],
        'definitions': definitionsSecours,
        'compteurs': compteurs,
        'cablage': cablage.toJson(),
        'automatismes': automatismes.toJson(),
        'programmes': programmes.map((e) => e.toJson()).toList(),
        'trains': trains.map((e) => e.toJson()).toList(),
        'tags_nfc': tags.map((e) => e.toJson()).toList(),
        if (addons.isNotEmpty) 'addons': addons,
      };

  factory Layout.fromJson(Map<String, dynamic> source) {
    if (source['format'] != format && source['format'] != formatAncien) {
      throw const FormatException('Ce fichier n\'est pas un plan « Réseaux ».');
    }
    final j = migrerProjet(source);
    final sup = _m(j['support']);
    final elec = _m(_m(j['electrique'])['tension_alimentation_V']);
    Map<String, Map<String, dynamic>> defs(dynamic v) =>
        {for (final e in _m(v).entries) e.key: _m(e.value)};
    final comp = <String, int>{};
    _m(j['compteurs']).forEach((k, v) {
      if (v is num) comp[k] = v.toInt();
    });
    final niv = _l(j['niveaux']).map((e) => Niveau.fromJson(_m(e))).toList();
    return Layout(
      id: (j['id'] as String?) ?? 'p${DateTime.now().millisecondsSinceEpoch}',
      nom: (j['nom'] as String?) ?? 'Réseau',
      modifie: DateTime.tryParse('${j['modifie']}'),
      jeuJonction: _d(j['jeu_jonction_mm'], kJeuDefaut).clamp(kJeuMin, kJeuMax).toDouble(),
      niveaux: niv.isEmpty ? null : niv,
      support: _l(sup['rectangles']).map((e) => RectSupport.fromJson(_m(e))).toList(),
      supportAVerifier: sup['à_vérifier'] == true,
      rails: _l(j['rails']).map((e) => RailInstance.fromJson(_m(e))).toList(),
      coupures: _l(j['coupures']).map((e) => Coupure.fromJson(_m(e))).toList(),
      alimentations:
          _l(j['alimentations']).map((e) => Alimentation.fromJson(_m(e))).toList(),
      sections: _l(j['sections']).map((e) => Section.fromJson(_m(e))).toList(),
      interfaces:
          _l(j['interfaces']).map((e) => InterfaceArduino.fromJson(_m(e))).toList(),
      definitionsSecours: defs(j['definitions']),
      compteurs: comp,
      tensionMinV: _d(elec['min'], 10),
      tensionMaxV: _d(elec['max'], 16),
      tensionRailMaxV: _d(_m(j['electrique'])['tension_rail_max_V'], 12),
      tensionDemarrageV: _d(_m(j['electrique'])['tension_demarrage_V'], 6),
      carteCible: _m(j['electrique'])['carte_cible'] is String ? _m(j['electrique'])['carte_cible'] as String : null,
      avecNfc: _m(j['electrique'])['lecteur_nfc'] == true,
      pontEsp32: _m(j['electrique'])['pont_esp32'] == true,
      croquis: OptionsCroquis.fromJson(_m(j['electrique'])['croquis']),
      automatismes: Automatismes.fromJson(j['automatismes']),
      cablage: Cablage.fromJson(j['cablage']),
      programmes: _l(j['programmes']).map((e) => Programme.fromJson(_m(e))).toList(),
      trains: lireTrains(j['trains']),
      tags: lireTags(j['tags_nfc']),
      addons: _m(j['addons']),
    );
  }
}
