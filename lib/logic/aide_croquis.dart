// V5.6 : aide du dialogue « Croquis de pilotage » : explication de chaque
// réglage, tableaux de câblage déduits des réglages, guide de téléversement et
// dépannage. Tout est calculé ici (sans interface) pour être testé.
import '../model/options_croquis.dart';
import 'firmware.dart';
import 'guide_nfc.dart';

class AideOption {
  final String titre, texte;
  const AideOption(this.titre, this.texte);
}

/// Explication de chaque réglage, par clé (utilisée par les icônes ⓘ).
const Map<String, AideOption> kAideOptions = {
  'carte': AideOption('Carte du câblage',
      'Carte posée dans l\'onglet Câblage dont le croquis reprend les broches. Utile seulement si le plan en contient plusieurs.'),
  'cible': AideOption('Carte cible',
      'Carte sur laquelle vous téléversez. « Carte du câblage » suit le plan ; en choisir une autre vérifie que les broches '
          'existent sur elle (PWM de l\'Uno, GPIO de l\'ESP32…) et signale ce qui ne convient pas.'),
  'nfc': AideOption('Lecteur NFC PN532',
      'Ajoute au croquis la lecture des tags : l\'application reçoit « UID:… » quand un train est posé sur le lecteur, '
          'et « LIBRE » quand il part. Le module se branche en I2C.'),
  'pont': AideOption('Wi-Fi par pont ESP32',
      'Pour un Uno ou un Mega sans Wi-Fi : un ESP32 branché sur le port série relaie les lignes entre la tablette (Wi-Fi) et l\'Arduino. '
          'Les composants restent sur l\'Arduino ; l\'ESP32 reçoit son propre croquis.'),
  'nfcSurEsp': AideOption('PN532 sur l\'ESP32',
      'Le lecteur est branché sur l\'ESP32 du pont au lieu de l\'Arduino. L\'ESP32 envoie lui-même les tags à l\'application en Wi-Fi : '
          'l\'Arduino garde ses broches et son temps pour les rails. Recommandé : la lecture NFC bloque quelques dizaines de millisecondes.'),
  'modeWifi': AideOption('Mode Wi-Fi',
      '« Point d\'accès » : la carte crée le réseau (adresse 192.168.4.1), il n\'y a rien d\'autre à configurer. '
          '« Box » : la carte rejoint votre Wi-Fi 2,4 GHz ; sans réponse en 15 s elle crée quand même le réseau « Reseaux ». '
          'En mode Box, saisissez l\'adresse de la carte dans l\'application (Pilotage › hôte).'),
  'ssid': AideOption('Nom du réseau',
      'Point d\'accès : nom du réseau créé par la carte. Box : nom de votre box (sensible aux majuscules). 1 à 32 caractères.'),
  'cle': AideOption('Mot de passe Wi-Fi',
      'Point d\'accès : mot de passe à saisir sur la tablette. Box : mot de passe de la box. 8 à 63 caractères.'),
  'port': AideOption('Port TCP',
      'Port d\'écoute de la carte (3333 par défaut). Si vous le changez, mettez le même dans l\'application (Pilotage ou NFC › Avancé).'),
  'ipFixe': AideOption('IP fixe (mode Box)',
      'Adresse imposée à la carte, hors de la plage distribuée par la box (par exemple 192.168.1.50). Vide : adresse automatique, '
          'affichée au démarrage par le message « DBG WIFI adresse… ». Indiquez aussi la passerelle (l\'adresse de la box).'),
  'impulsionMs': AideOption('Impulsion d\'aiguillage',
      'Durée de l\'impulsion 16 V sur la bobine (200 ms). Trop courte : l\'aiguille ne bascule pas. Trop longue : la bobine chauffe. '
          'Si le relais claque mais que l\'aiguille reste, essayez 300 à 400 ms.'),
  'reposMs': AideOption('Repos entre aiguillages',
      'Pause entre deux impulsions successives (150 ms), le temps que l\'alimentation 16 V se recharge. À augmenter si l\'alimentation faiblit '
          'quand plusieurs aiguillages se suivent.'),
  'chienMs': AideOption('Chien de garde',
      'Sans nouvelle de l\'application pendant ce délai (5 s par défaut), la carte coupe la traction : sécurité si la tablette s\'éteint ou si le Wi-Fi tombe. '
          'À allonger seulement si la liaison est lente.'),
  'debit': AideOption('Débit série',
      'Vitesse de la liaison USB (et du pont ESP32 ↔ Arduino). 115200 bauds par défaut. Si vous choisissez 9600, réglez la même valeur '
          'dans l\'application (NFC › Avancé › Liaison).'),
  'boutons': AideOption('Boutons physiques', 'Les boutons du plan commandent leur aiguillage, relais ou lumière sans la tablette.'),
  'lumieres': AideOption('Lumières', 'Interrupteur général et lampes commandés par l\'application.'),
  'feux': AideOption('Feux tricolores', 'Feux de signalisation (broches directes ou extension 74HC595).'),
  'passages': AideOption('Passages à niveau', 'Servos des barrières et LED clignotantes.'),
  'detecteurs': AideOption('Détecteurs (ILS, Hall)',
      'Remontent à l\'application le passage des trains. Sans eux, la position réelle des trains, le mode auto et les passages à niveau ne fonctionnent plus.'),
  'son': AideOption('Lecteur MP3', 'Sons joués par le lecteur DFPlayer Mini de la carte (si le plan en contient un).'),
  'unSeulRelais': AideOption('Un seul relais à la fois',
      'Avant de coller un relais (aiguillage, relais libre, lampe sur relais, section), la carte coupe les autres. Une section alimentée par relais s\'arrête donc quand un autre relais colle. Téléverser à nouveau après un changement.'),
  'debogage': AideOption('Messages de débogage',
      'La carte renvoie « DBG BOBINE ON/OFF… » à chaque impulsion : utile pour vérifier un aiguillage dans la fenêtre de débogage. Désactivez-les pour alléger la liaison.'),
  'sda': AideOption('SDA (I2C)', 'Données I2C. Fixe sur Uno (A4) et Mega (20) ; réglable sur l\'ESP32 (21 par défaut).'),
  'scl': AideOption('SCL (I2C)', 'Horloge I2C. Fixe sur Uno (A5) et Mega (21) ; réglable sur l\'ESP32 (22 par défaut).'),
  'irq': AideOption('IRQ', 'Signal « prêt » du PN532. Une broche libre : D2 (Uno, Mega) ou GPIO4 (ESP32) par défaut.'),
  'reset': AideOption('RSTO',
      'Broche de remise à zéro du PN532. Une broche libre : D4 (Uno, Mega) ou GPIO13 (ESP32) par défaut. Un fil mal fixé ici empêche toute lecture.'),
  'scanMs': AideOption('Pause entre lectures', 'Temps d\'attente entre deux interrogations du lecteur (20 ms). Plus long : moins de charge, réaction plus lente.'),
  'delaiLecture': AideOption('Attente d\'un tag',
      'Temps pendant lequel chaque lecture attend un tag. 500 ms sur la carte principale, 100 ms sur le pont ESP32 (la lecture bloque le relais des lignes).'),
  'absences': AideOption('Lectures vides avant « LIBRE »',
      'Nombre de lectures sans tag avant d\'annoncer que le train est parti (3). Plus haut : plus tolérant aux lectures ratées, mais plus lent à libérer.'),
};

class BlocCablage {
  final String titre;
  final List<List<String>> lignes; // la première ligne est l'en-tête
  final List<String> notes;
  const BlocCablage(this.titre, this.lignes, [this.notes = const []]);
}

/// Câblage propre aux réglages du croquis : lecteur PN532, pont ESP32 et
/// paramètres de connexion de l'application. Les autres fils (relais,
/// L298N…) sont dans l'assistant de montage du plan.
///
/// [typeCarte] : carte qui porte les composants ; [nfcSurCarte] : PN532 sur
/// elle ; [pont] : pont ESP32 ; [nfcSurPont] : PN532 sur l'ESP32 du pont.
List<BlocCablage> blocsCablage(OptionsCroquis op,
    {required String typeCarte, bool nfcSurCarte = false, bool pont = false, bool nfcSurPont = false}) {
  final r = <BlocCablage>[];
  void pn532(String carte) {
    final lignes = cablagePn532(carte, broches: brochesNfcAvec(carte, op));
    r.add(BlocCablage('Lecteur PN532 → ${nomCarte(carte)}', [
      ['PN532', nomCarte(carte), 'Niveau'],
      for (final l in lignes) [l.module, l.carte, l.niveau],
    ], [
      'Interrupteurs du module V3 : I2C = 1 ON, 2 OFF (carte hors tension). Fils soudés ou bien serrés : un fil maintenu seulement par pression suffit à rendre le lecteur muet.',
      if (carte == 'esp32') 'Alimenter le PN532 en 3,3 V : les entrées de l\'ESP32 ne tolèrent pas 5 V.',
    ]));
  }

  final esp = typeCarte == 'esp32';
  if (nfcSurCarte) pn532(typeCarte);
  if (pont && !esp) {
    final uno = typeCarte == 'arduino_uno';
    r.add(BlocCablage('Pont ESP32 ↔ ${nomCarte(typeCarte)}', [
      ['Signal', 'De', 'Vers', 'Remarque'],
      ['Commandes', 'ESP32 GPIO17 (TX2)', uno ? 'Uno D0 (RX)' : 'Mega 19 (RX1)', '3,3 V lu comme 1 par l\'Arduino : direct'],
      ['Réponses', uno ? 'Uno D1 (TX)' : 'Mega 18 (TX1)', 'ESP32 GPIO16 (RX2)', 'diviseur 1 kΩ / 2 kΩ obligatoire (5 V → 3,3 V)'],
      ['Masse', 'GND ESP32', 'GND Arduino', 'masse commune'],
      if (!uno) ...[
        ['Mise à jour Wi-Fi', 'ESP32 GPIO18', 'Mega 0 (RX0)', 'diode 1N4148 (bague côté ESP32) + 10 kΩ entre RX0 et 5 V'],
        ['Mise à jour Wi-Fi', 'Mega 1 (TX0)', 'ESP32 GPIO19', 'diviseur 1 kΩ / 2 kΩ obligatoire'],
        ['Redémarrage', 'ESP32 GPIO23', 'Mega RESET', 'diode 1N4148, bague côté ESP32'],
      ],
    ], [
      'Diviseur : TX Arduino — 1 kΩ — point de mesure (vers GPIO16) — 2 kΩ — GND.',
      if (uno) 'Uno : débrancher D0 et D1 pour téléverser son croquis.',
      'Même débit des deux côtés : ${op.debit} bauds.',
    ]));
    if (nfcSurPont) pn532('esp32');
  }
  final ap = !op.station;
  r.add(BlocCablage('Connexion de l\'application', [
    ['Réglage', 'Valeur'],
    ['Réseau Wi-Fi', op.ssid],
    ['Mot de passe', op.cle],
    ['Adresse (hôte)', ap ? '192.168.4.1' : (op.ipFixe.isEmpty ? 'affichée au démarrage (USB, message DBG WIFI)' : op.ipFixe)],
    ['Port', '${op.port}'],
    ['Liaison USB', '${op.debit} bauds'],
  ], [
    if (!ap) 'Mode Box : si la box ne répond pas en 15 s, la carte crée le réseau « Reseaux » (mot de passe « trains1234 », adresse 192.168.4.1).',
    if (op.port != 3333) 'Port modifié : le saisir aussi dans l\'application.',
  ]));
  return r;
}

/// Bibliothèques et paquets à installer dans l'IDE Arduino.
List<String> bibliothequesCroquis(String typeCarte, {bool nfc = false, bool pont = false}) => [
      if (nfc || pont || typeCarte == 'esp32') ...[
        if (typeCarte == 'esp32' || pont)
          'Paquet de cartes « esp32 » d\'Espressif, version 3.0 ou plus (Gestionnaire de cartes). Adresse du fichier d\'index : '
              'https://espressif.github.io/arduino-esp32/package_esp32_index.json',
        if (nfc) '« Adafruit PN532 » et « Adafruit BusIO » (Gestionnaire de bibliothèques).',
      ],
      if (typeCarte != 'esp32') 'Aucune autre bibliothèque : Wire et SoftwareSerial sont fournies avec l\'IDE.',
    ];

/// Étapes de téléversement pour une carte [typeCarte].
List<String> guideTeleversement(String typeCarte,
    {bool pont = false, bool nfc = false, bool nfcSurPont = false, int debit = 115200}) {
  final carte = switch (typeCarte) {
    'arduino_uno' => 'Outils › Type de carte › Arduino AVR Boards › Arduino Uno',
    'arduino_mega' => 'Outils › Type de carte › Arduino AVR Boards › Arduino Mega or Mega 2560, puis Processeur ATmega2560',
    'esp32' => 'Outils › Type de carte › esp32 › ESP32 Dev Module',
    _ => 'le type de carte correspondant à la vôtre',
  };
  return [
    'Installer l\'IDE Arduino (arduino.cc) et ouvrir un nouveau croquis vide.',
    ...bibliothequesCroquis(typeCarte, nfc: nfc, pont: false),
    'Copier tout le code (bouton Copier) et le coller à la place du contenu du croquis, ou ouvrir le fichier enregistré.',
    'Choisir la carte : $carte.',
    'Brancher la carte en USB et choisir son port dans Outils › Port.',
    if (typeCarte == 'esp32') 'Si « Connecting… » reste affiché pendant le téléversement : maintenir le bouton BOOT de l\'ESP32 jusqu\'au début du transfert. Windows : installer le pilote CP2102.',
    if (pont && typeCarte == 'arduino_uno') 'Uno avec pont : débrancher les fils D0 et D1 avant de téléverser, les rebrancher après.',
    'Cliquer sur Téléverser (flèche). Le message « PRET Reseaux 3 » apparaît dans le moniteur série à $debit bauds.',
    if (pont) 'Recommencer avec « Croquis ESP32 » (carte ESP32 Dev Module)${nfcSurPont ? ', qui porte aussi le lecteur PN532' : ''}.',
  ];
}

class Depannage {
  final String symptome;
  final List<String> pistes;
  const Depannage(this.symptome, this.pistes);
}

const List<Depannage> kDepannage = [
  Depannage('« PN532 introuvable » ou lecteur muet', [
    'Vérifier SDA, SCL, VCC et GND, puis IRQ et RSTO : les fils doivent être soudés ou fermement serrés.',
    'Module V3 : interrupteurs en mode I2C (1 ON, 2 OFF), réglés hors tension.',
    'ESP32 : alimenter en 3,3 V ; Uno ou Mega : 5 V.',
    'Tester avec « Lecteur seul » (NFC › Avancé) avant le croquis complet.',
  ]),
  Depannage('« OK : PN532 » mais aucun tag détecté', [
    'IRQ et RSTO inversées ou sur d\'autres broches que celles du croquis : comparer avec l\'onglet Câblage.',
    'Un fil de RSTO ou d\'IRQ mal fixé donne un lecteur « vivant » sans lecture.',
    'Essayer une attente de tag plus longue (réglage avancé) et poser le tag à plat sur l\'antenne.',
  ]),
  Depannage('Le réseau Wi-Fi n\'apparaît pas', [
    'Mot de passe de 8 caractères minimum.',
    'Paquet de cartes « esp32 » en version 3.0 ou plus (sinon erreur de compilation).',
    'Mode Box : la box doit émettre en 2,4 GHz ; sans réponse en 15 s, la carte crée le réseau « Reseaux ».',
  ]),
  Depannage('Connecté au Wi-Fi mais l\'application n\'avance pas', [
    'Adresse (192.168.4.1 en point d\'accès) et port identiques dans l\'application.',
    'Android peut quitter un réseau sans Internet : garder le Wi-Fi de la carte connecté, données mobiles coupées.',
    'Mode Box : lire l\'adresse affichée au démarrage (« DBG WIFI adresse »), ou fixer une IP.',
  ]),
  Depannage('Rien ne passe par le pont ESP32', [
    'TX et RX croisés : TX de l\'ESP32 vers RX de l\'Arduino, et inversement.',
    'Masse commune et diviseur 1 kΩ / 2 kΩ sur la ligne Arduino → ESP32.',
    'Même débit sur les deux croquis. Uno : D0 / D1 libres (rien d\'autre branché dessus).',
  ]),
  Depannage('Le relais claque mais l\'aiguille ne bascule pas', [
    'Allonger l\'impulsion à 300–400 ms (réglage avancé).',
    'Vérifier le 16 V alternatif et, si plusieurs aiguillages se suivent, allonger le repos.',
  ]),
  Depannage('La traction se coupe toute seule', [
    '« application muette » : la liaison a perdu plus que le délai du chien de garde (5 s par défaut). Vérifier le Wi-Fi ou le câble ; allonger le chien de garde en dernier recours.',
  ]),
  Depannage('Erreur à la compilation', [
    '« Adafruit_PN532.h introuvable » : installer « Adafruit PN532 » et « Adafruit BusIO ».',
    '« WiFiServer::accept » ou « analogWrite » : paquet « esp32 » trop ancien (3.0 minimum).',
    'Mémoire insuffisante sur Uno : retirer des fonctions (réglages avancés) ou passer à un Mega.',
  ]),
  Depannage('Le téléversement échoue', [
    'ESP32 : maintenir BOOT pendant « Connecting… » ; câble USB de données (pas seulement de charge) ; pilote CP2102.',
    'Uno avec pont : débrancher D0 et D1.',
    'Mauvais port ou mauvaise carte dans le menu Outils.',
  ]),
];
