// V2 — Définitions des composants du câblage (cartes Arduino, L298N,
// relais, lampes, alimentation, composants perso). Dessin « schéma » :
// broches réparties sur les bords gauche et droit, pas de 14 mm, pour rester
// touchables au doigt une fois zoomé.

/// Types de broches (validation des connexions).
/// gpio : entrée/sortie numérique d'une carte ; v5 / v3 : sortie 5 V / 3,3 V ;
/// vin : entrée d'alimentation d'une carte ; gnd : masse ; v12 : + d'une
/// alimentation externe ; logique : entrée de commande d'un module (IN, EN) ;
/// vcc : alimentation logique d'un module (5 V) ; puissance : entrée de
/// puissance d'un module (+12 V) ; sortie : sortie de puissance (OUT) ;
/// contact : contact sec (relais COM/NO/NC, bouton) ; charge : borne d'une
/// lampe / LED ; ac : borne d'une source 16 V alternatif (aiguillages) ;
/// passif : borne libre (composant perso).
const List<String> kTypesBroches = [
  'gpio', 'v5', 'v3', 'vin', 'gnd', 'v12', 'logique', 'vcc', 'puissance',
  'sortie', 'contact', 'charge', 'ac', 'passif',
];

const Map<String, String> kLibellesTypesBroches = {
  'gpio': 'E/S numérique',
  'v5': '5 V (sortie)',
  'v3': '3,3 V (sortie)',
  'vin': 'VIN (entrée alim.)',
  'gnd': 'Masse',
  'v12': '+ continu (DC)',
  'logique': 'Entrée logique',
  'vcc': 'Alim. logique 5 V',
  'puissance': 'Entrée puissance',
  'sortie': 'Sortie puissance',
  'contact': 'Contact',
  'charge': 'Charge',
  'ac': '16 V alternatif (~)',
  'passif': 'Passif',
};

const double kPasBroche = 14.0; // mm (schéma)
const double kEnteteComposant = 26.0; // mm

class BrocheDef {
  final String id;
  final String nom;
  final String type;
  final bool droite; // côté droit (sinon gauche)
  final bool pwm;
  final bool requis; // doit être câblée dès que le composant est utilisé
  final bool entreeSeule; // ESP32 34–39
  final String? canal; // groupe (canal A/B d'un L298N, voie 1..n d'un relais)

  const BrocheDef(this.id, this.type,
      {String? nom,
      this.droite = false,
      this.pwm = false,
      this.requis = false,
      this.entreeSeule = false,
      this.canal})
      : nom = nom ?? id;

  Map<String, dynamic> toJson() => {'id': id, 'nom': nom, 'type': type, 'droite': droite};

  factory BrocheDef.fromJson(Map<String, dynamic> j) => BrocheDef(
        '${j['id']}',
        kTypesBroches.contains(j['type']) ? j['type'] as String : 'passif',
        nom: j['nom'] as String?,
        droite: j['droite'] == true,
      );
}

class ComposantDef {
  final String type;
  final String nom;
  final String categorie; // carte | puissance | relais | sortie | entree | alimentation | perso
  final double largeur;
  final List<BrocheDef> broches;
  final Map<String, dynamic> parametresDefaut;

  ComposantDef(this.type, this.nom, this.categorie, this.largeur, this.broches,
      {this.parametresDefaut = const {}});

  bool get estCarte => categorie == 'carte';

  late final List<BrocheDef> gauche = broches.where((b) => !b.droite).toList();
  late final List<BrocheDef> droite = broches.where((b) => b.droite).toList();
  late final double hauteur =
      kEnteteComposant + (gauche.length > droite.length ? gauche.length : droite.length) * kPasBroche + 6;

  BrocheDef? broche(String id) {
    for (final b in broches) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Position locale (mm) d'une broche, origine en haut à gauche.
  (double, double)? positionBroche(String id) {
    for (var i = 0; i < gauche.length; i++) {
      if (gauche[i].id == id) return (0, kEnteteComposant + (i + 0.5) * kPasBroche);
    }
    for (var i = 0; i < droite.length; i++) {
      if (droite[i].id == id) return (largeur, kEnteteComposant + (i + 0.5) * kPasBroche);
    }
    return null;
  }
}

List<BrocheDef> _numeriques(int n, Set<int> pwm, {Set<int> entreeSeule = const {}, Set<int>? seulement}) => [
      for (var i = 0; i < n; i++)
        if (seulement == null || seulement.contains(i))
          BrocheDef('D$i', 'gpio',
              droite: true, pwm: pwm.contains(i), entreeSeule: entreeSeule.contains(i)),
    ];

List<BrocheDef> _analogiques(int n) => [for (var i = 0; i < n; i++) BrocheDef('A$i', 'gpio')];

final ComposantDef _uno = ComposantDef(
  'arduino_uno',
  'Arduino Uno',
  'carte',
  110,
  [
    const BrocheDef('3V3', 'v3'),
    const BrocheDef('5V', 'v5'),
    const BrocheDef('GND', 'gnd'),
    const BrocheDef('GND2', 'gnd', nom: 'GND'),
    const BrocheDef('VIN', 'vin'),
    ..._analogiques(6),
    ..._numeriques(14, {3, 5, 6, 9, 10, 11}),
    const BrocheDef('GND3', 'gnd', nom: 'GND', droite: true),
  ],
  parametresDefaut: const {'interface': null},
);

final ComposantDef _mega = ComposantDef(
  'arduino_mega',
  'Arduino Mega 2560',
  'carte',
  130,
  [
    const BrocheDef('3V3', 'v3'),
    const BrocheDef('5V', 'v5'),
    const BrocheDef('GND', 'gnd'),
    const BrocheDef('GND2', 'gnd', nom: 'GND'),
    const BrocheDef('VIN', 'vin'),
    ..._analogiques(16),
    ..._numeriques(54, {2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 44, 45, 46}),
    const BrocheDef('GND3', 'gnd', nom: 'GND', droite: true),
  ],
  parametresDefaut: const {'interface': null},
);

/// GPIO d'un ESP32 DevKit (WROOM-32, CP2102) proposés à l'utilisateur.
/// Absents volontairement : GPIO 0 (bouton BOOT, strapping), 1 et 3 (USB-série
/// du CP2102), 6 à 11 (mémoire flash). Le GPIO 12 reste listé pour ne pas
/// casser les plans enregistrés, mais la validation le refuse (voir ci-dessous).
const Set<int> kGpioEsp32 = {2, 4, 5, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33, 34, 35, 36, 39};

/// GPIO sans sortie (et sans résistance de rappel interne) : entrées seules.
const Set<int> kGpioEntreeSeuleEsp32 = {34, 35, 36, 39};

/// GPIO utilisables mais délicats : message affiché par la validation.
const Map<int, String> kNotesGpioEsp32 = {
  12: 'À ÉVITER : strapping de la tension de la flash ; un niveau haut au démarrage (rappel d\'un module relais) empêche la carte de démarrer',
  2: 'broche de démarrage (strapping) : doit être libre ou basse au démarrage ; reliée à la LED embarquée',
  5: 'broche de démarrage (strapping) : émet une impulsion au démarrage',
  15: 'broche de démarrage (strapping) : niveau haut au démarrage = messages de boot sur la console, et un module actif à l\'état bas y est mis en marche',
  16: 'réservée à la PSRAM des modules ESP32-WROVER (libre sur WROOM-32)',
  17: 'réservée à la PSRAM des modules ESP32-WROVER (libre sur WROOM-32)',
  21: 'I2C par défaut (SDA) : réservée au lecteur PN532',
  22: 'I2C par défaut (SCL) : réservée au lecteur PN532',
};

final ComposantDef _esp32 = ComposantDef(
  'esp32',
  'ESP32 DevKit (CP2102)',
  'carte',
  110,
  [
    const BrocheDef('3V3', 'v3', nom: '3V3 (3,3 V)'),
    const BrocheDef('GND', 'gnd'),
    const BrocheDef('VIN', 'vin', nom: 'VIN (5 V)'),
    for (final n in kGpioEsp32.toList()..sort())
      BrocheDef('D$n', 'gpio',
          nom: n == 12 ? 'GPIO12 ⚠' : 'GPIO$n',
          droite: true,
          pwm: !kGpioEntreeSeuleEsp32.contains(n),
          entreeSeule: kGpioEntreeSeuleEsp32.contains(n)),
    const BrocheDef('GND2', 'gnd', nom: 'GND', droite: true),
  ],
  parametresDefaut: const {'interface': null},
);

final ComposantDef _l298n = ComposantDef(
  'l298n',
  'L298N (2 ponts en H)',
  'puissance',
  110,
  const [
    BrocheDef('ENA', 'logique', canal: 'A'),
    BrocheDef('IN1', 'logique', canal: 'A'),
    BrocheDef('IN2', 'logique', canal: 'A'),
    BrocheDef('IN3', 'logique', canal: 'B'),
    BrocheDef('IN4', 'logique', canal: 'B'),
    BrocheDef('ENB', 'logique', canal: 'B'),
    BrocheDef('5V', 'vcc', nom: '+5V'),
    BrocheDef('GNDL', 'gnd', nom: 'GND'),
    BrocheDef('12V', 'puissance', nom: '+12V', droite: true, requis: true),
    BrocheDef('GND', 'gnd', droite: true, requis: true),
    BrocheDef('OUT1', 'sortie', droite: true, canal: 'A'),
    BrocheDef('OUT2', 'sortie', droite: true, canal: 'A'),
    BrocheDef('OUT3', 'sortie', droite: true, canal: 'B'),
    BrocheDef('OUT4', 'sortie', droite: true, canal: 'B'),
  ],
);

ComposantDef _relais(int n) => ComposantDef(
      'relais_$n',
      n == 1 ? 'Module relais 1 voie' : 'Module relais $n voies',
      'relais',
      110,
      [
        const BrocheDef('VCC', 'vcc', requis: true),
        const BrocheDef('GND', 'gnd', requis: true),
        for (var i = 1; i <= n; i++) BrocheDef('IN$i', 'logique', canal: '$i'),
        for (var i = 1; i <= n; i++) ...[
          BrocheDef('COM$i', 'contact', droite: true, canal: '$i'),
          BrocheDef('NO$i', 'contact', droite: true, canal: '$i'),
          BrocheDef('NC$i', 'contact', droite: true, canal: '$i'),
        ],
      ],
      parametresDefaut: const {'actif_bas': true},
    );

final ComposantDef _led = ComposantDef(
  'led',
  'LED (avec résistance)',
  'sortie',
  56,
  const [
    BrocheDef('A', 'charge', nom: 'Anode +', requis: true),
    BrocheDef('K', 'charge', nom: 'Cathode −', droite: true, requis: true),
  ],
);

final ComposantDef _ampoule = ComposantDef(
  'ampoule',
  'Ampoule 12 V',
  'sortie',
  56,
  const [
    BrocheDef('B1', 'charge', nom: 'Borne 1', requis: true),
    BrocheDef('B2', 'charge', nom: 'Borne 2', droite: true, requis: true),
  ],
);

final ComposantDef _alim = ComposantDef(
  'alim_12v',
  'Alimentation continue 12 V (DC)',
  'alimentation',
  96,
  const [
    BrocheDef('P', 'v12', nom: '+', droite: true, requis: true),
    BrocheDef('M', 'gnd', nom: '−', droite: true, requis: true),
  ],
  parametresDefaut: const {'tension': 12.0},
);

/// Source alternative des moteurs d'aiguillage Jouef : deux bornes sans
/// polarité, à ne jamais relier au continu ni à la logique.
final ComposantDef _alimAc = ComposantDef(
  'alim_16vac',
  'Alimentation 16 V alternatif (aiguillages)',
  'alimentation',
  96,
  const [
    BrocheDef('AC1', 'ac', nom: '~ 1', droite: true, requis: true),
    BrocheDef('AC2', 'ac', nom: '~ 2', droite: true, requis: true),
  ],
  parametresDefaut: const {'tension': 16.0, 'courant': 'alternatif'},
);

/// Bouton poussoir physique : entre une E/S de la carte et la masse. Son
/// action (params cible / etat) est exécutée par la carte, même sans tablette.
final ComposantDef _bouton = ComposantDef(
  'bouton',
  'Bouton poussoir',
  'entree',
  80,
  const [
    BrocheDef('A', 'contact', nom: '1', requis: true),
    BrocheDef('B', 'contact', nom: '2', droite: true, requis: true),
  ],
  parametresDefaut: const {'cible': null, 'etat': 0},
);

/// V4.6 : détecteur posé sur la voie dans Conception ; câblé comme un bouton.
final ComposantDef _detecteurPoint = ComposantDef(
  'detecteur_point',
  'Détecteur de voie',
  'entree',
  80,
  const [
    BrocheDef('A', 'contact', nom: '1', requis: true),
    BrocheDef('B', 'contact', nom: '2', droite: true, requis: true),
  ],
  parametresDefaut: const {'detecteur': null},
);

/// V5.1 : capteur Hall KY-035 (sortie analogique, environ VCC/2 sans aimant).
final ComposantDef _ky035 = ComposantDef(
  'ky035',
  'Capteur Hall KY-035',
  'entree',
  80,
  const [
    BrocheDef('S', 'passif', nom: 'S (signal)', requis: true),
    BrocheDef('VCC', 'vcc', nom: '+', requis: true),
    BrocheDef('GND', 'gnd', nom: '−', requis: true),
  ],
  parametresDefaut: const {'detecteur': null},
);

/// V4.6 : feu de signalisation à LED (cathode commune, résistances comprises
/// ou à ajouter : 220 à 330 Ω par couleur).
final ComposantDef _feu = ComposantDef(
  'feu_tricolore',
  'Feu 3 couleurs',
  'sortie',
  70,
  const [
    BrocheDef('R', 'charge', nom: 'Rouge', requis: true),
    BrocheDef('O', 'charge', nom: 'Orange', requis: true),
    BrocheDef('V', 'charge', nom: 'Vert', requis: true),
    BrocheDef('K', 'charge', nom: 'Commun −', droite: true, requis: true),
  ],
);

/// V5.4 : passage à niveau : un ou deux servos sur le même signal et deux LED
/// rouges clignotantes (résistances 220 à 330 Ω).
final ComposantDef _passage = ComposantDef(
  'passage_niveau',
  'Passage à niveau (servos + 2 LED)',
  'sortie',
  96,
  const [
    BrocheDef('S', 'logique', nom: 'Signal servos', requis: true),
    BrocheDef('VP', 'vcc', nom: '+5 V servos', requis: true),
    BrocheDef('GND', 'gnd', nom: '− servos', requis: true),
    BrocheDef('L1', 'charge', nom: 'LED 1', droite: true),
    BrocheDef('L2', 'charge', nom: 'LED 2', droite: true),
    BrocheDef('K', 'charge', nom: 'Commun LED −', droite: true),
  ],
  parametresDefaut: const {'passage': null},
);

/// V5.5 : lecteur MP3 DFPlayer Mini (carte microSD) : sortie son pour des
/// écouteurs ou un petit haut-parleur sur SPK/DAC.
final ComposantDef _dfplayer = ComposantDef(
  'dfplayer',
  'Lecteur MP3 (DFPlayer Mini)',
  'sortie',
  96,
  const [
    BrocheDef('TX', 'logique', nom: 'Carte → RX du lecteur (via 1 kΩ)', requis: true),
    BrocheDef('RX', 'logique', nom: 'TX du lecteur → carte', requis: true),
    BrocheDef('VCC', 'vcc', nom: '+5 V', requis: true),
    BrocheDef('GND', 'gnd', nom: '−', requis: true),
  ],
);

/// V4.6 : extension de 8 sorties (registre à décalage 74HC595), chaînable :
/// DOUT vers DATA du suivant, CLK et LATCH en parallèle, OE à la masse et MR
/// au 5 V.
final ComposantDef _ext595 = ComposantDef(
  'ext_74hc595',
  'Extension 8 sorties (74HC595)',
  'extension',
  110,
  [
    const BrocheDef('DATA', 'logique', nom: 'DATA (DS)', requis: true),
    const BrocheDef('CLK', 'logique', nom: 'CLK (SHCP)', requis: true),
    const BrocheDef('LATCH', 'logique', nom: 'LATCH (STCP)', requis: true),
    const BrocheDef('VCC', 'vcc', requis: true),
    const BrocheDef('GND', 'gnd', requis: true),
    for (var i = 0; i < 8; i++) BrocheDef('Q$i', 'logique', droite: true),
    const BrocheDef('DOUT', 'logique', nom: 'DOUT (Q7S)', droite: true),
  ],
);

/// Composants intégrés, dans l'ordre de la palette.
/// Boîtier de commande Jouef : [n] inverseurs. Modèle (à vérifier au
/// multimètre sur le boîtier réel) : un seul fil commun (fil latéral) et, pour
/// chaque inverseur, deux cosses de sortie A / B ; l'inverseur relie le commun
/// à l'une ou à l'autre. 4 inverseurs = 8 cosses + 1 commun.
const int kBoitierMin = 1, kBoitierMax = 8, kBoitierDefaut = 4;

ComposantDef boitierJouef(int n) {
  n = n.clamp(kBoitierMin, kBoitierMax);
  return ComposantDef(
    'boitier_jouef',
    'Boîtier Jouef à $n inverseurs',
    'commande',
    120,
    [
      const BrocheDef('COM', 'contact', nom: 'Commun (fil latéral)', requis: true),
      for (var k = 1; k <= n; k++) ...[
        BrocheDef('T${k}A', 'contact', nom: 'Inter $k · A', droite: true, canal: '$k'),
        BrocheDef('T${k}B', 'contact', nom: 'Inter $k · B', droite: true, canal: '$k'),
      ],
    ],
    parametresDefaut: const {'n': kBoitierDefaut},
  );
}

final List<ComposantDef> kComposantsIntegres = [
  _mega, _uno, _esp32, _l298n, _relais(1), _relais(2), _relais(4), _led, _ampoule, _feu, _passage, _dfplayer, _ext595, _detecteurPoint, _ky035, _bouton,
  boitierJouef(kBoitierDefaut), _alim, _alimAc,
];

final Map<String, ComposantDef> _parType = {for (final d in kComposantsIntegres) d.type: d};

/// Définition d'un composant : intégrée, ou perso (stockée dans l'instance).
ComposantDef? definitionComposant(String type, Map<String, dynamic> params) {
  if (type == 'boitier_jouef') {
    final n = params['n'];
    return boitierJouef(n is num ? n.toInt() : kBoitierDefaut);
  }
  final d = _parType[type];
  if (d != null) return d;
  if (type == 'perso') return composantPerso(params);
  return null;
}

/// Composant perso : params {nom, broches: [{id, nom, type, droite}]}.
ComposantDef composantPerso(Map<String, dynamic> params) {
  final l = params['broches'];
  final broches = <BrocheDef>[];
  final ids = <String>{};
  if (l is List) {
    for (final e in l) {
      if (e is! Map) continue;
      final b = BrocheDef.fromJson(Map<String, dynamic>.from(e));
      if (b.id.isEmpty || !ids.add(b.id)) continue;
      broches.add(b);
    }
  }
  return ComposantDef('perso', '${params['nom'] ?? 'Composant perso'}', 'perso', 90, broches);
}

/// Lit une liste de broches saisie en texte : une par ligne « id : type ».
/// Les broches de type gnd/v12/puissance/vcc vont à gauche par défaut, les
/// autres à droite ; préfixer par « < » ou « > » pour forcer le côté.
List<Map<String, dynamic>> lireBrochesTexte(String texte) {
  final res = <Map<String, dynamic>>[];
  for (final brute in texte.split('\n')) {
    var l = brute.trim();
    if (l.isEmpty) continue;
    bool? droite;
    if (l.startsWith('<')) {
      droite = false;
      l = l.substring(1).trim();
    } else if (l.startsWith('>')) {
      droite = true;
      l = l.substring(1).trim();
    }
    final parties = l.split(':');
    final id = parties.first.trim();
    if (id.isEmpty) continue;
    var type = parties.length > 1 ? parties[1].trim().toLowerCase() : 'passif';
    if (!kTypesBroches.contains(type)) type = 'passif';
    res.add({
      'id': id,
      'nom': id,
      'type': type,
      'droite': droite ?? !(const ['gnd', 'v12', 'puissance', 'vcc', 'v5', 'v3', 'vin', 'ac'].contains(type)),
    });
  }
  return res;
}

String ecrireBrochesTexte(List<BrocheDef> broches) =>
    broches.map((b) => '${b.droite ? '>' : '<'} ${b.id} : ${b.type}').join('\n');
