// V2 — Programmes par blocs (style Scratch) pour automatiser le réseau.
// Un programme = des scripts (piles de blocs posées sur l'espace de travail) ;
// le premier bloc d'une pile est un « chapeau » (événement) sinon la pile est
// ignorée à l'exécution. Exécutable dans la simulation et exportable en code
// Arduino (logic/arduino_codegen.dart).

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

enum FormeBloc { chapeau, instruction, c, cSinon, condition }

/// Genre d'un paramètre (choisit le sélecteur dans l'éditeur).
enum GenreParam {
  section, aiguillage, etatAiguillage, plaque, voiePlaque, detecteur, relais, canal,
  lumiere, onOff, nombre, sens, variable, operateur,
}

class ParamDef {
  final String nom;
  final GenreParam genre;
  final dynamic defaut;
  final String? suffixe;
  const ParamDef(this.nom, this.genre, this.defaut, {this.suffixe});
}

class BlocDef {
  final String type;
  final String categorie; // evenement | section | aiguillage | plaque | sortie | controle | condition | variable
  final FormeBloc forme;
  /// Libellé avec emplacements « {nom} » pour les paramètres.
  final String libelle;
  final List<ParamDef> params;
  final String aide;
  const BlocDef(this.type, this.categorie, this.forme, this.libelle, this.params, this.aide);

  bool get aCondition =>
      forme == FormeBloc.c && const ['si', 'attendre_jusqua', 'repeter_jusqua'].contains(type) ||
      forme == FormeBloc.cSinon ||
      type == 'attendre_jusqua';
}

const List<String> kCategoriesBlocs = [
  'evenement', 'section', 'aiguillage', 'plaque', 'sortie', 'controle', 'condition', 'variable',
];

const Map<String, String> kLibellesCategoriesBlocs = {
  'evenement': 'Événements',
  'section': 'Sections',
  'aiguillage': 'Aiguillages',
  'plaque': 'Plaque tournante',
  'sortie': 'Relais et lumières',
  'controle': 'Contrôle',
  'condition': 'Conditions',
  'variable': 'Variables',
};

const List<BlocDef> kBlocs = [
  // Événements
  BlocDef('demarrage', 'evenement', FormeBloc.chapeau, 'Au démarrage', [],
      'Exécuté au lancement du programme (setup() sur l\'Arduino).'),
  BlocDef('quand_detecteur', 'evenement', FormeBloc.chapeau, 'Quand {det} est activé',
      [ParamDef('det', GenreParam.detecteur, null)],
      'Exécuté à chaque passage d\'un train sur le rail détecteur.'),
  BlocDef('quand_detecteur_libre', 'evenement', FormeBloc.chapeau, 'Quand {det} est libéré',
      [ParamDef('det', GenreParam.detecteur, null)],
      'Exécuté quand le rail détecteur redevient libre.'),
  // Sections
  BlocDef('section_tension', 'section', FormeBloc.instruction, 'Section {section} à {pct} % sens {sens}', [
    ParamDef('section', GenreParam.section, null),
    ParamDef('pct', GenreParam.nombre, 50.0, suffixe: '%'),
    ParamDef('sens', GenreParam.sens, 'avant'),
  ], 'Règle la tension (vitesse) et la polarité (sens) d\'une section.'),
  BlocDef('section_rampe', 'section', FormeBloc.instruction,
      'Section {section} de {de} % à {a} % en {duree} s', [
    ParamDef('section', GenreParam.section, null),
    ParamDef('de', GenreParam.nombre, 0.0, suffixe: '%'),
    ParamDef('a', GenreParam.nombre, 60.0, suffixe: '%'),
    ParamDef('duree', GenreParam.nombre, 3.0, suffixe: 's'),
  ], 'Accélère ou freine progressivement (même sens qu\'avant).'),
  BlocDef('section_arret', 'section', FormeBloc.instruction, 'Arrêter la section {section}',
      [ParamDef('section', GenreParam.section, null)], 'Tension nulle.'),
  BlocDef('tout_arreter', 'section', FormeBloc.instruction, 'Arrêter toutes les sections', [],
      'Coupe toutes les sections.'),
  // Aiguillages
  BlocDef('aiguillage', 'aiguillage', FormeBloc.instruction, 'Aiguillage {aig} en position {etat}', [
    ParamDef('aig', GenreParam.aiguillage, null),
    ParamDef('etat', GenreParam.etatAiguillage, 0),
  ], 'Impulsion sur la bobine de la position voulue.'),
  // Plaque
  BlocDef('plaque', 'plaque', FormeBloc.instruction, 'Plaque {plaque} vers la voie {voie}', [
    ParamDef('plaque', GenreParam.plaque, null),
    ParamDef('voie', GenreParam.voiePlaque, 0),
  ], 'Tourne le pont (durée estimée d\'après le pas).'),
  // Sorties
  BlocDef('relais', 'sortie', FormeBloc.instruction, 'Relais {relais} voie {canal} {etat}', [
    ParamDef('relais', GenreParam.relais, null),
    ParamDef('canal', GenreParam.canal, 1),
    ParamDef('etat', GenreParam.onOff, true),
  ], 'Colle ou relâche un relais.'),
  BlocDef('lumiere', 'sortie', FormeBloc.instruction, 'Lumière {lum} {etat}', [
    ParamDef('lum', GenreParam.lumiere, null),
    ParamDef('etat', GenreParam.onOff, true),
  ], 'Allume ou éteint une LED / ampoule.'),
  // Contrôle
  BlocDef('attendre', 'controle', FormeBloc.instruction, 'Attendre {s} s',
      [ParamDef('s', GenreParam.nombre, 1.0, suffixe: 's')], 'Pause.'),
  BlocDef('attendre_detecteur', 'controle', FormeBloc.instruction, 'Attendre que {det} soit activé',
      [ParamDef('det', GenreParam.detecteur, null)], 'Pause jusqu\'au passage d\'un train.'),
  BlocDef('attendre_jusqua', 'controle', FormeBloc.instruction, 'Attendre jusqu\'à', [],
      'Pause jusqu\'à ce que la condition soit vraie.'),
  BlocDef('repeter', 'controle', FormeBloc.c, 'Répéter {n} fois',
      [ParamDef('n', GenreParam.nombre, 3.0)], 'Boucle comptée.'),
  BlocDef('toujours', 'controle', FormeBloc.c, 'Répéter indéfiniment', [], 'Boucle sans fin.'),
  BlocDef('repeter_jusqua', 'controle', FormeBloc.c, 'Répéter jusqu\'à', [],
      'Boucle tant que la condition est fausse.'),
  BlocDef('si', 'controle', FormeBloc.c, 'Si', [], 'Exécute si la condition est vraie.'),
  BlocDef('si_sinon', 'controle', FormeBloc.cSinon, 'Si', [], 'Si … sinon …'),
  // Conditions
  BlocDef('c_detecteur', 'condition', FormeBloc.condition, '{det} occupé',
      [ParamDef('det', GenreParam.detecteur, null)], 'Vrai si un train est sur le détecteur.'),
  BlocDef('c_detecteur_libre', 'condition', FormeBloc.condition, '{det} libre',
      [ParamDef('det', GenreParam.detecteur, null)], 'Vrai si le détecteur est libre.'),
  BlocDef('c_aiguillage', 'condition', FormeBloc.condition, '{aig} en position {etat}', [
    ParamDef('aig', GenreParam.aiguillage, null),
    ParamDef('etat', GenreParam.etatAiguillage, 0),
  ], 'Position courante d\'un aiguillage.'),
  BlocDef('c_variable', 'condition', FormeBloc.condition, '{var} {op} {val}', [
    ParamDef('var', GenreParam.variable, 'compteur'),
    ParamDef('op', GenreParam.operateur, '='),
    ParamDef('val', GenreParam.nombre, 0.0),
  ], 'Compare une variable.'),
  // Variables
  BlocDef('var_definir', 'variable', FormeBloc.instruction, 'Mettre {var} à {val}', [
    ParamDef('var', GenreParam.variable, 'compteur'),
    ParamDef('val', GenreParam.nombre, 0.0),
  ], 'Affecte une variable.'),
  BlocDef('var_ajouter', 'variable', FormeBloc.instruction, 'Ajouter {val} à {var}', [
    ParamDef('var', GenreParam.variable, 'compteur'),
    ParamDef('val', GenreParam.nombre, 1.0),
  ], 'Incrémente une variable.'),
];

final Map<String, BlocDef> kBlocsParType = {for (final b in kBlocs) b.type: b};

/// Blocs à emplacement de condition.
const Set<String> kBlocsAvecCondition = {'si', 'si_sinon', 'attendre_jusqua', 'repeter_jusqua'};

int _uidSuivant = 0;

class Bloc {
  final String type;
  final Map<String, dynamic> p;
  final List<Bloc> corps;
  final List<Bloc> sinon;
  Bloc? cond;
  /// Identifiant d'exécution (sélection, glisser) — non sauvegardé.
  final int uid = ++_uidSuivant;

  Bloc(this.type, {Map<String, dynamic>? p, List<Bloc>? corps, List<Bloc>? sinon, this.cond})
      : p = p ?? {},
        corps = corps ?? [],
        sinon = sinon ?? [];

  BlocDef? get def => kBlocsParType[type];

  /// Nouveau bloc avec les valeurs par défaut de sa définition.
  factory Bloc.nouveau(String type) {
    final d = kBlocsParType[type];
    return Bloc(type, p: {
      if (d != null)
        for (final pd in d.params) pd.nom: pd.defaut,
    });
  }

  Bloc copie() => Bloc(type,
      p: Map.of(p),
      corps: corps.map((b) => b.copie()).toList(),
      sinon: sinon.map((b) => b.copie()).toList(),
      cond: cond?.copie());

  dynamic operator [](String k) => p[k] ?? def?.params.where((x) => x.nom == k).firstOrNull?.defaut;

  double nombre(String k) => _d(this[k]);

  Map<String, dynamic> toJson() => {
        'type': type,
        if (p.isNotEmpty) 'p': p,
        if (corps.isNotEmpty) 'corps': corps.map((b) => b.toJson()).toList(),
        if (sinon.isNotEmpty) 'sinon': sinon.map((b) => b.toJson()).toList(),
        if (cond != null) 'cond': cond!.toJson(),
      };

  factory Bloc.fromJson(Map<String, dynamic> j) => Bloc(
        (j['type'] as String?) ?? 'attendre',
        p: _m(j['p']),
        corps: _l(j['corps']).map((e) => Bloc.fromJson(_m(e))).toList(),
        sinon: _l(j['sinon']).map((e) => Bloc.fromJson(_m(e))).toList(),
        cond: j['cond'] is Map ? Bloc.fromJson(_m(j['cond'])) : null,
      );

  /// Parcourt ce bloc et tous ses descendants.
  Iterable<Bloc> tous() sync* {
    yield this;
    if (cond != null) yield* cond!.tous();
    for (final b in corps) {
      yield* b.tous();
    }
    for (final b in sinon) {
      yield* b.tous();
    }
  }
}

class Script {
  double x, y; // position sur l'espace de travail (px logiques)
  final List<Bloc> blocs;
  Script({this.x = 40, this.y = 40, List<Bloc>? blocs}) : blocs = blocs ?? [];

  bool get executable =>
      blocs.isNotEmpty && blocs.first.def?.forme == FormeBloc.chapeau;

  Map<String, dynamic> toJson() =>
      {'x': x, 'y': y, 'blocs': blocs.map((b) => b.toJson()).toList()};

  factory Script.fromJson(Map<String, dynamic> j) => Script(
      x: _d(j['x'], 40),
      y: _d(j['y'], 40),
      blocs: _l(j['blocs']).map((e) => Bloc.fromJson(_m(e))).toList());
}

class Programme {
  final String id; // P1…
  String nom;
  String? carte; // id du composant carte (Arduino) cible de l'export
  final List<Script> scripts;

  Programme({required this.id, required this.nom, this.carte, List<Script>? scripts})
      : scripts = scripts ?? [];

  /// Variables utilisées (ordre d'apparition).
  List<String> get variables {
    final res = <String>[];
    for (final s in scripts) {
      for (final b in s.blocs) {
        for (final x in b.tous()) {
          final v = x.p['var'];
          if (v is String && v.trim().isNotEmpty && !res.contains(v.trim())) res.add(v.trim());
        }
      }
    }
    return res;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'carte': carte,
        'scripts': scripts.map((s) => s.toJson()).toList(),
      };

  factory Programme.fromJson(Map<String, dynamic> j) => Programme(
        id: '${j['id']}',
        nom: (j['nom'] as String?) ?? 'Programme',
        carte: j['carte'] as String?,
        scripts: _l(j['scripts']).map((e) => Script.fromJson(_m(e))).toList(),
      );
}
