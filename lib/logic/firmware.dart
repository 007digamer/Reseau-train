// Croquis « pilotage » de la carte : exécute les commandes de l'application
// (voir protocole.dart) sur le matériel déduit du câblage, gère les boutons
// physiques sans la tablette et, en option, le lecteur NFC PN532.
//
// Sécurités : les bobines d'aiguillage ne reçoivent que des impulsions
// brèves, une à la fois ; sans nouvelle de l'application pendant 3 s, la
// traction est coupée.
import '../model/cablage.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'arduino_codegen.dart';
import 'protocole.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

const int kImpulsionMs = 200;
const int kChienDeGardeMs = 3000;

/// Broches du PN532 (I2C) par type de carte : SDA, SCL, IRQ, RSTO.
class BrochesNfc {
  final int sda, scl, irq, reset;
  const BrochesNfc(this.sda, this.scl, this.irq, this.reset);
}

BrochesNfc brochesNfc(String typeCarte) => switch (typeCarte) {
      'esp32' => const BrochesNfc(21, 22, 4, 13),
      'arduino_mega' => const BrochesNfc(20, 21, 2, 3),
      _ => const BrochesNfc(18, 19, 2, 3), // Uno : SDA = A4, SCL = A5
    };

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
    {String? carte, bool nfc = false, String ssid = 'Reseaux', String motDePasse = 'trains1234'}) {
  ComposantInstance? k = carte == null ? null : l.cablage.composant(carte);
  for (final c in l.cablage.composants) {
    if (k == null && (c.def?.estCarte ?? false)) k = c;
  }
  final warn = <String>[];
  final type = k?.type ?? 'arduino_mega';
  final esp = type == 'esp32';
  if (k == null) warn.add('Aucune carte dans le câblage : croquis vide pour un Mega.');
  final m = deduireMateriel(l, def, topo, carte: k?.id);
  final relais = relaisLibres(m), lumieres = lumieresLibres(m);
  final aigs = m.aiguillages.keys.toList();
  final secs = m.sections.keys.toList();
  final plaques = m.plaques.keys.toList();

  // Contrôles de broches.
  final utilisees = <int, String>{};
  void utilise(PinCarte? p, String quoi) {
    if (p == null) return;
    utilisees[p.numero] = quoi;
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
      utilise(p, 'section ${s.sectionId}');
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
      utilise(x, 'plaque ${p.railId}');
    }
  }
  for (final e in m.boutons.entries) {
    utilise(e.value, 'bouton ${e.key}');
    if (esp && const {34, 35, 36, 39}.contains(e.value.numero)) {
      warn.add('Bouton ${e.key} sur GPIO${e.value.numero} : pas de résistance interne, en ajouter une (10 kΩ vers 3,3 V).');
    }
  }
  final bn = brochesNfc(type);
  if (nfc) {
    for (final p in [bn.sda, bn.scl, bn.irq, bn.reset]) {
      if (utilisees.containsKey(p)) warn.add('Broche $p partagée entre le lecteur NFC et ${utilisees[p]}.');
    }
  }

  final o = StringBuffer();
  void w(String s) => o.writeln(s);
  w('// Généré par Réseaux V3 — croquis de pilotage');
  w('// Carte : ${k?.nom ?? 'Arduino Mega'} ($type)');
  for (final x in warn) {
    w('// ⚠ $x');
  }
  if (nfc) {
    w('// Bibliothèques : « Adafruit PN532 » et « Adafruit BusIO ».');
    w('// PN532 en I2C : SDA=${bn.sda} SCL=${bn.scl} IRQ=${bn.irq} RSTO=${bn.reset}');
  }
  w('#include <Arduino.h>');
  if (esp) w('#include <WiFi.h>');
  if (nfc) {
    w('#include <Wire.h>');
    w('#include <Adafruit_PN532.h>');
  }
  w('');
  // Déclaré en tête : l'IDE Arduino ajoute ses prototypes avant les fonctions.
  w('struct Tampon { char t[64]; int n; };');
  w('const unsigned long IMPULSION_MS = $kImpulsionMs;');
  w('const unsigned long REPOS_MS = 150;          // recharge entre deux aiguillages');
  w('const unsigned long CHIEN_DE_GARDE_MS = $kChienDeGardeMs;');
  if (esp) {
    w('const char* WIFI_NOM = ${_chaine(ssid)};');
    w('const char* WIFI_CLE = ${_chaine(motDePasse)};  // 8 caractères minimum');
    w('WiFiServer serveur($kPortWifi);');
    w('WiFiClient client;');
  }
  w('unsigned long dernierMessage = 0;');
  w('bool tractionActive = false;');
  w('');
  w('void envoyer(const String& s) {');
  w('  Serial.println(s);');
  if (esp) w('  if (client && client.connected()) client.println(s);');
  w('}');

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
  w('int chercher(const char* const* ids, int n, const char* id) {');
  w('  for (int i = 0; i < n; i++) if (strcmp(ids[i], id) == 0) return i;');
  w('  return -1;');
  w('}');

  // Aiguillages : file d'impulsions non bloquante.
  w('');
  w('// --- Aiguillages ---');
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
  w('      envoyer(String("ETAT AIG ") + ID_AIG[enCoursAig] + " " + enCoursEtat);');
  w('      enCoursAig = -1; finRepos = t;');
  w('    }');
  w('  } else if (tete != queue && t - finRepos >= REPOS_MS) {');
  w('    int a = fileAig[tete], e = fileEtat[tete]; tete = (tete + 1) % FILE_MAX;');
  w('    if (bobine(a, e, true)) { enCoursAig = a; enCoursEtat = e; finImpulsion = t; }');
  w('    else envoyer(String("ERR:position non cablee ") + ID_AIG[a]);');
  w('  }');
  w('}');

  // Sections.
  w('');
  w('// --- Traction ---');
  w('int pctSection[${secs.isEmpty ? 1 : secs.length}];');
  w('void section(int i, int pct, bool avant) {');
  w('  pct = constrain(pct, 0, 100);');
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
        action.add('relais($i, !etatREL[$i]);');
        action.add('envoyer(String("ETAT REL ${cle.replaceFirst('/', ' ')} ") + (etatREL[$i] ? 1 : 0));');
      }
    } else if (cible.startsWith('lum:')) {
      final cle = cible.substring(4);
      final i = lumieres.keys.toList().indexOf(cle);
      if (i >= 0) {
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

  // Détecteurs : non utilisés par le pilotage direct.
  if (nfc) {
    w('');
    w('// --- Lecteur NFC PN532 (I2C) ---');
    w('Adafruit_PN532 lecteur(${bn.irq}, ${bn.reset});');
    w('bool lecteurPresent = false, tagPresent = false;');
    w('unsigned long dernierScan = 0, dernierEssai = 0;');
    w('int absences = 0, echecsBus = 0;');
    w('void etatLecteur() {');
    w('  if (lecteurPresent) envoyer("OK:PN532");');
    w('  else envoyer("ERR:PN532 introuvable (cablage ou interrupteurs I2C)");');
    w('}');
    w('// Vrai si le bus I2C est resté bloqué : sans délai de garde, la carte se figerait.');
    w('bool busBloque() {');
    w('#if defined(ARDUINO_ARCH_AVR)');
    w('  if (Wire.getWireTimeoutFlag()) { Wire.clearWireTimeoutFlag(); return true; }');
    w('#endif');
    w('  return false;');
    w('}');
    w('bool demarrerLecteur() {');
    w(esp ? '  Wire.begin(${bn.sda}, ${bn.scl});' : '  Wire.begin();');
    w('#if defined(ARDUINO_ARCH_AVR)');
    w('  Wire.setWireTimeout(200000, true);   // 200 ms (le PN532 étire l\'horloge) puis remise à zéro du bus');
    w('  Wire.clearWireTimeoutFlag();');
    w('#endif');
    w('  lecteur.begin();');
    w('  if (lecteur.getFirmwareVersion() == 0) { busBloque(); return false; }');
    w('  lecteur.SAMConfig();');
    w('  lecteur.setPassiveActivationRetries(1);');
    w('  busBloque();   // un étirement d\'horloge au démarrage n\'est pas une panne');
    w('  return true;');
    w('}');
    w('// Le lecteur répond-il à son adresse ? (il peut ignorer le premier appel au réveil)');
    w('bool lecteurRepond() {');
    w('  for (int i = 0; i < 3; i++) {');
    w('    Wire.beginTransmission(0x24);');
    w('    if (Wire.endTransmission() == 0) return true;');
    w('    delay(5);');
    w('  }');
    w('  busBloque();');
    w('  return false;');
    w('}');
    w('void gererNfc() {');
    w('  if (enCoursAig >= 0) return;');
    w('  if (!lecteurPresent) {   // nouvel essai toutes les 5 s, sans redémarrer la carte');
    w('    if (millis() - dernierEssai < 5000) return;');
    w('    dernierEssai = millis();');
    w('    if (lecteurRepond() && demarrerLecteur()) { lecteurPresent = true; etatLecteur(); }');
    w('    return;');
    w('  }');
    w('  if (millis() - dernierScan < 300) return;');
    w('  dernierScan = millis();');
    w('  uint8_t uid[7]; uint8_t len = 0;');
    w('  bool lu = lecteur.readPassiveTargetID(PN532_MIFARE_ISO14443A, uid, &len, 100);');
    w('  busBloque();   // le délai de garde remet le bus à zéro ; ce n\'est pas une erreur en soi');
    w('  if (!lu && ++echecsBus >= 30) {   // ~10 s sans tag : le lecteur répond-il encore ?');
    w('    echecsBus = 0;');
    w('    if (lecteur.getFirmwareVersion() == 0) {');
    w('      lecteurPresent = false; tagPresent = false; dernierEssai = millis();');
    w('      envoyer("ERR:PN532 ne repond plus, nouvel essai dans 5 s");');
    w('      return;');
    w('    }');
    w('  }');
    w('  if (lu) echecsBus = 0;');
    w('  if (lu && len <= 7) {');
    w('    String s = "UID:";');
    w('    for (uint8_t i = 0; i < len; i++) { if (uid[i] < 0x10) s += \'0\'; s += String(uid[i], HEX); }');
    w('    s.toUpperCase();');
    w('    envoyer(s);');
    w('    tagPresent = true; absences = 0;');
    w('  } else if (tagPresent && ++absences >= 3) {');
    w('    tagPresent = false;');
    w('    envoyer("LIBRE");');
    w('  }');
    w('}');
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
  w('  if (!strcmp(cmd, "STOP")) { toutArreter(); ${nfc ? 'etatLecteur(); ' : ''}envoyer("OK"); return; }');
  w('  if (!a || !b) { envoyer("ERR:commande incomplete"); return; }');
  w('  int i = -1;');
  w('  if (!strcmp(cmd, "AIG") && (i = chercher(ID_AIG, NB_AIG, a)) >= 0) {');
  w('    if (!demanderAiguillage(i, atoi(b))) { envoyer("ERR:file pleine"); return; }');
  w('  } else if (!strcmp(cmd, "SEC") && c && (i = chercher(ID_SEC, NB_SEC, a)) >= 0) {');
  w('    section(i, atoi(b), c[0] != \'R\');');
  w('    tractionActive = false;');
  w('    for (int s = 0; s < NB_SEC; s++) if (pctSection[s] > 0) tractionActive = true;');
  w('  } else if (!strcmp(cmd, "PLQ") && (i = chercher(ID_PLQ, NB_PLQ, a)) >= 0) {');
  w('    tournerPlaque(i, atoi(b));');
  w('  } else if (!strcmp(cmd, "LUM") && (i = chercher(ID_LUM, NB_LUM, a)) >= 0) {');
  w('    lumiere(i, atoi(b) != 0);');
  w('  } else if (!strcmp(cmd, "REL") && c) {');
  w('    char cle[32];');
  w('    snprintf(cle, sizeof(cle), "%s/%s", a, b);');
  w('    if ((i = chercher(ID_REL, NB_REL, cle)) < 0) { envoyer("ERR:relais inconnu"); return; }');
  w('    relais(i, atoi(c) != 0);');
  w('  } else { envoyer("ERR:element inconnu"); return; }');
  w('  envoyer("OK");');
  w('}');
  w('void lire(Stream& flux, Tampon& tp) {');
  w('  while (flux.available()) {');
  w('    char ch = flux.read();');
  w('    if (ch == \'\\n\') { tp.t[tp.n] = 0; tp.n = 0; executer(tp.t); }');
  w('    else if (ch != \'\\r\' && tp.n < 63) tp.t[tp.n++] = ch;');
  w('  }');
  w('}');
  w('Tampon tamponUsb = {{0}, 0};');
  if (esp) w('Tampon tamponWifi = {{0}, 0};');

  // setup.
  w('');
  w('void setup() {');
  w('  Serial.begin(115200);');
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
  init.forEach(w);
  w('  for (int i = 0; i < NB_BTN; i++) pinMode(BROCHE_BTN[i], INPUT_PULLUP);');
  if (esp) {
    w('  WiFi.softAP(WIFI_NOM, WIFI_CLE);   // adresse de la carte : 192.168.4.1');
    w('  serveur.begin();');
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
  w('  gererPlaques();');
  w('  gererBoutons();');
  if (nfc) w('  gererNfc();');
  w('}');

  var code = o.toString();
  // Avertissements ajoutés pendant la génération (boutons).
  for (final x in warn) {
    if (!code.contains('// ⚠ $x')) code = code.replaceFirst('#include <Arduino.h>', '// ⚠ $x\n#include <Arduino.h>');
  }
  return CodeArduino(code, warn);
}

/// Croquis complet pour une carte qui ne porte que le lecteur NFC.
String croquisLecteurNfc(String typeCarte) {
  final l = Layout(id: 'nfc', nom: 'Lecteur NFC')
    ..cablage.composants.add(ComposantInstance(id: 'M', type: typeCarte, nom: 'Lecteur NFC ($typeCarte)'));
  TrackDef inconnu(String id) => TrackDef.inconnu(id);
  return genererFirmware(l, inconnu, calculerTopologie(l, inconnu), nfc: true).code;
}
