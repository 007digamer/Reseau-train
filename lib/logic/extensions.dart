// V5.9 : cartes d'extension (Arduino Uno reliés au Mega par une liaison série
// ou I2C) et zones du câblage. Pur calcul : aucune dépendance à l'interface.
import '../model/cablage.dart';
import '../model/layout.dart';
import 'topology.dart';

enum LiaisonExt { uart, i2c }

/// Broches (TX, RX) des ports série matériels d'un Mega.
const Map<int, (int, int)> kSerieMega = {1: (18, 19), 2: (16, 17), 3: (14, 15)};

/// Premières adresses I2C utilisables (0x08) et dernière (0x77).
const int kAdresseMin = 8, kAdresseMax = 119;

bool estExtension(ComposantInstance k) => (k.def?.estCarte ?? false) && k.params['extension'] == true;

LiaisonExt liaisonDe(ComposantInstance k) => k.params['liaison'] == 'i2c' ? LiaisonExt.i2c : LiaisonExt.uart;
int serieDe(ComposantInstance k) => (k.params['serie'] as num?)?.toInt() ?? 2;
int adresseDe(ComposantInstance k) => (k.params['adresse'] as num?)?.toInt() ?? kAdresseMin;

/// Carte principale : la première carte qui n'est pas une extension (celle de
/// [Layout.carteCible] si elle est posée).
ComposantInstance? carteMaitre(Layout l) {
  final cartes = [for (final k in l.cablage.composants) if ((k.def?.estCarte ?? false) && !estExtension(k)) k];
  if (cartes.isEmpty) return null;
  return cartes.firstWhere((k) => k.type == l.carteCible, orElse: () => cartes.first);
}

/// Cartes d'extension, dans l'ordre des identifiants.
List<ComposantInstance> extensionsDe(Layout l) =>
    [for (final k in l.cablage.composants) if (estExtension(k)) k];

/// Prochaine adresse I2C libre.
int prochaineAdresse(Layout l) {
  final prises = {for (final k in extensionsDe(l)) if (liaisonDe(k) == LiaisonExt.i2c) adresseDe(k)};
  var a = kAdresseMin;
  while (prises.contains(a)) {
    a++;
  }
  return a;
}

/// Premier port série matériel du Mega encore libre (hors pont ESP32), ou null.
int? prochaineSerie(Layout l) {
  final prises = {
    if (l.pontEsp32) 1,
    for (final k in extensionsDe(l)) if (liaisonDe(k) == LiaisonExt.uart) serieDe(k),
  };
  for (final n in kSerieMega.keys) {
    if (!prises.contains(n)) return n;
  }
  return null;
}

/// Section du plan où se trouve le rail [rail] (son premier segment).
String? sectionDuRail(Topologie topo, String rail) {
  final prefixe = '$rail/';
  for (final e in topo.sectionParSegment.entries) {
    if (e.key.startsWith(prefixe)) return e.value;
  }
  return null;
}

/// Broches de commande qu'un composant demande à sa carte (estimation haute).
int besoinBroches(ComposantInstance k) {
  final d = k.def;
  if (d == null || d.estCarte) return 0;
  if (d.categorie == 'relais') {
    var n = 0;
    while (d.broche('IN${n + 1}') != null) {
      n++;
    }
    return n;
  }
  return switch (k.type) {
    'l298n' => 6,
    'led' || 'detecteur_point' || 'ky035' || 'bouton' => 1,
    'feu_tricolore' || 'passage_niveau' || 'ext_74hc595' => 3,
    'dfplayer' => 2,
    _ => 0,
  };
}

/// Entrées / sorties qu'une carte peut offrir (estimation : hors USB, liaisons et I2C).
int capaciteBroches(ComposantInstance carte, Layout l) {
  switch (carte.type) {
    case 'arduino_uno':
      // D2 à D13 et A0 à A5 ; les liaisons série (D0 / D1) ne comptent pas ; I2C = A4 / A5.
      final i2c = estExtension(carte) && liaisonDe(carte) == LiaisonExt.i2c;
      return 18 - (i2c ? 2 : 0);
    case 'arduino_mega':
      final exts = extensionsDe(l);
      final uart = exts.where((k) => liaisonDe(k) == LiaisonExt.uart).length + (l.pontEsp32 ? 1 : 0);
      final i2c = exts.any((k) => liaisonDe(k) == LiaisonExt.i2c);
      return 68 - 2 * uart - (i2c ? 2 : 0);
    default:
      return 20;
  }
}

/// Composants posés dans la zone [z] (centre dans son rectangle), cartes exclues.
List<ComposantInstance> composantsDeZone(Cablage cab, ZoneCablage z) =>
    [for (final k in cab.composants) if (!(k.def?.estCarte ?? false) && cab.zoneDe(k)?.id == z.id) k];

/// Cartes posées dans la zone [z].
List<ComposantInstance> cartesDeZone(Cablage cab, ZoneCablage z) =>
    [for (final k in cab.composants) if ((k.def?.estCarte ?? false) && cab.zoneDe(k)?.id == z.id) k];

/// Problèmes et avertissements sur les extensions et les zones.
List<String> problemesExtensions(Layout l) {
  final res = <String>[];
  final cab = l.cablage;
  final exts = extensionsDe(l);
  final hub = carteMaitre(l);
  if (exts.isNotEmpty && hub == null) {
    res.add('Extensions : aucune carte principale (Mega) dans le câblage.');
  }
  final uart = <int, String>{};
  final i2c = <int, String>{};
  for (final k in exts) {
    if (k.type != 'arduino_uno' && k.type != 'arduino_mega') {
      res.add('${k.nom} : seule une carte Arduino (Uno ou Mega) peut servir d\'extension.');
    }
    if (liaisonDe(k) == LiaisonExt.uart) {
      if (hub != null && hub.type != 'arduino_mega') {
        res.add('${k.nom} : une liaison série d\'extension demande un Mega comme carte principale '
            '(un Uno n\'a qu\'un port série) ; utiliser I2C.');
      }
      final n = serieDe(k);
      if (!kSerieMega.containsKey(n)) {
        res.add('${k.nom} : le port série $n n\'existe pas (Serial1 à Serial3).');
      } else if (n == 1 && l.pontEsp32) {
        res.add('${k.nom} : Serial1 est déjà pris par le pont ESP32 ; choisir Serial2 ou Serial3.');
      }
      final autre = uart[n];
      if (autre != null) {
        res.add('${k.nom} et $autre : même port série (Serial$n).');
      } else {
        uart[n] = k.nom;
      }
    } else {
      final a = adresseDe(k);
      if (a < kAdresseMin || a > kAdresseMax) {
        res.add('${k.nom} : adresse I2C $a hors de $kAdresseMin à $kAdresseMax.');
      }
      if (a == 0x24) res.add('${k.nom} : adresse 36 (0x24) = lecteur NFC PN532 ; en choisir une autre.');
      final autre = i2c[a];
      if (autre != null) {
        res.add('${k.nom} et $autre : même adresse I2C ($a).');
      } else {
        i2c[a] = k.nom;
      }
    }
    if (cab.zoneDe(k) == null && cab.zones.isNotEmpty) {
      res.add('${k.nom} : placer cette carte dans une zone du câblage pour qu\'elle reçoive des composants.');
    }
  }
  for (final z in cab.zones) {
    final cartes = cartesDeZone(cab, z);
    final besoin = composantsDeZone(cab, z).fold<int>(0, (n, k) => n + besoinBroches(k));
    if (cartes.isEmpty) {
      if (besoin > 0 && exts.isNotEmpty) {
        res.add('Zone « ${z.nom} » : aucune carte dedans ; ses composants seront câblés par la carte principale.');
      }
      continue;
    }
    final capacite = cartes.fold<int>(0, (n, k) => n + capaciteBroches(k, l));
    if (besoin > capacite) {
      res.add('Zone « ${z.nom} » : environ $besoin broches demandées pour $capacite disponibles '
          '(${cartes.map((k) => k.nom).join(', ')}). Ajouter une carte dans la zone ou alléger la zone.');
    }
  }
  for (final k in exts) {
    final z = cab.zoneDe(k);
    if (z == null) continue;
    for (final autre in cab.zones) {
      if (autre.id != z.id && autre.sections.intersection(z.sections).isNotEmpty) {
        res.add('Zones « ${z.nom} » et « ${autre.nom} » : mêmes sections ; seule la première carte les câblera.');
        break;
      }
    }
  }
  return res;
}
