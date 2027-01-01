// V5.6 : réglages du croquis à téléverser (Wi-Fi, temps, fonctions, lecteur
// PN532). Les valeurs par défaut reproduisent exactement le croquis des
// versions précédentes ; seules les valeurs modifiées sont enregistrées.

import 'dart:convert';

/// Plages admises (min, max) : mêmes bornes pour l'interface et pour la
/// génération, afin qu'un croquis ne sorte jamais avec une valeur absurde.
const Map<String, (int, int)> kPlagesCroquis = {
  'impulsionMs': (50, 1000),
  'reposMs': (50, 2000),
  'chienMs': (1000, 30000),
  'port': (1, 65535),
  'scanMs': (10, 1000),
  'delaiLectureMs': (20, 2000),
  'absences': (1, 20),
};

/// Débits proposés par l'application (réglage USB de l'onglet Trains > Avancé).
const List<int> kDebitsCroquis = [9600, 115200];

class OptionsCroquis {
  // --- Wi-Fi ---
  /// « ap » : la carte crée son réseau ; « station » : elle rejoint la box.
  String modeWifi;
  String ssid;
  String cle;
  int port;

  /// Mode « station » : adresse fixe (sinon DHCP) et passerelle (la box).
  String ipFixe;
  String passerelle;

  // --- Sécurité et temps ---
  int impulsionMs; // durée d'une impulsion de bobine d'aiguillage
  int reposMs; // recharge entre deux aiguillages
  int chienMs; // sans nouvelle de l'application : traction coupée (5 s par défaut)
  int debit; // bauds de la liaison série (USB et pont)

  // --- Fonctions incluses ---
  bool boutons, lumieres, feux, passages, detecteurs, son;

  /// Messages « DBG » (état des bobines) renvoyés à l'application.
  bool debogage;

  /// V6.4 : un seul relais collé à la fois (l'ancien est coupé avant).
  bool unSeulRelais;

  // --- Lecteur PN532 ---
  /// Avec le pont ESP32 : le PN532 est branché sur l'ESP32 (et non sur l'Arduino).
  bool nfcSurEsp;

  /// Broches I2C / signaux ; null = valeur par défaut de la carte.
  int? sda, scl, irq, reset;
  int scanMs; // pause entre deux lectures
  int? delaiLectureMs; // attente d'un tag ; null = 500 ms (100 ms sur le pont)
  int absences; // lectures vides avant « LIBRE »

  OptionsCroquis({
    this.modeWifi = 'ap',
    this.ssid = 'Reseaux',
    this.cle = 'trains1234',
    this.port = 3333,
    this.ipFixe = '',
    this.passerelle = '',
    this.impulsionMs = 200,
    this.reposMs = 150,
    this.chienMs = 5000,
    this.debit = 115200,
    this.boutons = true,
    this.lumieres = true,
    this.feux = true,
    this.passages = true,
    this.detecteurs = true,
    this.son = true,
    this.debogage = true,
    this.unSeulRelais = true,
    this.nfcSurEsp = false,
    this.sda,
    this.scl,
    this.irq,
    this.reset,
    this.scanMs = 20,
    this.delaiLectureMs,
    this.absences = 3,
  });

  OptionsCroquis copie() => OptionsCroquis.fromJson(toJson());

  /// Reprend toutes les valeurs de [o] (le plan garde le même objet).
  void remplacer(OptionsCroquis o) {
    modeWifi = o.modeWifi;
    ssid = o.ssid;
    cle = o.cle;
    port = o.port;
    ipFixe = o.ipFixe;
    passerelle = o.passerelle;
    impulsionMs = o.impulsionMs;
    reposMs = o.reposMs;
    chienMs = o.chienMs;
    debit = o.debit;
    boutons = o.boutons;
    lumieres = o.lumieres;
    feux = o.feux;
    passages = o.passages;
    detecteurs = o.detecteurs;
    son = o.son;
    debogage = o.debogage;
    unSeulRelais = o.unSeulRelais;
    nfcSurEsp = o.nfcSurEsp;
    sda = o.sda;
    scl = o.scl;
    irq = o.irq;
    reset = o.reset;
    scanMs = o.scanMs;
    delaiLectureMs = o.delaiLectureMs;
    absences = o.absences;
  }

  bool get station => modeWifi == 'station';

  /// Délai d'attente d'un tag : 500 ms sur la carte principale, 100 ms sur le
  /// pont (la lecture bloque le relais des lignes série).
  int delaiLecture({bool pont = false}) => delaiLectureMs ?? (pont ? 100 : 500);

  /// Octets d'une adresse IPv4 « a.b.c.d » ; null si elle est invalide.
  static List<int>? octets(String s) {
    final p = s.trim().split('.');
    if (p.length != 4) return null;
    final r = <int>[];
    for (final x in p) {
      final n = int.tryParse(x);
      if (n == null || n < 0 || n > 255 || x.length > 3) return null;
      r.add(n);
    }
    return r;
  }

  /// Problèmes bloquants des valeurs (texte vide = tout va bien).
  List<String> verifier() {
    final r = <String>[];
    void plage(String cle, int v, String nom) {
      final p = kPlagesCroquis[cle]!;
      if (v < p.$1 || v > p.$2) r.add('$nom : entre ${p.$1} et ${p.$2}.');
    }

    if (ssid.isEmpty || ssid.length > 32) r.add('Nom du réseau : 1 à 32 caractères.');
    if (cle.length < 8 || cle.length > 63) r.add('Mot de passe Wi-Fi : 8 à 63 caractères.');
    plage('port', port, 'Port TCP');
    plage('impulsionMs', impulsionMs, 'Impulsion d\'aiguillage (ms)');
    plage('reposMs', reposMs, 'Repos entre aiguillages (ms)');
    plage('chienMs', chienMs, 'Chien de garde (ms)');
    plage('scanMs', scanMs, 'Pause entre lectures NFC (ms)');
    if (delaiLectureMs != null) plage('delaiLectureMs', delaiLectureMs!, 'Attente d\'un tag (ms)');
    plage('absences', absences, 'Lectures vides avant « LIBRE »');
    if (!kDebitsCroquis.contains(debit)) r.add('Débit série : 9600 ou 115200 bauds.');
    if (station && ipFixe.isNotEmpty) {
      if (octets(ipFixe) == null) r.add('Adresse IP fixe invalide (format 192.168.1.50).');
      if (octets(passerelle) == null) r.add('Une IP fixe demande aussi la passerelle (l\'adresse de la box).');
    }
    return r;
  }

  Map<String, dynamic> toJson() {
    final d = OptionsCroquis();
    final j = <String, dynamic>{};
    void s(String k, Object? v, Object? defaut) {
      if (v != defaut) j[k] = v;
    }

    s('mode_wifi', modeWifi, d.modeWifi);
    s('ssid', ssid, d.ssid);
    s('cle', cle, d.cle);
    s('port', port, d.port);
    s('ip_fixe', ipFixe, d.ipFixe);
    s('passerelle', passerelle, d.passerelle);
    s('impulsion_ms', impulsionMs, d.impulsionMs);
    s('repos_ms', reposMs, d.reposMs);
    s('chien_ms', chienMs, d.chienMs);
    s('debit', debit, d.debit);
    s('boutons', boutons, d.boutons);
    s('lumieres', lumieres, d.lumieres);
    s('feux', feux, d.feux);
    s('passages', passages, d.passages);
    s('detecteurs', detecteurs, d.detecteurs);
    s('son', son, d.son);
    s('debogage', debogage, d.debogage);
    s('un_seul_relais', unSeulRelais, d.unSeulRelais);
    s('nfc_sur_esp', nfcSurEsp, d.nfcSurEsp);
    s('nfc_sda', sda, null);
    s('nfc_scl', scl, null);
    s('nfc_irq', irq, null);
    s('nfc_reset', reset, null);
    s('nfc_scan_ms', scanMs, d.scanMs);
    s('nfc_delai_ms', delaiLectureMs, null);
    s('nfc_absences', absences, d.absences);
    return j;
  }

  factory OptionsCroquis.fromJson(Object? source) {
    final j = source is Map ? source : const {};
    final d = OptionsCroquis();
    int n(String k, int defaut) => j[k] is num ? (j[k] as num).toInt() : defaut;
    int? nn(String k) => j[k] is num ? (j[k] as num).toInt() : null;
    bool b(String k, bool defaut) => j[k] is bool ? j[k] as bool : defaut;
    String t(String k, String defaut) => j[k] is String ? j[k] as String : defaut;
    return OptionsCroquis(
      modeWifi: t('mode_wifi', d.modeWifi) == 'station' ? 'station' : 'ap',
      ssid: t('ssid', d.ssid),
      cle: t('cle', d.cle),
      port: n('port', d.port),
      ipFixe: t('ip_fixe', d.ipFixe),
      passerelle: t('passerelle', d.passerelle),
      impulsionMs: n('impulsion_ms', d.impulsionMs),
      reposMs: n('repos_ms', d.reposMs),
      chienMs: n('chien_ms', d.chienMs),
      debit: n('debit', d.debit),
      boutons: b('boutons', d.boutons),
      lumieres: b('lumieres', d.lumieres),
      feux: b('feux', d.feux),
      passages: b('passages', d.passages),
      detecteurs: b('detecteurs', d.detecteurs),
      son: b('son', d.son),
      debogage: b('debogage', d.debogage),
      unSeulRelais: b('un_seul_relais', d.unSeulRelais),
      nfcSurEsp: b('nfc_sur_esp', d.nfcSurEsp),
      sda: nn('nfc_sda'),
      scl: nn('nfc_scl'),
      irq: nn('nfc_irq'),
      reset: nn('nfc_reset'),
      scanMs: n('nfc_scan_ms', d.scanMs),
      delaiLectureMs: nn('nfc_delai_ms'),
      absences: n('nfc_absences', d.absences),
    );
  }
}

/// V7.1 : document de plan exporté sans le mot de passe Wi-Fi du croquis.
String sansMotDePasseWifi(String document) {
  final j = jsonDecode(document) as Map<String, dynamic>;
  final electrique = j['electrique'];
  if (electrique is Map && electrique['croquis'] is Map) (electrique['croquis'] as Map).remove('cle');
  return const JsonEncoder.withIndent('  ').convert(j);
}
