// V6.8 — Mise à jour du croquis d'un Arduino Mega par Wi-Fi.
//
// Le pont ESP32 redémarre le Mega puis relaie les octets ; l'application parle
// directement à son chargeur de démarrage (protocole STK500v2, comme l'IDE
// Arduino). Le croquis est compilé à part : « Croquis › Exporter les binaires
// compilés » donne le fichier .hex.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

class ErreurTeleversement implements Exception {
  ErreurTeleversement(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Mémoire du Mega 2560 disponible pour un croquis (chargeur : 8 Ko).
const int kFlashMega = 256 * 1024 - 8192;
const int _page = 256;

/// Image binaire d'un fichier Intel HEX, à partir de l'adresse 0.
Uint8List lireHex(String texte) {
  final octets = <int, int>{};
  var base = 0, fin = false, max = 0;
  for (final brute in texte.split('\n')) {
    final l = brute.trim();
    if (l.isEmpty || fin) continue;
    if (!l.startsWith(':') || l.length < 11 || l.length.isEven) throw ErreurTeleversement('Ce n\'est pas un fichier .hex.');
    final b = <int>[];
    for (var i = 1; i < l.length; i += 2) {
      final v = int.tryParse(l.substring(i, i + 2), radix: 16);
      if (v == null) throw ErreurTeleversement('Fichier .hex abîmé.');
      b.add(v);
    }
    if (b.length != b[0] + 5 || b.fold(0, (a, x) => a + x) & 0xff != 0) throw ErreurTeleversement('Fichier .hex abîmé.');
    final adresse = (b[1] << 8) | b[2];
    switch (b[3]) {
      case 0:
        for (var i = 0; i < b[0]; i++) {
          final a = base + adresse + i;
          if (a >= kFlashMega) {
            throw ErreurTeleversement('Fichier trop grand : choisis le .hex SANS « with_bootloader » dans le nom.');
          }
          octets[a] = b[4 + i];
          if (a + 1 > max) max = a + 1;
        }
      case 1:
        fin = true;
      case 2:
        base = ((b[4] << 8) | b[5]) << 4;
      case 4:
        base = ((b[4] << 8) | b[5]) << 16;
    }
  }
  if (!fin || max == 0) throw ErreurTeleversement('Fichier .hex incomplet.');
  final image = Uint8List(max)..fillRange(0, max, 0xff);
  octets.forEach((a, v) => image[a] = v);
  return image;
}

/// Le Mega 2560 commence par 57 sauts (vecteurs d'interruption) : un fichier
/// compilé pour un Uno (26 vecteurs) est refusé.
bool compilePourMega(Uint8List image) {
  if (image.length < 57 * 4) return false;
  for (var i = 0; i < 57; i++) {
    if (image[i * 4] != 0x0c || image[i * 4 + 1] != 0x94) return false;
  }
  return true;
}

class Programmateur {
  Programmateur(Stream<List<int>> entree, this.envoyer, {this.delai = const Duration(seconds: 5)}) {
    _abo = entree.listen((o) {
      _recu.addAll(o);
      _decoder();
    }, onError: (Object _) => _couper(), onDone: _couper);
  }

  final void Function(List<int>) envoyer;
  final Duration delai;
  late final StreamSubscription<List<int>> _abo;
  final List<int> _recu = [];
  Completer<List<int>>? _attente;
  int _seq = 0;

  Future<void> fermer() => _abo.cancel();

  void _couper() {
    final a = _attente;
    _attente = null;
    a?.completeError(ErreurTeleversement('Connexion coupée pendant l\'envoi : recommence.'));
  }

  /// Message : 1B, numéro, taille (2), 0E, corps, somme (ou exclusif).
  void _decoder() {
    while (true) {
      final debut = _recu.indexOf(0x1b);
      if (debut < 0) return _recu.clear();
      _recu.removeRange(0, debut);
      if (_recu.length < 5) return;
      final n = (_recu[2] << 8) | _recu[3];
      if (_recu[4] != 0x0e || n > 300) {
        _recu.removeAt(0);
        continue;
      }
      if (_recu.length < n + 6) return;
      final message = _recu.sublist(0, n + 6);
      if (message.fold(0, (a, x) => a ^ x) != 0) {
        _recu.removeAt(0);
        continue;
      }
      _recu.removeRange(0, n + 6);
      final a = _attente;
      if (a != null && message[1] == _seq) {
        _attente = null;
        a.complete(message.sublist(5, n + 5));
      }
    }
  }

  Future<List<int>> _commande(List<int> corps, {Duration? attente}) async {
    _seq = (_seq + 1) & 0xff;
    final m = [0x1b, _seq, corps.length >> 8, corps.length & 0xff, 0x0e, ...corps];
    m.add(m.fold(0, (a, x) => a ^ x));
    final c = _attente = Completer<List<int>>();
    envoyer(m);
    final r = await c.future.timeout(attente ?? delai, onTimeout: () {
      _attente = null;
      throw ErreurTeleversement('Le Mega ne répond pas.');
    });
    if (r.length < 2 || r[0] != corps[0] || r[1] != 0) throw ErreurTeleversement('Le Mega a refusé une commande.');
    return r;
  }

  Future<void> _adresse(int octet) {
    final mot = (octet >> 1) | 0x80000000;
    return _commande([0x06, mot >> 24 & 0xff, mot >> 16 & 0xff, mot >> 8 & 0xff, mot & 0xff]);
  }

  /// Écrit puis relit [image]. [progres] : de 0 à 1.
  Future<void> televerser(Uint8List image, {void Function(double, String)? progres}) async {
    progres?.call(0, 'Recherche du Mega…');
    for (var essai = 1;; essai++) {
      try {
        await _commande([0x01], attente: const Duration(milliseconds: 600));
        break;
      } on ErreurTeleversement {
        if (essai >= 8) {
          throw ErreurTeleversement('Le Mega ne répond pas : vérifie les fils vers RX0, TX0 et RESET, puis recommence.');
        }
      }
    }
    await _commande([0x10, 200, 100, 25, 32, 0, 0x53, 3, 0xac, 0x53, 0, 0]);
    // Pages dans l'ordre depuis 0 : le chargeur efface au fur et à mesure.
    final pages = (image.length + _page - 1) ~/ _page;
    Uint8List page(int p) {
      final b = Uint8List(_page)..fillRange(0, _page, 0xff);
      b.setRange(0, math.min(_page, image.length - p * _page), image, p * _page);
      return b;
    }

    for (var p = 0; p < pages; p++) {
      await _adresse(p * _page);
      await _commande([0x13, _page >> 8, _page & 0xff, 0xc1, 10, 0x40, 0x4c, 0x20, 0, 0, ...page(p)]);
      progres?.call(0.6 * (p + 1) / pages, 'Écriture…');
    }
    for (var p = 0; p < pages; p++) {
      await _adresse(p * _page);
      final r = await _commande([0x14, _page >> 8, _page & 0xff, 0x20]);
      final attendu = page(p);
      for (var i = 0; i < _page; i++) {
        if (r.length < _page + 2 || r[i + 2] != attendu[i]) {
          throw ErreurTeleversement('Relecture différente : recommence l\'envoi.');
        }
      }
      progres?.call(0.6 + 0.4 * (p + 1) / pages, 'Vérification…');
    }
    await _commande([0x11, 1, 1]);
    progres?.call(1, 'Terminé : le Mega redémarre avec le nouveau croquis.');
  }
}

/// Envoie [image] au Mega à travers le pont ESP32 ([port] : port de mise à jour).
Future<void> televerserParWifi(String hote, int port, Uint8List image, {void Function(double, String)? progres}) async {
  final Socket s;
  try {
    s = await Socket.connect(hote, port, timeout: const Duration(seconds: 6));
  } on SocketException {
    throw ErreurTeleversement('Pont injoignable ($hote:$port). Vérifie le Wi-Fi et que le nouveau croquis du pont '
        'est bien sur l\'ESP32.');
  }
  s.setOption(SocketOption.tcpNoDelay, true);
  s.done.catchError((Object _) {});
  final p = Programmateur(s, s.add);
  try {
    await p.televerser(image, progres: progres);
    await s.flush();
  } finally {
    await p.fermer();
    s.destroy();
  }
}
