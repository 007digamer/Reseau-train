// Croquis « pilotage » de la carte : exécute les commandes de l'application
// (voir protocole.dart) sur le matériel déduit du câblage, gère les boutons
// physiques sans la tablette et, en option, le lecteur NFC PN532.
//
// Sécurités : les bobines d'aiguillage ne reçoivent que des impulsions
// brèves, une à la fois ; sans nouvelle de l'application pendant 3 s, la
// traction est coupée.
import 'montage.dart';
import '../model/automatismes.dart';
import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/layout.dart';
import '../model/options_croquis.dart';
import '../model/track_def.dart';
import 'arduino_codegen.dart';
import 'extensions.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

const int kImpulsionMs = 200;

/// V6.4 : pause entre la coupure d'un relais et le collage du suivant.
const int kPauseRelaisMs = 50;
const int kChienDeGardeMs = 3000;

/// Broches du PN532 (I2C) par type de carte : SDA, SCL, IRQ, RSTO.
class BrochesNfc {
  final int sda, scl, irq, reset;
  const BrochesNfc(this.sda, this.scl, this.irq, this.reset);
}

BrochesNfc brochesNfc(String typeCarte) => switch (typeCarte) {
      'esp32' => const BrochesNfc(21, 22, 4, 13),
      'arduino_mega' => const BrochesNfc(20, 21, 2, 4),
      _ => const BrochesNfc(18, 19, 2, 4), // Uno : SDA = A4, SCL = A5
    };

/// Broches du PN532 pour [typeCarte] avec les réglages de [op] : SDA et SCL ne
/// se déplacent que sur l'ESP32 (I2C matériel fixe sur Uno et Mega).
BrochesNfc brochesNfcAvec(String typeCarte, OptionsCroquis op) {
  final d = brochesNfc(typeCarte);
  final esp = typeCarte == 'esp32';
  return BrochesNfc(esp ? op.sda ?? d.sda : d.sda, esp ? op.scl ?? d.scl : d.scl, op.irq ?? d.irq, op.reset ?? d.reset);
}

/// Pourquoi ces broches de PN532 ne conviennent pas à [typeCarte] (vide : elles conviennent).
/// [reservees] : broches déjà prises ailleurs (liaison série du pont, par exemple).
List<String> problemesBrochesNfc(String typeCarte, BrochesNfc b, {Map<int, String> reservees = const {}}) {
  final r = <String>[];
  final noms = [('SDA', b.sda), ('SCL', b.scl), ('IRQ', b.irq), ('RSTO', b.reset)];
  final vus = <int, String>{};
  for (final (nom, n) in noms) {
    final avant = vus[n];
    if (avant != null) r.add('Lecteur NFC : $avant et $nom sur la même broche ($n).');
    vus[n] = nom;
    if (reservees[n] != null) r.add('Lecteur NFC : $nom (broche $n) est prise par ${reservees[n]}.');
    if (typeCarte == 'esp32') {
      if (!kGpioEsp32.contains(n)) r.add('Lecteur NFC : $nom sur GPIO$n, absent ou réservé sur l\'ESP32 DevKit.');
    } else if (n <= 1) {
      r.add('Lecteur NFC : $nom sur la broche $n, réservée à la liaison série USB.');
    } else if (typeCarte == 'arduino_uno' && n > 19) {
      r.add('Lecteur NFC : $nom sur la broche $n, absente de l\'Arduino Uno.');
    } else if (typeCarte == 'arduino_mega' && n > 69) {
      r.add('Lecteur NFC : $nom sur la broche $n, absente de l\'Arduino Mega.');
    }
  }
  return r;
}

String _chaine(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

/// Sorties d'aiguillages et de sections : elles ne sont jamais commandables
/// comme de simples relais ou lampes (une bobine maintenue brûlerait).
Set<String> brochesReservees(Materiel m) => {
      for (final v in m.aiguillages.values)
        for (final s in v)
          if (s?.pin != null) s!.pin.toString(),
      for (final s in m.sections.values) ...[
        if (s.relais != null) s.relais.toString(),
        if (s.in1 != null) s.in1.toString(),
        if (s.in2 != null) s.in2.toString(),
        if (s.en != null) s.en.toString(),
      ],
    };

/// Relais (« K1/2 ») pilotables à la main.
Map<String, Sortie> relaisLibres(Materiel m) {
  final res = brochesReservees(m);
  return {
    for (final k in m.relais.entries)
      for (final v in k.value.entries)
        if (!res.contains(v.value.pin.toString()) && !m.voiesAiguillage.contains('${k.key}/${v.key}'))
          '${k.key}/${v.key}': v.value,
  };
}

/// Lampes pilotables.
Map<String, Sortie> lumieresLibres(Materiel m) {
  final res = brochesReservees(m);
  return {
    for (final e in m.lumieres.entries)
      if (e.value.pin != null && !res.contains(e.value.pin.toString())) e.key: e.value,
  };
}

CodeArduino genererFirmware(Layout l, DefResolver def, Topologie topo,
    {String? carte,
    String? cible,
    bool nfc = false,
    bool pont = false,
    String? ssid,
    String? motDePasse,
    OptionsCroquis? opt}) {
  final op = opt ?? l.croquis;
  final wifiNom = ssid ?? op.ssid, wifiCle = motDePasse ?? op.cle;
  ComposantInstance? k = carte == null ? carteMaitre(l) : l.cablage.composant(carte);
  for (final c in l.cablage.composants) {
    if (k == null && (c.def?.estCarte ?? false)) k = c;
  }
  final warn = <String>[];
  final typeCable = k?.type ?? 'arduino_mega';
  // V3.2 : carte visée (choisie par l'utilisateur) ; par défaut, celle du câblage.
  final type = cible == null || cible == 'auto' ? typeCable : cible;
  final esp = type == 'esp32';
  final incompat = <String>[];
  if (k == null) warn.add('Aucune carte dans le câblage : croquis vide pour un Mega.');
  if (type != typeCable && k != null) {
    warn.add('Le câblage utilise « ${nomCarte(typeCable)} » mais le croquis vise « ${nomCarte(type)} » : vérifiez la correspondance des broches.');
  }
  final m = deduireMateriel(l, def, topo, carte: k?.id);
  // V5.6 : fonctions retirées du croquis (avec un avertissement si le plan les utilise).
  void sans(bool garde, int n, String quoi, String consequence) {
    if (!garde && n > 0) warn.add('Retiré du croquis : $quoi ($n dans le plan) — $consequence');
  }

  sans(op.boutons, m.boutons.length, 'Boutons physiques', 'ils ne feront rien.');
  sans(op.lumieres, m.lumieres.length, 'Lumières', 'elles ne s\'allumeront pas.');
  sans(op.feux, m.feux.length, 'Feux', 'ils restent éteints.');
  sans(op.passages, m.passages.length, 'Passages à niveau', 'barrières et feux inactifs.');
  sans(op.detecteurs, m.detecteurs.length, 'Détecteurs', 'l\'application ne recevra plus aucun passage de train.');
  sans(op.son, m.dfTx != null ? 1 : 0, 'Lecteur MP3', 'aucun son depuis la carte.');
  if (!op.boutons) m.boutons.clear();
  if (!op.lumieres) m.lumieres.clear();
  if (!op.feux) m.feux.clear();
  if (!op.passages) m.passages.clear();
  if (!op.detecteurs) {
    m.detecteurs.clear();
    m.detecteursHall.clear();
  }
  if (!op.son) {
    m.dfTx = null;
    m.dfRx = null;
  }
  final relais = relaisLibres(m), lumieres = lumieresLibres(m);
  final aigs = m.aiguillages.keys.toList();
  final secs = m.sections.keys.toList();
  final plaques = m.plaques.keys.toList();
  final detecteurs = m.detecteurs.keys.toList();
  final feux = m.feux.keys.toList();
  final reg = m.registres;
  final pns = m.passages.keys.toList(); // V5.4
  // Pont ESP32 : un Mega le relie à Serial1 ; un Uno n'a que Serial (0 / 1).
  final pontSerie1 = pont && type == 'arduino_mega';
  // V5.9 : rôle de la carte dans un ensemble Mega + Uno.
  final exts = extensionsDe(l);
  final estExt = k != null && estExtension(k);
  final estMaitre = k != null && !estExt && exts.isNotEmpty;
  final extI2c = estExt && liaisonDe(k) == LiaisonExt.i2c;
  final extUart = estExt && !extI2c;
  // Liaisons du maître : seuls un Mega a plusieurs ports série.
  final liensUart = [
    if (estMaitre && type == 'arduino_mega')
      for (final e in exts)
        if (liaisonDe(e) == LiaisonExt.uart && kSerieMega.containsKey(serieDe(e))) e
  ];
  final liensI2c = [if (estMaitre) for (final e in exts) if (liaisonDe(e) == LiaisonExt.i2c) e];

  // Contrôles de broches.
  final utilisees = <int, String>{};
  void utilise(PinCarte? p, String quoi, {bool sortie = true, bool pwm = false}) {
    if (p == null) return;
    utilisees[p.numero] = quoi;
    final pbl = problemeBrocheCible(type, p, pwm: pwm);
    if (pbl != null) incompat.add('${p.broche} ($quoi) : $pbl');
    if (esp) {
      if (sortie && kGpioEntreeSeuleEsp32.contains(p.numero)) {
        warn.add('GPIO${p.numero} ($quoi) est une entrée seule de l\'ESP32 : choisir une autre broche.');
      }
      final note = kNotesGpioEsp32[p.numero];
      if (note != null && p.numero != 21 && p.numero != 22) warn.add('GPIO${p.numero} ($quoi) : $note.');
    }
    if (!esp && p.numero <= 1) warn.add('Broche ${p.broche} ($quoi) réservée à la liaison série USB.');
  }

  for (final a in aigs) {
    for (final s in m.aiguillages[a]!) {
      utilise(s?.pin, 'aiguillage $a');
      utilise(s?.pin2, 'aiguillage $a');
      utilise(s?.en, 'aiguillage $a');
    }
  }
  for (final s in m.sections.values) {
    for (final p in [s.in1, s.in2, s.en, s.relais]) {
      // La vitesse demande la PWM : sur ENx, ou sur IN1/IN2 si ENx est strappé.
      final pwm = s.type == TypeSortie.l298n && (s.en != null ? p == s.en : (p == s.in1 || p == s.in2));
      utilise(p, 'section ${s.sectionId}', pwm: pwm);
    }
  }
  for (final e in relais.entries) {
    utilise(e.value.pin, 'relais ${e.key}');
  }
  for (final e in lumieres.entries) {
    utilise(e.value.pin, 'lampe ${e.key}');
  }
  for (final p in m.plaques.values) {
    for (final x in [p.in1, p.in2, p.en]) {
      utilise(x, 'plaque ${p.railId}', pwm: false);
    }
  }
  for (final e in m.boutons.entries) {
    utilise(e.value, 'bouton ${e.key}', sortie: false);
    if (esp && const {34, 35, 36, 39}.contains(e.value.numero)) {
      warn.add('Bouton ${e.key} sur GPIO${e.value.numero} : pas de résistance interne, en ajouter une (10 kΩ vers 3,3 V).');
    }
  }
  for (final e in m.detecteurs.entries) {
    utilise(e.value, 'détecteur ${e.key}', sortie: false);
    if (!m.detecteursHall.contains(e.key)) continue;
    final n = e.value.numero;
    final analogique = switch (type) {
      'arduino_uno' => n >= 14 && n <= 19,
      'arduino_mega' => n >= 54 && n <= 69,
      'esp32' => n >= 32 && n <= 39,
      _ => true,
    };
    if (!analogique) {
      incompat.add('${e.value.broche} (KY-035 ${e.key}) : pas une entrée analogique'
          '${esp ? ' utilisable avec le Wi-Fi (GPIO 32 à 39)' : ''}.');
    }
  }
  for (final e in m.feux.entries) {
    for (final s in e.value) {
      utilise(s?.pin, 'feu ${e.key}');
    }
  }
  if (reg != null && feux.isNotEmpty) {
    for (final p in [reg.data, reg.clk, reg.latch]) {
      utilise(p, 'extension 74HC595');
    }
  }
  for (final e in m.passages.entries) {
    utilise(e.value.servo, 'servo du passage ${e.key}');
    utilise(e.value.led1, 'LED du passage ${e.key}');
    utilise(e.value.led2, 'LED du passage ${e.key}');
  }
  final df = m.dfTx != null && m.dfRx != null;
  if (df) {
    utilise(m.dfTx, 'lecteur MP3');
    utilise(m.dfRx, 'lecteur MP3', sortie: false);
    if (type == 'arduino_mega' && !{10, 11, 12, 13, 14, 15, 50, 51, 52, 53, 62, 63, 64, 65, 66, 67, 68, 69}.contains(m.dfRx!.numero)) {
      incompat.add('Lecteur MP3 : sur un Mega, la broche ${m.dfRx!.broche} ne peut pas recevoir (SoftwareSerial) : '
          'utiliser 10 à 15, 50 à 53 ou A8 à A15.');
    }
  }
  if (pontSerie1) {
    for (final n in [18, 19]) {
      if (utilisees.containsKey(n)) incompat.add('Broche $n (${utilisees[n]}) prise par le pont ESP32 (Serial1 du Mega).');
    }
  }
  if (estMaitre) {
    for (final e in exts) {
      if (liaisonDe(e) == LiaisonExt.uart && type != 'arduino_mega') {
        incompat.add('${e.nom} : liaison série impossible, ${nomCarte(type)} n\'a qu\'un port série ; utiliser I2C.');
      }
    }
    for (final e in liensUart) {
      final sp = kSerieMega[serieDe(e)]!;
      for (final n in [sp.$1, sp.$2]) {
        if (utilisees.containsKey(n)) {
          incompat.add('Broche $n (${utilisees[n]}) prise par la liaison Serial${serieDe(e)} vers ${e.nom}.');
        }
      }
      if (serieDe(e) == 1 && pontSerie1) incompat.add('Serial1 sert déjà au pont ESP32 : ${e.nom} doit utiliser Serial2 ou Serial3.');
    }
    if (liensI2c.isNotEmpty) {
      final sda = type == 'arduino_mega' ? 20 : 18, scl = type == 'arduino_mega' ? 21 : 19;
      for (final n in [sda, scl]) {
        if (utilisees.containsKey(n)) incompat.add('Broche $n (${utilisees[n]}) prise par le bus I2C vers les extensions.');
      }
    }
  }
  if (extI2c) {
    for (final n in type == 'arduino_mega' ? [20, 21] : [18, 19]) {
      if (utilisees.containsKey(n)) incompat.add('Broche $n (${utilisees[n]}) prise par le bus I2C vers la carte principale.');
    }
  }
  // Liaison Wi-Fi demandée sur une carte qui n'en a pas.
  final itf = l.interfaces.where((i) => i.id == k?.params['interface']);
  if (itf.isNotEmpty && itf.first.liaison == 'wifi' && !esp && !pont) {
    incompat.add('La liaison Wi-Fi de « ${itf.first.nom} » n\'est gérée que par l\'ESP32 : ${nomCarte(type)} n\'a pas de Wi-Fi (liaison USB uniquement).');
  }
  if (nfc && type == 'autre') incompat.add('Lecteur NFC : les broches I2C d\'une carte « autre » sont inconnues.');
  final bn = brochesNfcAvec(type, op);
  if (nfc) {
    incompat.addAll(problemesBrochesNfc(type, bn, reservees: {
      if (pontSerie1) 18: 'le pont ESP32 (TX1)',
      if (pontSerie1) 19: 'le pont ESP32 (RX1)',
    }));
    for (final p in [bn.sda, bn.scl, bn.irq, bn.reset]) {
      if (utilisees.containsKey(p)) {
        incompat.add('Broche $p partagée entre le lecteur NFC et ${utilisees[p]} : le lecteur ne répondra pas. Déplacer ce fil.');
      }
    }
  }

  final o = StringBuffer();
  void w(String s) => o.writeln(s);
  w('// Généré par Réseaux V3 — croquis de pilotage');
  w('// Carte visée : ${nomCarte(type)} ($type)');
  if (estMaitre) {
    w('// CARTE PRINCIPALE : relaie chaque commande reçue aux extensions (${exts.map((e) => '${e.nom} ${liaisonDe(e) == LiaisonExt.i2c ? 'I2C ${adresseDe(e)}' : 'Serial${serieDe(e)}'}').join(', ')}) et');
    w('// reprend leurs lignes « ETAT » (détecteurs datés avec l\'horloge de cette carte).');
  }
  if (estExt) {
    w('// EXTENSION de « ${carteMaitre(l)?.nom ?? 'la carte principale'} » : reçoit les mêmes commandes, ne répond qu\'avec des lignes « ETAT ».');
    w(extI2c
        ? '// Liaison I2C, adresse ${adresseDe(k)} : SDA/SCL (${type == 'arduino_mega' ? '20/21' : 'A4/A5'}) sur ceux de la carte principale, masses reliées.'
        : '// Liaison série : TX/RX (0/1) croisés avec ${type == 'arduino_mega' ? 'Serial${serieDe(k)}' : 'le port Serial${serieDe(k)}'} de la carte principale, masses reliées.');
    if (extUart) w('// Débrancher le fil RX (broche 0) avant de téléverser par USB.');
  }
  for (final x in incompat) {
    w('// ✖ INADAPTÉ : $x');
  }
  for (final x in warn) {
    w('// ⚠ $x');
  }
  // V4.6 : liste du câblage, fil par fil (annotation).
  final etapes = etapesMontage(l, def);
  if (etapes.isNotEmpty) {
    w('//');
    w('// ===== CÂBLAGE (${etapes.length} fil(s)) =====');
    var groupe = -1;
    for (final e in etapes) {
      if (e.groupe != groupe) {
        groupe = e.groupe;
        w('// -- ${kGroupesMontage[groupe]}');
      }
      w('//   ${e.texte.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
    }
    w('//');
  }
  if (nfc) {
    w('// Bibliothèques : « Adafruit PN532 » et « Adafruit BusIO ».');
    w('// PN532 en I2C : SDA=${bn.sda} SCL=${bn.scl} IRQ=${bn.irq} RSTO=${bn.reset}');
  }
  w('#include <Arduino.h>');
  if (esp) {
    w('#include <WiFi.h>');
    w('#if !defined(ESP_ARDUINO_VERSION_MAJOR) || ESP_ARDUINO_VERSION_MAJOR < 3');
    w('#error "Paquet de cartes « esp32 » d\'Espressif version 3.0 ou plus requis (analogWrite, WiFiServer::accept)."');
    w('#endif');
  }
  if (esp && detecteurs.isNotEmpty) w('#include <Ticker.h>');
  if (df && !esp) w('#include <SoftwareSerial.h>');
  if (liensI2c.isNotEmpty || extI2c) w('#include <Wire.h>');
  if (nfc) {
    w('#include <Wire.h>');
    w('#include <Adafruit_PN532.h>');
  }
  w('');
  // Déclaré en tête : l'IDE Arduino ajoute ses prototypes avant les fonctions.
  w('struct Tampon { char t[64]; int n; };');
  w('const unsigned long IMPULSION_MS = ${op.impulsionMs};');
  w('const unsigned long REPOS_MS = ${op.reposMs};          // recharge entre deux aiguillages');
  w('const unsigned long CHIEN_DE_GARDE_MS = ${op.chienMs};');
  if (esp) {
    _declarationsWifi(op, wifiNom, wifiCle).forEach(w);
  }
  w('unsigned long dernierMessage = 0;');
  w('bool tractionActive = false;');
  w('');
  if (extI2c) {
    w('// --- Liaison I2C (esclave) : file d\'octets reçus et file de lignes à renvoyer ---');
    w('const uint8_t ADRESSE_I2C = ${adresseDe(k)};');
    w('volatile uint8_t ringEntree[128];');
    w('volatile uint8_t teteE = 0, queueE = 0;');
    w('volatile uint8_t ringSortie[256];   // index sur 8 bits : le tour se fait tout seul');
    w('volatile uint8_t teteS = 0, queueS = 0;');
    w('void surReception(int n) {   // appelée par l\'interruption I2C : on ne fait que ranger les octets');
    w('  while (Wire.available()) {');
    w('    uint8_t ch = Wire.read();');
    w('    uint8_t suivant = (queueE + 1) % 128;');
    w('    if (suivant != teteE) { ringEntree[queueE] = ch; queueE = suivant; }');
    w('  }');
    w('}');
    w('void surDemande() {   // la carte principale demande jusqu\'à 32 octets');
    w('  uint8_t tampon[32];');
    w('  uint8_t n = 0;');
    w('  while (n < 32 && teteS != queueS) { tampon[n++] = ringSortie[teteS]; teteS++; }');
    w('  if (n == 0) { tampon[0] = 0; n = 1; }   // rien à dire : un octet nul (ignoré)');
    w('  Wire.write(tampon, n);');
    w('}');
    w('void sortieI2c(const String& s) {');
    w('  uint8_t libre = (uint8_t)(teteS - queueS - 1);');
    w('  if (s.length() + 1 > libre) return;   // file pleine : la ligne est perdue (l\'état est redemandé par ETATS)');
    w('  for (unsigned int i = 0; i < s.length(); i++) { ringSortie[queueS] = s[i]; queueS++; }');
    w('  ringSortie[queueS] = \'\\n\'; queueS++;');
    w('}');
    w('');
  }
  w('void envoyer(const String& s) {');
  if (estExt) {
    // Une extension ne renvoie que les événements (ETAT) ; le reste est la réponse de la carte principale.
    w(extI2c ? '  if (s.startsWith("ETAT ")) sortieI2c(s);' : '  if (s.startsWith("ETAT ")) Serial.println(s);');
  } else {
    w('  Serial.println(s);');
  }
  if (pontSerie1) w('  Serial1.println(s);');
  if (esp) w('  if (client && client.connected()) client.println(s);');
  w('}');
  w('void dbg(const String& s) {${op.debogage ? ' envoyer(s);' : ''} }   // messages « DBG » ${op.debogage ? 'actifs' : 'coupés (réglage du croquis)'}');

  // Tables de noms.
  void table(String nom, List<String> ids) {
    w('const int NB_$nom = ${ids.length};');
    w('const char* const ID_$nom[] = {${ids.isEmpty ? '""' : ids.map(_chaine).join(', ')}};');
  }

  w('');
  table('AIG', aigs);
  table('SEC', secs);
  table('PLQ', plaques);
  table('LUM', lumieres.keys.toList());
  table('REL', relais.keys.toList());
  table('DET', detecteurs);
  table('FEU', feux);
  w('int chercher(const char* const* ids, int n, const char* id) {');
  w('  for (int i = 0; i < n; i++) if (strcmp(ids[i], id) == 0) return i;');
  w('  return -1;');
  w('}');

  // Aiguillages : file d'impulsions non bloquante.
  w('');
  w('// --- Aiguillages ---');
  final bobinesRelais = op.unSeulRelais &&
      m.aiguillages.values.any((l) => l.any((s) => s?.type == TypeSortie.relais));
  if (op.unSeulRelais) w('void libererRelais(int genre, int sauf);');
  w('bool bobine(int aig, int etat, bool actif) {');
  for (var i = 0; i < aigs.length; i++) {
    final liste = m.aiguillages[aigs[i]]!;
    for (var e = 0; e < liste.length; e++) {
      final s = liste[e];
      if (s == null || s.pin == null) continue;
      w('  if (aig == $i && etat == $e) {');
      for (final marche in [true, false]) {
        w('    if (${marche ? '' : '!'}actif) {');
        for (final x in instructionsSortie(s, marche)) {
          w('      $x');
        }
        w('    }');
      }
      w('    return true;');
      w('  }');
    }
  }
  w('  return false;');
  w('}');
  w('const int FILE_MAX = 16;');
  w('int fileAig[FILE_MAX], fileEtat[FILE_MAX];');
  w('int tete = 0, queue = 0;');
  w('int enCoursAig = -1, enCoursEtat = 0;');
  w('unsigned long finImpulsion = 0, finRepos = 0;');
  // V6.8 : carte principale, une seule bobine à la fois sur l'ensemble des cartes.
  final arbitre = estMaitre && (liensUart.isNotEmpty || liensI2c.isNotEmpty);
  if (arbitre) w('unsigned long debutDistant = 0, dureeDistant = 0;   // bobine d\'une extension en cours');
  w('bool demanderAiguillage(int aig, int etat) {');
  w('  int suivant = (queue + 1) % FILE_MAX;');
  w('  if (suivant == tete) return false;');
  w('  fileAig[queue] = aig; fileEtat[queue] = etat; queue = suivant;');
  w('  return true;');
  w('}');
  w('void gererAiguillages() {');
  w('  unsigned long t = millis();');
  w('  if (enCoursAig >= 0) {');
  w('    if (t - finImpulsion >= IMPULSION_MS) {');
  w('      bobine(enCoursAig, enCoursEtat, false);');
  w('      dbg(String("DBG BOBINE OFF ") + ID_AIG[enCoursAig] + " " + enCoursEtat);');
  w('      envoyer(String("ETAT AIG ") + ID_AIG[enCoursAig] + " " + enCoursEtat);');
  w('      enCoursAig = -1; finRepos = t;');
  w('    }');
  w('  } else if (tete != queue && t - finRepos >= REPOS_MS${arbitre ? ' && t - debutDistant >= dureeDistant' : ''}) {');
  w('    int a = fileAig[tete], e = fileEtat[tete]; tete = (tete + 1) % FILE_MAX;');
  if (bobinesRelais) w('    libererRelais(0, -1);   // un seul relais à la fois');
  w('    if (bobine(a, e, true)) {');
  w('      enCoursAig = a; enCoursEtat = e; finImpulsion = t;');
  w('      dbg(String("DBG BOBINE ON ") + ID_AIG[a] + " " + e + " pendant " + IMPULSION_MS + " ms");');
  w('    }');
  w('    else envoyer(String("ERR:position non cablee ") + ID_AIG[a]);');
  w('  }');
  w('}');

  // Sections.
  w('');
  w('// --- Traction ---');
  w('// Plafond (%) : tension de rail max ${l.tensionRailMaxV.toStringAsFixed(1)} V, alimentation et chute L298N de ${kChuteL298n.toStringAsFixed(1)} V comprises.');
  w('const int PCT_MAX_SEC[${secs.isEmpty ? 1 : secs.length}] = {${secs.isEmpty ? '100' : [for (final id in secs) m.sections[id]!.type == TypeSortie.l298n ? pctMaxSection(m.sections[id]!, l.tensionRailMaxV) : 100].join(', ')}};');
  final demarrage = l.tensionDemarrageV;
  if (demarrage > 0) {
    w('// Démarrage des trains : ${demarrage.toStringAsFixed(1)} V à 1 %, maximum à 100 %.');
    w('const int PCT_MIN_SEC[${secs.isEmpty ? 1 : secs.length}] = {${secs.isEmpty ? '0' : [for (final id in secs) m.sections[id]!.type == TypeSortie.l298n ? pctMinSection(m.sections[id]!, l.tensionRailMaxV, demarrage) : 0].join(', ')}};');
  }
  w('int pctSection[${secs.isEmpty ? 1 : secs.length}];');
  w('void section(int i, int pct, bool avant) {');
  if (demarrage > 0) {
    w('  pct = constrain(pct, 0, 100);');
    w('  if (pct > 0) pct = map(pct, 1, 100, PCT_MIN_SEC[i], PCT_MAX_SEC[i]);');
  } else {
    w('  pct = constrain(pct, 0, PCT_MAX_SEC[i]);');
  }
  w('  pctSection[i] = pct;');
  for (var i = 0; i < secs.length; i++) {
    final s = m.sections[secs[i]]!;
    w('  if (i == $i) {  // ${s.sectionId}');
    if (s.type == TypeSortie.l298n) {
      final a = nomBrocheArduino(s.in1!), b = nomBrocheArduino(s.in2!);
      w('    bool a = (avant == ${s.avantIn1});');
      if (s.en != null) {
        w('    digitalWrite($a, a ? HIGH : LOW);');
        w('    digitalWrite($b, a ? LOW : HIGH);');
        w('    analogWrite(${nomBrocheArduino(s.en!)}, pct * 255 / 100);');
      } else {
        w('    int v = pct * 255 / 100;');
        w('    analogWrite($a, a ? v : 0);');
        w('    analogWrite($b, a ? 0 : v);');
      }
    } else {
      final on = s.relaisActifBas ? 'LOW' : 'HIGH', off = s.relaisActifBas ? 'HIGH' : 'LOW';
      w('    digitalWrite(${nomBrocheArduino(s.relais!)}, pct > 0 ? $on : $off);  // relais : tout ou rien');
    }
    w('  }');
  }
  w('}');

  // Plaques.
  w('');
  w('// --- Plaques tournantes ---');
  w('int voiePlaque[${plaques.isEmpty ? 1 : plaques.length}];');
  w('unsigned long finPlaque[${plaques.isEmpty ? 1 : plaques.length}];');
  w('void moteurPlaque(int i, int sens) {');
  for (var i = 0; i < plaques.length; i++) {
    final p = m.plaques[plaques[i]]!;
    if (p.in1 == null || p.in2 == null) continue;
    w('  if (i == $i) {');
    w('    digitalWrite(${nomBrocheArduino(p.in1!)}, sens > 0 ? HIGH : LOW);');
    w('    digitalWrite(${nomBrocheArduino(p.in2!)}, sens < 0 ? HIGH : LOW);');
    if (p.en != null) w('    digitalWrite(${nomBrocheArduino(p.en!)}, sens != 0 ? HIGH : LOW);');
    w('  }');
  }
  w('}');
  w('unsigned long msParPas(int i) {');
  for (var i = 0; i < plaques.length; i++) {
    w('  if (i == $i) return ${m.plaques[plaques[i]]!.msParPas}UL;');
  }
  w('  return 0;');
  w('}');
  w('void tournerPlaque(int i, int voie) {');
  w('  int pas = voie - voiePlaque[i];');
  w('  if (pas == 0) return;');
  w('  voiePlaque[i] = voie;');
  w('  moteurPlaque(i, pas > 0 ? 1 : -1);');
  w('  finPlaque[i] = millis() + (unsigned long)abs(pas) * msParPas(i);');
  w('  if (finPlaque[i] == 0) finPlaque[i] = 1;');
  w('}');
  w('void gererPlaques() {');
  w('  for (int i = 0; i < NB_PLQ; i++)');
  w('    if (finPlaque[i] && (long)(millis() - finPlaque[i]) >= 0) { moteurPlaque(i, 0); finPlaque[i] = 0; }');
  w('}');

  w('');
  w('void toutArreter() {');
  w('  for (int i = 0; i < NB_SEC; i++) section(i, 0, true);');
  w('  for (int i = 0; i < NB_PLQ; i++) { moteurPlaque(i, 0); finPlaque[i] = 0; }');
  w('  tete = queue;  // impulsions en attente abandonnées');
  w('  tractionActive = false;');
  w('}');

  // Lampes et relais.
  w('');
  w('// --- Lampes et relais ---');
  void interrupteurs(String nom, String fn, Map<String, Sortie> map) {
    final cles = map.keys.toList();
    w('bool etat$nom[${cles.isEmpty ? 1 : cles.length}];');
    w('void $fn(int i, bool on) {');
    w('  etat$nom[i] = on;');
    for (var i = 0; i < cles.length; i++) {
      w('  if (i == $i) {');
      for (final on in [true, false]) {
        w('    if (${on ? '' : '!'}on) {');
        for (final x in instructionsSortie(map[cles[i]]!, on)) {
          w('      $x');
        }
        w('    }');
      }
      w('  }');
    }
    w('}');
  }

  interrupteurs('LUM', 'lumiere', lumieres);
  interrupteurs('REL', 'relais', relais);

  // V6.4 : un seul relais collé à la fois. genre : 0 bobine, 1 relais, 2 lampe, 3 section.
  if (op.unSeulRelais) {
    final lampes = lumieres.values.toList();
    w('void libererRelais(int genre, int sauf) {');
    w('  while (enCoursAig >= 0) gererAiguillages();   // finir l\'impulsion en cours (bobine)');
    w('  bool coupe = false;');
    if (relais.isNotEmpty) {
      w('  for (int i = 0; i < NB_REL; i++) {');
      w('    if (!etatREL[i] || (genre == 1 && i == sauf)) continue;');
      w('    relais(i, false); coupe = true;');
      w('    String cle = ID_REL[i]; cle.replace("/", " ");');
      w('    envoyer(String("ETAT REL ") + cle + " 0");');
      w('  }');
    }
    for (var i = 0; i < lampes.length; i++) {
      if (lampes[i].type != TypeSortie.relais) continue;
      w('  if (etatLUM[$i] && !(genre == 2 && sauf == $i)) {');
      w('    lumiere($i, false); coupe = true;');
      w('    envoyer(String("ETAT LUM ") + ID_LUM[$i] + " 0");');
      w('  }');
    }
    for (var i = 0; i < secs.length; i++) {
      if (m.sections[secs[i]]!.type != TypeSortie.relais) continue;
      w('  if (pctSection[$i] > 0 && !(genre == 3 && sauf == $i)) { section($i, 0, true); coupe = true; }');
    }
    w('  if (coupe) delay($kPauseRelaisMs);   // l\'ancien décolle avant que le nouveau colle');
    w('}');
  }

  // Boutons physiques.
  final boutons = <(PinCarte, List<String>)>[];
  for (final e in m.boutons.entries) {
    final c = l.cablage.composant(e.key);
    final cible = '${c?.params['cible'] ?? ''}';
    final etat = (c?.params['etat'] as num?)?.toInt() ?? 0;
    final action = <String>[];
    if (cible.startsWith('aig:')) {
      final i = aigs.indexOf(cible.substring(4));
      if (i >= 0) action.add('demanderAiguillage($i, $etat);');
    } else if (cible.startsWith('rel:')) {
      final cle = cible.substring(4);
      final i = relais.keys.toList().indexOf(cle);
      if (i >= 0) {
        if (op.unSeulRelais) action.add('if (!etatREL[$i]) libererRelais(1, $i);');
        action.add('relais($i, !etatREL[$i]);');
        action.add('envoyer(String("ETAT REL ${cle.replaceFirst('/', ' ')} ") + (etatREL[$i] ? 1 : 0));');
      }
    } else if (cible.startsWith('lum:')) {
      final cle = cible.substring(4);
      final i = lumieres.keys.toList().indexOf(cle);
      if (i >= 0) {
        if (op.unSeulRelais && lumieres[cle]!.type == TypeSortie.relais) {
          action.add('if (!etatLUM[$i]) libererRelais(2, $i);');
        }
        action.add('lumiere($i, !etatLUM[$i]);');
        action.add('envoyer(String("ETAT LUM $cle ") + (etatLUM[$i] ? 1 : 0));');
      }
    }
    if (action.isEmpty) {
      warn.add('Bouton ${c?.nom ?? e.key} : action absente ou non câblée (ignoré).');
    } else {
      boutons.add((e.value, action));
    }
  }
  w('');
  w('// --- Boutons physiques (entre la broche et GND) ---');
  final nb = boutons.isEmpty ? 1 : boutons.length;
  w('const int NB_BTN = ${boutons.length};');
  w('const int BROCHE_BTN[$nb] = {${boutons.isEmpty ? '-1' : boutons.map((b) => nomBrocheArduino(b.$1)).join(', ')}};');
  w('bool btnBrut[$nb], btnStable[$nb];');
  w('unsigned long btnDepuis[$nb];');
  w('void appuiBouton(int i) {');
  for (var i = 0; i < boutons.length; i++) {
    w('  if (i == $i) {');
    for (final a in boutons[i].$2) {
      w('    $a');
    }
    w('  }');
  }
  w('}');
  w('void gererBoutons() {');
  w('  for (int i = 0; i < NB_BTN; i++) {');
  w('    bool appuye = digitalRead(BROCHE_BTN[i]) == LOW;');
  w('    if (appuye != btnBrut[i]) { btnBrut[i] = appuye; btnDepuis[i] = millis(); }');
  w('    if (btnBrut[i] != btnStable[i] && millis() - btnDepuis[i] >= 30) {');
  w('      btnStable[i] = btnBrut[i];');
  w('      if (btnStable[i]) appuiBouton(i);');
  w('    }');
  w('  }');
  w('}');

  // Détecteurs / ILS (actifs à l'état bas), lus toutes les millisecondes par
  // interruption : une impulsion courte n'est pas perdue pendant une lecture
  // NFC, et la carte date le passage. Le relâchement est confirmé 300 ms plus
  // tard pour ignorer les rebonds.
  final nd = detecteurs.isEmpty ? 1 : detecteurs.length;
  w('');
  w('// --- Détecteurs et ILS ---');
  w('const int BROCHE_DET[$nd] = {${detecteurs.isEmpty ? '-1' : detecteurs.map((d) => nomBrocheArduino(m.detecteurs[d]!)).join(', ')}};');
  w('volatile bool detActif[$nd];');
  w('volatile unsigned long detDepuis[$nd];');
  final hall = detecteurs.any(m.detecteursHall.contains);
  if (detecteurs.isNotEmpty) {
    if (hall) {
      // KY-035 : écart au repos, mesuré au démarrage. Un seul capteur
      // analogique lu par milliseconde pour garder l'interruption courte.
      w('const bool DET_HALL[NB_DET] = {${detecteurs.map((d) => m.detecteursHall.contains(d)).join(', ')}};');
      w('const int MILIEU = ${esp ? 2048 : 512};');
      w('const int SEUIL = ${esp ? 240 : 60};   // à augmenter si déclenchements parasites');
      w('int reposHall[NB_DET];');
      w('uint8_t tourHall = 0;');
    }
    w('const uint8_t FILE_DET = 32;');
    w('volatile uint8_t evtDet[FILE_DET], evtEtat[FILE_DET];');
    w('volatile unsigned long evtInstant[FILE_DET];');
    w('volatile uint8_t teteDet = 0, queueDet = 0;');
    w('void noterDet(uint8_t i, uint8_t etat, unsigned long t) {');
    w('  uint8_t suivant = (queueDet + 1) % FILE_DET;');
    w('  if (suivant == teteDet) return;');
    w('  evtDet[queueDet] = i; evtEtat[queueDet] = etat; evtInstant[queueDet] = t;');
    w('  queueDet = suivant;');
    w('}');
    if (!esp) {
      w('#ifdef TIMSK0');
      w('volatile uint8_t* regDet[NB_DET];');
      w('uint8_t bitDet[NB_DET];');
      w('#define DET_BAS(i) (!(*regDet[i] & bitDet[i]))');
      w('#else');
      w('#define DET_BAS(i) (digitalRead(BROCHE_DET[i]) == LOW)');
      w('#endif');
    } else {
      w('#define DET_BAS(i) (digitalRead(BROCHE_DET[i]) == LOW)');
      w('Ticker minuterieDet;');
    }
    w('void lireDetecteurs() {');
    w('  unsigned long t = millis();');
    w('  for (uint8_t i = 0; i < NB_DET; i++) {');
    if (hall) {
      w('    bool bas;');
      w('    if (DET_HALL[i]) {');
      w('      if (i != tourHall) continue;');
      w('      int ecart = abs((int)analogRead(BROCHE_DET[i]) - reposHall[i]);');
      w('      bas = ecart > (detActif[i] ? SEUIL / 2 : SEUIL);');
      w('    } else bas = DET_BAS(i);');
    } else {
      w('    bool bas = DET_BAS(i);');
    }
    w('    if (bas) detDepuis[i] = t;');
    w('    if (bas && !detActif[i]) { detActif[i] = true; noterDet(i, 1, t); }');
    w('    else if (!bas && detActif[i] && t - detDepuis[i] >= 300) { detActif[i] = false; noterDet(i, 0, t); }');
    w('  }');
    if (hall) {
      w('  for (uint8_t n = 0; n < NB_DET; n++) {   // capteur Hall suivant');
      w('    tourHall = (tourHall + 1) % NB_DET;');
      w('    if (DET_HALL[tourHall]) break;');
      w('  }');
    }
    w('}');
    if (!esp) {
      w('#ifdef TIMSK0');
      w('ISR(TIMER0_COMPA_vect) { lireDetecteurs(); }  // ~1 kHz, sans toucher au PWM');
      w('#endif');
    }
  }
  w('void demarrerDetecteurs() {');
  if (detecteurs.isNotEmpty) {
    w('  for (int i = 0; i < NB_DET; i++) {');
    if (hall) {
      w('    pinMode(BROCHE_DET[i], DET_HALL[i] ? INPUT : INPUT_PULLUP);');
      w('    if (DET_HALL[i]) {');
      w('      reposHall[i] = analogRead(BROCHE_DET[i]);');
      w('      if (abs(reposHall[i] - MILIEU) > MILIEU / 4) reposHall[i] = MILIEU;   // aimant présent');
      w('      tourHall = i;');
      w('    }');
    } else {
      w('    pinMode(BROCHE_DET[i], INPUT_PULLUP);');
    }
    if (!esp) {
      w('#ifdef TIMSK0');
      w('    regDet[i] = portInputRegister(digitalPinToPort(BROCHE_DET[i]));');
      w('    bitDet[i] = digitalPinToBitMask(BROCHE_DET[i]);');
      w('#endif');
    }
    w('  }');
    if (esp) {
      w('  minuterieDet.attach_ms(1, lireDetecteurs);');
    } else {
      w('#ifdef TIMSK0');
      w('  TIMSK0 |= _BV(OCIE0A);');
      w('#endif');
    }
  }
  w('}');
  w('void gererDetecteurs() {');
  if (detecteurs.isNotEmpty) {
    if (!esp) {
      w('#ifndef TIMSK0');
      w('  lireDetecteurs();');
      w('#endif');
    }
    w('  while (teteDet != queueDet) {');
    w('    uint8_t i = evtDet[teteDet];');
    // Une extension envoie l'ÂGE de l'événement : la carte principale le date avec sa propre horloge.
    w('    String s = String("ETAT DET ") + ID_DET[i] + " " + evtEtat[teteDet] + " " + ${estExt ? '(millis() - evtInstant[teteDet])' : 'evtInstant[teteDet]'};');
    w('    teteDet = (teteDet + 1) % FILE_DET;');
    w('    envoyer(s);');
    w('  }');
  }
  w('}');
  w('void etatDetecteur(int i) { envoyer(String("ETAT DET ") + ID_DET[i] + " " + (detActif[i] ? 1 : 0)); }');

  // Feux : rouge au démarrage.
  final nr = reg == null || feux.isEmpty ? 0 : reg.composants.length;
  w('');
  w('// --- Feux de signalisation ---');
  if (nr > 0) {
    w('byte registres[$nr];');
    w('void ecrireRegistres() {');
    w('  digitalWrite(${nomBrocheArduino(reg!.latch)}, LOW);');
    w('  for (int i = ${nr - 1}; i >= 0; i--) shiftOut(${nomBrocheArduino(reg.data)}, ${nomBrocheArduino(reg.clk)}, MSBFIRST, registres[i]);');
    w('  digitalWrite(${nomBrocheArduino(reg.latch)}, HIGH);');
    w('}');
  }
  w('void feu(int i, char couleur) {');
  for (var i = 0; i < feux.length; i++) {
    w('  if (i == $i) {');
    final sorties = m.feux[feux[i]]!;
    for (var j = 0; j < 3; j++) {
      final s = sorties[j];
      if (s == null) continue;
      final test = "couleur == '${'ROV'[j]}'";
      if (s.pin != null) {
        w('    digitalWrite(${nomBrocheArduino(s.pin!)}, $test ? HIGH : LOW);');
      } else if (nr > 0) {
        w('    bitWrite(registres[${s.registre}], ${s.bit}, $test);');
      }
    }
    w('  }');
  }
  if (nr > 0) w('  ecrireRegistres();');
  w('}');
  w('void etats() {');
  w('  gererDetecteurs();  // les passages datés partent avant l\'état');
  w('  for (int i = 0; i < NB_DET; i++) etatDetecteur(i);');
  w('}');
  if (pns.isNotEmpty) {
    // Impulsions servo faites à la main : la bibliothèque Servo couperait la
    // PWM de broches utilisées par les L298N.
    final n = pns.length;
    String broches(PinCarte? Function(SortiePassage) f) =>
        pns.map((i) => f(m.passages[i]!) == null ? '-1' : nomBrocheArduino(f(m.passages[i]!)!)).join(', ');
    String us(int Function(PassageNiveau) f) =>
        pns.map((i) => '${600 + f(l.automatismes.passage(i)!) * 10}').join(', ');
    w('');
    w('// --- Passages à niveau ---');
    table('PN', pns);
    w('const int PN_SERVO[$n] = {${broches((s) => s.servo)}};');
    w('const int PN_L1[$n] = {${broches((s) => s.led1)}};');
    w('const int PN_L2[$n] = {${broches((s) => s.led2)}};');
    w('const int PN_OUVERT[$n] = {${us((p) => p.angleOuvert)}};   // µs');
    w('const int PN_FERME[$n] = {${us((p) => p.angleFerme)}};');
    w('bool pnFerme[$n];');
    w('int pnUs[$n], pnRepos[$n];');
    w('unsigned long pnDernier = 0;');
    w('void passage(int i, bool ferme) { pnFerme[i] = ferme; pnRepos[i] = 25; }');
    w('bool passageActif() {   // fermé ou en mouvement');
    w('  for (int i = 0; i < NB_PN; i++) if (pnFerme[i] || pnRepos[i] > 0) return true;');
    w('  return false;');
    w('}');
    w('void gererPassages() {');
    w('  unsigned long t = millis();');
    w('  bool a = (t / 500) % 2;');
    w('  for (int i = 0; i < NB_PN; i++) {');
    w('    if (PN_L1[i] >= 0) digitalWrite(PN_L1[i], pnFerme[i] && a ? HIGH : LOW);');
    w('    if (PN_L2[i] >= 0) digitalWrite(PN_L2[i], pnFerme[i] && !a ? HIGH : LOW);');
    w('  }');
    w('  if (t - pnDernier < 20) return;');
    w('  pnDernier = t;');
    w('  for (int i = 0; i < NB_PN; i++) {');
    w('    int cible = pnFerme[i] ? PN_FERME[i] : PN_OUVERT[i];');
    w('    if (pnUs[i] != cible) { pnUs[i] += constrain(cible - pnUs[i], -20, 20); pnRepos[i] = 25; }');
    w('    else if (pnRepos[i] > 0) pnRepos[i]--;');
    w('    else continue;   // barrière au repos : plus d\'impulsions');
    w('    if (PN_SERVO[i] < 0) continue;');
    w('    digitalWrite(PN_SERVO[i], HIGH);');
    w('    delayMicroseconds(pnUs[i]);');
    w('    digitalWrite(PN_SERVO[i], LOW);');
    w('  }');
    w('}');
  }
  if (df) {
    w('');
    w('// --- Sons : lecteur MP3 DFPlayer Mini (fichiers MP3/0001.mp3, 0002.mp3…) ---');
    if (esp) {
      w('#define DFP Serial2');
    } else {
      w('SoftwareSerial DFP(${nomBrocheArduino(m.dfRx!)}, ${nomBrocheArduino(m.dfTx!)});   // RX, TX');
    }
    w('void dfEnvoyer(byte cmd, int param) {');
    w('  byte t[10] = {0x7E, 0xFF, 0x06, cmd, 0x00, (byte)(param >> 8), (byte)param, 0, 0, 0xEF};');
    w('  int somme = 0;');
    w('  for (int i = 1; i < 7; i++) somme += t[i];');
    w('  somme = -somme;');
    w('  t[7] = somme >> 8;');
    w('  t[8] = somme;');
    w('  for (int i = 0; i < 10; i++) DFP.write(t[i]);');
    w('}');
    w('void son(int piste, int volume) {');
    w('  dfEnvoyer(0x06, constrain(volume, 0, 30));');
    w('  delay(30);');
    w('  dfEnvoyer(0x12, piste);   // piste du dossier MP3');
    w('}');
  }
  if (nfc) {
    w('');
    w('// --- Lecteur NFC PN532 (I2C) ---');
    w('Adafruit_PN532 lecteur(${bn.irq}, ${bn.reset});');
    w('bool lecteurPresent = false, tagPresent = false;');
    w('unsigned long dernierScan = 0, dernierEssai = 0, dernierControle = 0;');
    w('int absences = 0;');
    w('void etatLecteur() {');
    w('  if (lecteurPresent) envoyer("OK:PN532");');
    w('  else envoyer("ERR:PN532 introuvable (cablage ou interrupteurs I2C)");');
    w('}');
    w('bool demarrerLecteur() {');
    w(esp ? '  Wire.begin(${bn.sda}, ${bn.scl});' : '  Wire.begin();');
    w('  lecteur.begin();');
    w('  if (lecteur.getFirmwareVersion() == 0) return false;');
    w('  lecteur.SAMConfig();');
    w('  return true;');
    w('}');
    w('void gererNfc() {');
    w('  if (enCoursAig >= 0) return;');
    if (pns.isNotEmpty) w('  if (passageActif()) return;   // la lecture bloque : clignotement et servos d\'abord');
    w('  if (!lecteurPresent) {   // nouvel essai toutes les 5 s, sans redémarrer la carte');
    w('    if (millis() - dernierEssai < 5000) return;');
    w('    dernierEssai = millis();');
    w('    if (demarrerLecteur()) { lecteurPresent = true; etatLecteur(); }');
    w('    return;');
    w('  }');
    w('  if (millis() - dernierScan < ${op.scanMs}) return;');
    w('  dernierScan = millis();');
    w('  uint8_t uid[7]; uint8_t len = 0;');
    w('  bool lu = lecteur.readPassiveTargetID(PN532_MIFARE_ISO14443A, uid, &len, ${op.delaiLecture()});');
    w('  if (lu && len <= 7) {');
    w('    String s = "UID:";');
    w('    for (uint8_t i = 0; i < len; i++) { if (uid[i] < 0x10) s += \'0\'; s += String(uid[i], HEX); }');
    w('    s.toUpperCase();');
    w('    envoyer(s);');
    w('    tagPresent = true; absences = 0;');
    w('  } else if (tagPresent && ++absences >= ${op.absences}) {');
    w('    tagPresent = false;');
    w('    envoyer("LIBRE");');
    w('  }');
    w('  // Sans tag, le lecteur est revérifié : « OK » ne doit pas rester affiché s\'il se tait.');
    w('  if (!lu && !tagPresent && millis() - dernierControle >= 5000) {');
    w('    dernierControle = millis();');
    w('    if (lecteur.getFirmwareVersion() == 0) { lecteurPresent = false; etatLecteur(); }');
    w('  }');
    w('}');
  }

  // Carte principale : relais des commandes vers les extensions, reprise de leurs lignes.
  if (estMaitre && (liensUart.isNotEmpty || liensI2c.isNotEmpty)) {
    w('');
    w('// --- Extensions (Uno reliés à cette carte) ---');
    for (final e in liensUart) {
      w('Tampon tamponSerie${serieDe(e)} = {{0}, 0};   // ${e.nom}');
    }
    for (final e in liensI2c) {
      w('Tampon tamponI2c${adresseDe(e)} = {{0}, 0};   // ${e.nom}');
    }
    if (liensI2c.isNotEmpty) {
      w('unsigned long dernierSondageI2c = 0;');
      w('void envoyerI2c(uint8_t adresse, const char* ligne) {   // par morceaux de 30 octets, \'\\n\' final compris');
      w('  int n = strlen(ligne), i = 0;');
      w('  while (i <= n) {');
      w('    Wire.beginTransmission(adresse);');
      w('    for (int k = 0; k < 30 && i <= n; k++, i++) Wire.write((uint8_t)(i < n ? ligne[i] : \'\\n\'));');
      w('    Wire.endTransmission();');
      w('  }');
      w('}');
    }
    w('void relayer(const char* ligne) {   // toutes les extensions reçoivent la même ligne');
    for (final e in liensUart) {
      w('  Serial${serieDe(e)}.println(ligne);');
    }
    for (final e in liensI2c) {
      w('  envoyerI2c(${adresseDe(e)}, ligne);');
    }
    w('}');
    w('void depuisExtension(char* ligne) {   // ligne reçue d\'une extension (jamais relayée : pas de boucle)');
    w('  if (strncmp(ligne, "ETAT ", 5) != 0) return;');
    w('  if (strncmp(ligne, "ETAT DET ", 9) == 0) {   // ETAT DET id etat age : daté avec l\'horloge d\'ici');
    w('    int espaces = 0;');
    w('    for (char* c = ligne; *c; c++) if (*c == \' \') espaces++;');
    w('    char* dernier = strrchr(ligne, \' \');');
    w('    if (espaces == 4 && dernier) {');
    w('      unsigned long age = strtoul(dernier + 1, NULL, 10);');
    w('      *dernier = 0;');
    w('      envoyer(String(ligne) + " " + (millis() - age));');
    w('      return;');
    w('    }');
    w('  }');
    w('  envoyer(String(ligne));');
    w('}');
    w('void lireExtension(Stream& flux, Tampon& tp) {');
    w('  while (flux.available()) {');
    w('    char ch = flux.read();');
    w('    if (ch == \'\\n\') { tp.t[tp.n] = 0; tp.n = 0; depuisExtension(tp.t); }');
    w('    else if (ch != \'\\r\' && tp.n < 63) tp.t[tp.n++] = ch;');
    w('  }');
    w('}');
    if (liensI2c.isNotEmpty) {
      w('int sonderI2c(uint8_t adresse, Tampon& tp) {   // renvoie le nombre d\'octets utiles reçus');
      w('  int utiles = 0;');
      w('  Wire.requestFrom(adresse, (uint8_t)32);');
      w('  while (Wire.available()) {');
      w('    char ch = Wire.read();');
      w('    if (ch == 0) continue;');
      w('    utiles++;');
      w('    if (ch == \'\\n\') { tp.t[tp.n] = 0; tp.n = 0; depuisExtension(tp.t); }');
      w('    else if (ch != \'\\r\' && tp.n < 63) tp.t[tp.n++] = ch;');
      w('  }');
      w('  return utiles;');
      w('}');
    }
  }

  // Commandes.
  w('');
  w('// --- Commandes ---');
  w('void executer(char* ligne) {');
  w('  dernierMessage = millis();');
  w('  char* cmd = strtok(ligne, " ");');
  w('  if (!cmd) return;');
  w('  char* a = strtok(NULL, " ");');
  w('  char* b = strtok(NULL, " ");');
  w('  char* c = strtok(NULL, " ");');
  w('  if (!strcmp(cmd, "PING")) { envoyer("OK"); return; }');
  w('  if (!strcmp(cmd, "STOP")) { toutArreter(); ${nfc ? 'etatLecteur(); ' : ''}etats(); envoyer("OK"); return; }');
  w('  if (!strcmp(cmd, "ETATS")) { etats(); envoyer("OK"); return; }');
  w('  if (!a || !b) { envoyer("ERR:commande incomplete"); return; }');
  w('  int i = -1;');
  w('  if (!strcmp(cmd, "AIG") && (i = chercher(ID_AIG, NB_AIG, a)) >= 0) {');
  w('    if (!demanderAiguillage(i, atoi(b))) { envoyer("ERR:file pleine"); return; }');
  w('  } else if (!strcmp(cmd, "SEC") && c && (i = chercher(ID_SEC, NB_SEC, a)) >= 0) {');
  final secRelais = [
    for (var i = 0; i < secs.length; i++)
      if (m.sections[secs[i]]!.type == TypeSortie.relais) 'i == $i'
  ];
  if (op.unSeulRelais && secRelais.isNotEmpty) {
    w('    if (atoi(b) > 0 && (${secRelais.join(' || ')})) libererRelais(3, i);');
  }
  w('    section(i, atoi(b), c[0] != \'R\');');
  w('    tractionActive = false;');
  w('    for (int s = 0; s < NB_SEC; s++) if (pctSection[s] > 0) tractionActive = true;');
  w('  } else if (!strcmp(cmd, "FEU") && (i = chercher(ID_FEU, NB_FEU, a)) >= 0) {');
  w('    feu(i, b[0]);');
  if (pns.isNotEmpty) {
    w('  } else if (!strcmp(cmd, "PN") && (i = chercher(ID_PN, NB_PN, a)) >= 0) {');
    w('    passage(i, atoi(b) != 0);');
  }
  if (df) {
    w('  } else if (!strcmp(cmd, "SON")) {');
    w('    son(atoi(a), atoi(b));');
  }
  w('  } else if (!strcmp(cmd, "PLQ") && (i = chercher(ID_PLQ, NB_PLQ, a)) >= 0) {');
  w('    tournerPlaque(i, atoi(b));');
  w('  } else if (!strcmp(cmd, "LUM") && (i = chercher(ID_LUM, NB_LUM, a)) >= 0) {');
  final lumRelais = [
    for (var i = 0; i < lumieres.length; i++)
      if (lumieres.values.elementAt(i).type == TypeSortie.relais) 'i == $i'
  ];
  if (op.unSeulRelais && lumRelais.isNotEmpty) {
    w('    if (atoi(b) != 0 && (${lumRelais.join(' || ')})) libererRelais(2, i);');
  }
  w('    lumiere(i, atoi(b) != 0);');
  w('  } else if (!strcmp(cmd, "REL") && c) {');
  w('    char cle[32];');
  w('    snprintf(cle, sizeof(cle), "%s/%s", a, b);');
  w('    if ((i = chercher(ID_REL, NB_REL, cle)) < 0) { envoyer(${estMaitre ? '"OK"' : '"ERR:relais inconnu"'}); return; }');
  if (op.unSeulRelais) w('    if (atoi(c) != 0) libererRelais(1, i);');
  w('    relais(i, atoi(c) != 0);');
  // Carte principale : un élément inconnu est peut-être celui d'une extension (déjà relayé).
  w('  } else { envoyer(${estMaitre ? '"OK"' : '"ERR:element inconnu"'}); return; }');
  w('  envoyer("OK");');
  w('}');
  final relaie = estMaitre && (liensUart.isNotEmpty || liensI2c.isNotEmpty);
  if (relaie) {
    w('// Commandes d\'aiguillage en attente : transmises une par une, toutes cartes confondues.');
    w('const int NB_ATT = 12;');
    w('char attAig[NB_ATT][64];');
    w('int attTete = 0, attQueue = 0;');
    w('void recevoir(char* ligne) {');
    w('  if (!strncmp(ligne, "AIG ", 4)) {');
    w('    int suivant = (attQueue + 1) % NB_ATT;');
    w('    if (suivant == attTete) { envoyer("ERR:file pleine"); return; }');
    w('    strncpy(attAig[attQueue], ligne, 63); attAig[attQueue][63] = 0; attQueue = suivant;');
    w('    dernierMessage = millis();');
    w('    return;');
    w('  }');
    w('  if (!strncmp(ligne, "STOP", 4)) attTete = attQueue;');
    w('  relayer(ligne); executer(ligne);');
    w('}');
    w('void gererAttenteAig() {');
    w('  if (attTete == attQueue || enCoursAig >= 0 || tete != queue) return;');
    w('  if (millis() - finRepos < REPOS_MS || millis() - debutDistant < dureeDistant) return;');
    w('  char* ligne = attAig[attTete]; attTete = (attTete + 1) % NB_ATT;');
    w('  relayer(ligne);');
    w('  executer(ligne);');
    w('  if (tete == queue) { debutDistant = millis(); dureeDistant = IMPULSION_MS + REPOS_MS + 30; }   // bobine ailleurs');
    w('}');
  }
  w('void lire(Stream& flux, Tampon& tp) {');
  w('  while (flux.available()) {');
  w('    char ch = flux.read();');
  w('    if (ch == \'\\n\') { tp.t[tp.n] = 0; tp.n = 0; ${relaie ? 'recevoir(tp.t)' : 'executer(tp.t)'}; }');
  w('    else if (ch != \'\\r\' && tp.n < 63) tp.t[tp.n++] = ch;');
  w('  }');
  w('}');
  if (extI2c) {
    w('void lireI2c(Tampon& tp) {   // lignes reçues de la carte principale, exécutées hors interruption');
    w('  while (teteE != queueE) {');
    w('    char ch = ringEntree[teteE];');
    w('    teteE = (teteE + 1) % 128;');
    w('    if (ch == \'\\n\') { tp.t[tp.n] = 0; tp.n = 0; executer(tp.t); }');
    w('    else if (ch != \'\\r\' && tp.n < 63) tp.t[tp.n++] = ch;');
    w('  }');
    w('}');
    w('Tampon tamponI2c = {{0}, 0};');
  }
  w('Tampon tamponUsb = {{0}, 0};');
  if (esp) w('Tampon tamponWifi = {{0}, 0};');
  if (pontSerie1) w('Tampon tamponPont = {{0}, 0};');

  // setup.
  w('');
  w('void setup() {');
  w('  Serial.begin(${op.debit});');
  if (pontSerie1) w('  Serial1.begin(${op.debit});   // pont ESP32 : TX1 = 18, RX1 = 19');
  for (final e in liensUart) {
    final sp = kSerieMega[serieDe(e)]!;
    w('  Serial${serieDe(e)}.begin(${op.debit});   // ${e.nom} : TX${serieDe(e)} = ${sp.$1}, RX${serieDe(e)} = ${sp.$2}');
  }
  if (liensI2c.isNotEmpty) {
    w('  Wire.begin();   // maître I2C');
    w('#ifdef WIRE_HAS_TIMEOUT');
    w('  Wire.setWireTimeout(3000, true);   // un bus bloqué ne doit pas figer la carte');
    w('#endif');
  }
  if (extI2c) {
    w('  Wire.begin(ADRESSE_I2C);   // esclave I2C');
    w('  Wire.onReceive(surReception);');
    w('  Wire.onRequest(surDemande);');
  }
  final init = <String>{};
  void sortie(PinCarte? p, String niveau) {
    if (p == null) return;
    final n = nomBrocheArduino(p);
    // Niveau de repos écrit avant le passage en sortie : pas d'à-coup.
    init.add('  digitalWrite($n, $niveau); pinMode($n, OUTPUT); digitalWrite($n, $niveau);');
  }

  void repos(Sortie? s) {
    if (s == null) return;
    if (s.type == TypeSortie.relais) {
      sortie(s.pin, niveauRelaisArduino(s, s.inverse));
    } else {
      sortie(s.pin, 'LOW');
      sortie(s.pin2, 'LOW');
      sortie(s.en, 'LOW');
    }
  }

  for (final liste in m.aiguillages.values) {
    liste.forEach(repos);
  }
  for (final s in m.sections.values) {
    if (s.type == TypeSortie.relais) {
      sortie(s.relais, s.relaisActifBas ? 'HIGH' : 'LOW');
    } else {
      sortie(s.in1, 'LOW');
      sortie(s.in2, 'LOW');
      sortie(s.en, 'LOW');
    }
  }
  relais.values.forEach(repos);
  lumieres.values.forEach(repos);
  for (final p in m.plaques.values) {
    sortie(p.in1, 'LOW');
    sortie(p.in2, 'LOW');
    sortie(p.en, 'LOW');
  }
  for (final e in m.feux.values) {
    for (final s in e) {
      sortie(s?.pin, 'LOW');
    }
  }
  if (nr > 0) {
    sortie(reg!.data, 'LOW');
    sortie(reg.clk, 'LOW');
    sortie(reg.latch, 'LOW');
  }
  if (df) sortie(m.dfTx, 'HIGH');
  for (final s in m.passages.values) {
    sortie(s.servo, 'LOW');
    sortie(s.led1, 'LOW');
    sortie(s.led2, 'LOW');
  }
  init.forEach(w);
  if (df) {
    w(esp
        ? '  DFP.begin(9600, SERIAL_8N1, ${nomBrocheArduino(m.dfRx!)}, ${nomBrocheArduino(m.dfTx!)});'
        : '  DFP.begin(9600);');
    w('  delay(1200);   // le lecteur MP3 met environ une seconde à démarrer');
  }
  if (pns.isNotEmpty) w('  for (int i = 0; i < NB_PN; i++) { pnUs[i] = PN_OUVERT[i]; pnRepos[i] = 50; }');
  w('  demarrerDetecteurs();');
  w('  for (int i = 0; i < NB_FEU; i++) feu(i, \'R\');');
  w('  for (int i = 0; i < NB_BTN; i++) pinMode(BROCHE_BTN[i], INPUT_PULLUP);');
  if (esp) {
    _demarrageWifi(op, dbg: 'dbg').forEach(w);
  }
  w('  envoyer("PRET Reseaux 3");');
  if (nfc) {
    w('  lecteurPresent = demarrerLecteur();');
    w('  etatLecteur();');
  }
  w('}');

  // loop.
  w('');
  w('void loop() {');
  w('  lire(Serial, tamponUsb);');
  if (pontSerie1) w('  lire(Serial1, tamponPont);');
  for (final e in liensUart) {
    w('  lireExtension(Serial${serieDe(e)}, tamponSerie${serieDe(e)});');
  }
  if (liensI2c.isNotEmpty) {
    w('  if (millis() - dernierSondageI2c >= 20) {   // les extensions I2C sont interrogées toutes les 20 ms');
    w('    dernierSondageI2c = millis();');
    for (final e in liensI2c) {
      w('    for (int r = 0; r < 4 && sonderI2c(${adresseDe(e)}, tamponI2c${adresseDe(e)}) >= 30; r++) {}');
    }
    w('  }');
  }
  if (extI2c) w('  lireI2c(tamponI2c);');
  if (esp) {
    w('  WiFiClient nouveau = serveur.accept();');
    w('  if (nouveau) { client.stop(); client = nouveau; tamponWifi.n = 0; client.println("PRET Reseaux 3"); }');
    w('  if (client && client.connected()) lire(client, tamponWifi);');
  }
  w('  if (tractionActive && millis() - dernierMessage > CHIEN_DE_GARDE_MS) {');
  w('    toutArreter();');
  w('    envoyer("ERR:application muette, traction coupee");');
  w('  }');
  w('  gererAiguillages();');
  if (relaie) w('  gererAttenteAig();');
  w('  gererPlaques();');
  if (pns.isNotEmpty) w('  gererPassages();');
  w('  gererBoutons();');
  w('  gererDetecteurs();');
  if (nfc) w('  gererNfc();');
  w('}');

  var code = o.toString();
  // Avertissements ajoutés pendant la génération (boutons).
  for (final x in warn) {
    if (!code.contains('// ⚠ $x')) code = code.replaceFirst('#include <Arduino.h>', '// ⚠ $x\n#include <Arduino.h>');
  }
  return CodeArduino(code, warn, incompat);
}

/// Croquis complet pour une carte qui ne porte que le lecteur NFC.
String croquisLecteurNfc(String typeCarte) {
  final l = Layout(id: 'nfc', nom: 'Lecteur NFC')
    ..cablage.composants.add(ComposantInstance(id: 'M', type: typeCarte, nom: 'Lecteur NFC ($typeCarte)'));
  TrackDef inconnu(String id) => TrackDef.inconnu(id);
  return genererFirmware(l, inconnu, calculerTopologie(l, inconnu), nfc: true).code;
}


List<String> _declarationsWifi(OptionsCroquis op, String nom, String cle) => [
      'const char* WIFI_NOM = ${_chaine(nom)};',
      'const char* WIFI_CLE = ${_chaine(cle)};  // 8 caractères minimum',
      'WiFiServer serveur(${op.port});',
      'WiFiClient client;',
    ];

/// Démarrage du Wi-Fi : point d'accès « Reseaux » (192.168.4.1) ou connexion à
/// la box, avec retour au point d'accès si la box ne répond pas en 15 s.
/// [dbg] : fonction qui affiche le message de diagnostic.
List<String> _demarrageWifi(OptionsCroquis op, {required String dbg}) {
  if (!op.station) {
    return [
      '  WiFi.softAP(WIFI_NOM, WIFI_CLE);   // adresse de la carte : 192.168.4.1',
      '  serveur.begin();',
    ];
  }
  final ip = op.ipFixe.isEmpty ? null : OptionsCroquis.octets(op.ipFixe);
  final gw = OptionsCroquis.octets(op.passerelle);
  return [
    '  WiFi.mode(WIFI_STA);   // la carte rejoint votre box (2,4 GHz)',
    if (ip != null && gw != null)
      '  WiFi.config(IPAddress(${ip.join(', ')}), IPAddress(${gw.join(', ')}), IPAddress(255, 255, 255, 0));',
    '  WiFi.begin(WIFI_NOM, WIFI_CLE);',
    '  unsigned long debutWifi = millis();',
    '  while (WiFi.status() != WL_CONNECTED && millis() - debutWifi < 15000) delay(250);',
    '  if (WiFi.status() == WL_CONNECTED) {',
    '    $dbg(String("DBG WIFI adresse ") + WiFi.localIP().toString());',
    '  } else {   // box introuvable : réseau de secours « Reseaux » (192.168.4.1)',
    '    WiFi.mode(WIFI_AP);',
    '    WiFi.softAP("Reseaux", "trains1234");',
    '  }',
    '  serveur.begin();',
  ];
}

/// Problèmes de broches du lecteur PN532 porté par l'ESP32 du pont.
List<String> problemesPont(OptionsCroquis op, {required bool nfc}) {
  if (!nfc) return const [];
  return problemesBrochesNfc('esp32', brochesNfcAvec('esp32', op),
      reservees: const {
        16: 'la liaison série du pont (RX2)',
        17: 'la liaison série du pont (TX2)',
        18: 'la mise à jour du Mega (TX)',
        19: 'la mise à jour du Mega (RX)',
        23: 'la mise à jour du Mega (RESET)',
      });
}

/// V4.6 : croquis de l'ESP32 utilisé comme pont Wi-Fi <-> série. Les composants
/// restent sur l'Arduino ; l'ESP32 relaie les lignes. V5.6 : il peut aussi
/// porter le lecteur PN532 ([nfc]) et envoyer lui-même UID / LIBRE à l'application.
String croquisPontEsp32({String? ssid, String? motDePasse, OptionsCroquis? opt, bool nfc = false, String? typeArduino}) {
  final op = opt ?? OptionsCroquis();
  final bn = brochesNfcAvec('esp32', op);
  final o = StringBuffer();
  void w(String s) => o.writeln(s);
  final rx = switch (typeArduino) { 'arduino_uno' => 'Uno : D0', 'arduino_mega' => 'Mega : 19 / RX1', _ => 'Uno : D0 ; Mega : 19 / RX1' };
  final tx = switch (typeArduino) { 'arduino_uno' => 'Uno : D1', 'arduino_mega' => 'Mega : 18 / TX1', _ => 'Uno : D1 ; Mega : 18 / TX1' };
  w('// Généré par Réseaux — pont Wi-Fi ESP32 <-> Arduino (port série)${nfc ? ' avec lecteur NFC PN532' : ''}.');
  w('// ESP32 GPIO17 (TX2) -> Arduino RX   ($rx)');
  w('// Arduino TX ($tx) -> pont diviseur -> ESP32 GPIO16 (RX2)');
  w('//   diviseur obligatoire (5 V -> 3,3 V) : TX --[1 kOhm]--+--[2 kOhm]-- GND, RX2 au point +');
  w('// GND ESP32 <-> GND Arduino. Uno : débrancher D0 / D1 pour téléverser son croquis.');
  w('// Liaison série : ${op.debit} bauds (même réglage que le croquis de l\'Arduino).');
  final maj = typeArduino != 'arduino_uno'; // V6.8
  if (maj) {
    w('// Mise à jour du Mega par Wi-Fi (port ${op.port + 1}) — 3 fils de plus, facultatifs :');
    w('//   ESP32 GPIO18 -> Mega 0 (RX0), par une diode 1N4148 (bague côté ESP32) + 10 kOhm entre RX0 et 5 V');
    w('//   Mega 1 (TX0) -> diviseur 1 kOhm / 2 kOhm -> ESP32 GPIO19');
    w('//   ESP32 GPIO23 -> Mega RESET, par une diode 1N4148 (bague côté ESP32)');
  }
  if (nfc) {
    w('// PN532 sur l\'ESP32 (I2C) : SDA=GPIO${bn.sda} SCL=GPIO${bn.scl} IRQ=GPIO${bn.irq} RSTO=GPIO${bn.reset} ; alimentation 3V3.');
    w('// Bibliothèques : « Adafruit PN532 » et « Adafruit BusIO ». Paquet de cartes « esp32 » 3.0 ou plus.');
  }
  w('#include <Arduino.h>');
  w('#include <WiFi.h>');
  if (nfc) {
    w('#include <Wire.h>');
    w('#include <Adafruit_PN532.h>');
  }
  w('');
  _declarationsWifi(op, ssid ?? op.ssid, motDePasse ?? op.cle).forEach(w);
  w('String versArduino, versAppli;');
  if (maj) {
    w('');
    w('// --- Mise à jour du Mega : redémarrage puis relais brut des octets ---');
    w('WiFiServer serveurMaj(${op.port + 1});');
    w('// Sécurité : sans mot de passe propre à ce port, il n\'accepte une mise à jour');
    w('// que dans les 10 minutes qui suivent l\'allumage de l\'ESP32.');
    w('const unsigned long FENETRE_MAJ_MS = 10UL * 60UL * 1000UL;');
    w('void mettreAJourMega(WiFiClient& m) {');
    w('  if (millis() > FENETRE_MAJ_MS) { m.stop(); return; }');
    w('  Serial2.println("STOP");   // coupe la traction avant le redémarrage');
    w('  Serial2.flush();');
    w('  delay(100);');
    w('  client.stop();');
    w('  Serial1.setRxBufferSize(1024);');
    w('  Serial1.begin(115200, SERIAL_8N1, 19, 18);   // chargeur du Mega : toujours 115200');
    w('  digitalWrite(23, LOW);    // RESET');
    w('  delay(20);');
    w('  digitalWrite(23, HIGH);   // relâché (collecteur ouvert)');
    w('  delay(100);');
    w('  while (Serial1.available()) Serial1.read();');
    w('  static uint8_t t[512];');
    w('  unsigned long dernier = millis();');
    w('  while (m.connected() && millis() - dernier < 15000) {');
    w('    int n = m.available();');
    w('    if (n > 0) {');
    w('      n = m.read(t, n < 512 ? n : 512);');
    w('      if (n > 0) { Serial1.write(t, n); dernier = millis(); }');
    w('    }');
    w('    n = Serial1.available();');
    w('    if (n > 0) {');
    w('      n = Serial1.readBytes(t, n < 512 ? n : 512);');
    w('      m.write(t, n);');
    w('      dernier = millis();');
    w('    }');
    w('    delay(1);');
    w('  }');
    w('  m.stop();');
    w('  Serial1.end();');
    w('  pinMode(18, INPUT);   // libère RX0 : le câble USB du PC reste utilisable');
    w('  while (Serial2.available()) Serial2.read();');
    w('}');
  }
  if (nfc) {
    w('');
    w('// --- Lecteur NFC PN532 : l\'ESP32 annonce lui-même OK:PN532, UID:… et LIBRE ---');
    w('Adafruit_PN532 lecteur(${bn.irq}, ${bn.reset});');
    w('bool lecteurPresent = false, tagPresent = false;');
    w('unsigned long dernierScan = 0, dernierEssai = 0, dernierControle = 0;');
    w('int absences = 0;');
    w('void annoncer(const String& s) {');
    w('  Serial.println(s);   // aussi sur l\'USB de l\'ESP32 (diagnostic)');
    w('  if (client && client.connected()) client.println(s);');
    w('}');
    w('void etatLecteur() {');
    w('  if (lecteurPresent) annoncer("OK:PN532");');
    w('  else annoncer("ERR:PN532 introuvable (cablage ou interrupteurs I2C)");');
    w('}');
    w('bool demarrerLecteur() {');
    w('  Wire.begin(${bn.sda}, ${bn.scl});');
    w('  lecteur.begin();');
    w('  if (lecteur.getFirmwareVersion() == 0) return false;');
    w('  lecteur.SAMConfig();');
    w('  return true;');
    w('}');
    w('void gererNfc() {');
    w('  if (!lecteurPresent) {   // nouvel essai toutes les 5 s');
    w('    if (millis() - dernierEssai < 5000) return;');
    w('    dernierEssai = millis();');
    w('    if (demarrerLecteur()) { lecteurPresent = true; etatLecteur(); }');
    w('    return;');
    w('  }');
    w('  if (millis() - dernierScan < ${op.scanMs}) return;');
    w('  dernierScan = millis();');
    w('  uint8_t uid[7]; uint8_t len = 0;');
    w('  bool lu = lecteur.readPassiveTargetID(PN532_MIFARE_ISO14443A, uid, &len, ${op.delaiLecture(pont: true)});');
    w('  if (lu && len <= 7) {');
    w('    String s = "UID:";');
    w('    for (uint8_t i = 0; i < len; i++) { if (uid[i] < 0x10) s += \'0\'; s += String(uid[i], HEX); }');
    w('    s.toUpperCase();');
    w('    annoncer(s);');
    w('    tagPresent = true; absences = 0;');
    w('  } else if (tagPresent && ++absences >= ${op.absences}) {');
    w('    tagPresent = false;');
    w('    annoncer("LIBRE");');
    w('  }');
    w('  if (!lu && !tagPresent && millis() - dernierControle >= 5000) {');
    w('    dernierControle = millis();');
    w('    if (lecteur.getFirmwareVersion() == 0) { lecteurPresent = false; etatLecteur(); }');
    w('  }');
    w('}');
  }
  w('');
  w('void setup() {');
  w('  Serial.begin(115200);   // USB de l\'ESP32 : messages de diagnostic seulement');
  w('  Serial2.setRxBufferSize(1024);   // la lecture NFC bloque brièvement le relais');
  w('  Serial2.begin(${op.debit}, SERIAL_8N1, 16, 17);');
  _demarrageWifi(op, dbg: 'Serial.println').forEach(w);
  if (maj) {
    w('  pinMode(18, INPUT);');
    w('  digitalWrite(23, HIGH);');
    w('  pinMode(23, OUTPUT_OPEN_DRAIN);');
    w('  serveurMaj.begin();');
  }
  if (nfc) {
    w('  lecteurPresent = demarrerLecteur();');
    w('  etatLecteur();');
  }
  w('}');
  w('');
  w('void loop() {');
  if (maj) {
    w('  WiFiClient mise = serveurMaj.accept();');
    w('  if (mise) mettreAJourMega(mise);');
  }
  w('  WiFiClient nouveau = serveur.accept();');
  w('  if (nouveau) {');
  w('    client.stop();');
  w('    client = nouveau;');
  w('    client.setNoDelay(true);');
  w('    versArduino = "";');
  if (nfc) w('    etatLecteur();');
  w('  }');
  w('  static bool connecte = false;');
  w('  bool maintenant = client && client.connected();');
  w('  if (connecte && !maintenant) Serial2.println("STOP");   // tablette perdue');
  w('  connecte = maintenant;');
  w('  while (maintenant && client.available()) {');
  w('    char c = client.read();');
  w('    if (c == \'\\n\') {');
  if (nfc) w('      if (versArduino == "STOP") etatLecteur();   // l\'application redemande l\'état');
  w('      Serial2.println(versArduino);');
  w('      versArduino = "";');
  w('    }');
  w('    else if (c != \'\\r\' && versArduino.length() < 80) versArduino += c;');
  w('  }');
  w('  while (Serial2.available()) {');
  w('    char c = Serial2.read();');
  w('    if (c == \'\\n\') { if (maintenant) client.println(versAppli); versAppli = ""; }');
  w('    else if (c != \'\\r\' && versAppli.length() < 120) versAppli += c;');
  w('  }');
  if (nfc) w('  gererNfc();');
  w('}');
  return o.toString();
}

/// Cartes proposées pour le croquis de pilotage.
const Map<String, String> kCartesCibles = {
  'arduino_uno': 'Arduino Uno',
  'arduino_mega': 'Arduino Mega 2560',
  'esp32': 'ESP32 DevKit (CP2102)',
  'autre': 'Autre carte (AVR générique)',
};

String nomCarte(String type) => kCartesCibles[type] ?? type;

const Set<int> _pwmUno = {3, 5, 6, 9, 10, 11};
const Set<int> _pwmMega = {2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 44, 45, 46};

/// Pourquoi la broche [p] ne convient pas à la carte [type] ; null si elle convient.
String? problemeBrocheCible(String type, PinCarte p, {bool pwm = false}) {
  switch (type) {
    case 'arduino_uno':
      if (p.numero > 19) return 'n\'existe pas sur l\'Arduino Uno (D0–D13, A0–A5).';
      if (pwm && !_pwmUno.contains(p.numero)) return 'sans PWM sur l\'Uno (PWM : 3, 5, 6, 9, 10, 11) : pas de réglage de vitesse.';
    case 'arduino_mega':
      if (p.numero > 69) return 'n\'existe pas sur l\'Arduino Mega.';
      if (pwm && !_pwmMega.contains(p.numero)) return 'sans PWM sur le Mega (PWM : 2–13, 44–46) : pas de réglage de vitesse.';
    case 'esp32':
      if (p.broche.startsWith('A')) return 'broche analogique Arduino : utiliser un GPIO de l\'ESP32.';
      if (!kGpioEsp32.contains(p.numero)) return 'GPIO${p.numero} absent ou réservé sur l\'ESP32 DevKit (flash, USB-série, BOOT).';
  }
  return null;
}
