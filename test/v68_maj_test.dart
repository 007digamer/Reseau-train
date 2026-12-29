// V6.8 — Mise à jour du Mega par Wi-Fi : fichier .hex et chargeur simulé.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/services/televersement.dart';

String ligne(int type, int adresse, List<int> d) {
  final b = [d.length, adresse >> 8, adresse & 0xff, type, ...d];
  b.add((-b.fold(0, (a, x) => a + x)) & 0xff);
  return ':${b.map((x) => x.toRadixString(16).padLeft(2, '0')).join()}';
}

/// Chargeur STK500v2 du Mega : efface les pages dans l'ordre, comme le vrai.
class FauxMega {
  final flash = Uint8List(8192)..fillRange(0, 8192, 0);
  int adresse = 0, efface = 0, muet = 2;
  bool quitte = false;
  final sortie = StreamController<List<int>>();
  final List<int> _recu = [];

  void recevoir(List<int> o) {
    _recu.addAll(o);
    final n = (_recu[2] << 8) | _recu[3];
    final m = _recu.sublist(0, n + 6);
    _recu.clear();
    expect(m.fold(0, (a, x) => a ^ x), 0);
    final c = m.sublist(5, n + 5);
    if (muet > 0) {
      muet--;
      return;
    }
    var rep = <int>[c[0], 0];
    switch (c[0]) {
      case 0x06:
        adresse = (((c[1] << 24) | (c[2] << 16) | (c[3] << 8) | c[4]) << 1) & 0xffffff;
      case 0x13:
        flash.fillRange(efface, efface + 256, 0xff);
        efface += 256;
        flash.setRange(adresse, adresse + ((c[1] << 8) | c[2]), c, 10);
      case 0x14:
        final t = (c[1] << 8) | c[2];
        rep = [0x14, 0, ...flash.sublist(adresse, adresse + t), 0];
      case 0x11:
        quitte = true;
    }
    final r = [0x1b, m[1], rep.length >> 8, rep.length & 0xff, 0x0e, ...rep];
    r.add(r.fold(0, (a, x) => a ^ x));
    // Réponse coupée en deux, comme sur le réseau.
    sortie.add(r.sublist(0, 3));
    sortie.add(r.sublist(3));
  }
}

void main() {
  test('fichier .hex : trous comblés, somme vérifiée, chargeur protégé', () {
    final hex = [ligne(0, 0, [1, 2]), ligne(0, 4, [5]), ligne(1, 0, [])].join('\r\n');
    expect(lireHex(hex), [1, 2, 0xff, 0xff, 5]);
    expect(() => lireHex('bonjour'), throwsA(isA<ErreurTeleversement>()));
    expect(() => lireHex(':0100000001FF\n:00000001FF'), throwsA(isA<ErreurTeleversement>()));
    expect(() => lireHex([ligne(4, 0, [0, 3]), ligne(0, 0xE000, [1]), ligne(1, 0, [])].join('\n')),
        throwsA(isA<ErreurTeleversement>()));
  });

  test('fichier d\'un Uno refusé', () {
    Uint8List vecteurs(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) ...[0x0c, 0x94, 0, 0]]);
    expect(compilePourMega(vecteurs(57)), isTrue);
    expect(compilePourMega(Uint8List.fromList([...vecteurs(26), ...Uint8List(300)])), isFalse);
  });

  test('envoi complet : écriture, relecture, redémarrage', () async {
    final mega = FauxMega();
    final image = Uint8List.fromList([for (var i = 0; i < 1000; i++) i % 251]);
    final p = Programmateur(mega.sortie.stream, mega.recevoir);
    var dernier = 0.0;
    await p.televerser(image, progres: (x, _) => dernier = x);
    expect(mega.flash.sublist(0, 1000), image);
    expect(mega.quitte, isTrue);
    expect(dernier, 1.0);
    await p.fermer();
  });

  test('croquis du pont : mise à jour pour un Mega seulement', () {
    final mega = croquisPontEsp32(typeArduino: 'arduino_mega');
    expect(mega, contains('WiFiServer serveurMaj(3334);'));
    expect(mega, contains('Serial1.begin(115200, SERIAL_8N1, 19, 18);'));
    expect(mega, contains('pinMode(23, OUTPUT_OPEN_DRAIN);'));
    expect(croquisPontEsp32(typeArduino: 'arduino_uno'), isNot(contains('serveurMaj')));
  });
}
