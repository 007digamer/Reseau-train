// V3.1 : liaison sans boucle de redémarrage, croquis NFC.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/services/liaison.dart';
import 'package:reseaux/services/nfc.dart';

class CarteTest implements TransportSerie {
  int ouvertures = 0, fermetures = 0;
  bool branchee = true;
  final envoye = <String>[];
  final ctl = StreamController<String>.broadcast(sync: true);
  @override
  Future<List<PortSerie>> lister() async => branchee ? const [PortSerie('0', 'Uno')] : const [];
  @override
  Future<void> ouvrir(PortSerie p, int baud) async => ouvertures++;
  @override
  Stream<String> get texte => ctl.stream;
  @override
  Future<void> ecrire(String t) async => envoye.add(t.trim());
  @override
  Future<void> fermer() async => fermetures++;
}

Future<void> attendre(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('USB : une carte muette n\'est pas redémarrée en boucle', () async {
    final carte = CarteTest();
    final l = Liaison(fabrique: (_) => carte, periode: const Duration(milliseconds: 5));
    await l.connecter();
    carte.ctl.add('PRET Reseaux 3\n');
    expect(l.prete, isTrue);
    await attendre(150);
    expect(l.muette, isTrue);
    expect(l.prete, isFalse);
    expect(l.etat, EtatLiaison.connexion);
    expect(carte.ouvertures, 1);
    expect(carte.fermetures, 0, reason: 'le port reste ouvert');
    // Elle reparle : reprise sans réouverture.
    carte.ctl.add('OK\n');
    expect((l.prete, l.muette, carte.ouvertures), (true, false, 1));
    // Débranchée pendant le silence : port fermé.
    carte.branchee = false;
    await attendre(150);
    expect(l.etat, EtatLiaison.coupee);
    expect(l.message, 'Carte débranchée');
    await l.deconnecter();
  });

  test('redémarrage spontané signalé, état du lecteur NFC suivi', () async {
    final carte = CarteTest();
    final l = Liaison(fabrique: (_) => carte, periode: const Duration(hours: 1));
    await l.connecter();
    // Démarrage normal (ancien et nouveau croquis) : aucun redémarrage compté.
    carte.ctl.add('OK:PN532\nPRET Reseaux 3\nOK\n');
    expect((l.redemarrages, l.lecteurNfc), (0, true));
    carte.ctl.add('PRET Reseaux 3\n');
    expect((l.redemarrages, l.lecteurNfc, l.prete), (1, null, true));
    expect(l.message, contains('redémarré'));
    carte.ctl.add('ERR:PN532 bus I2C bloque, nouvel essai dans 5 s\n');
    expect(l.lecteurNfc, isFalse);
    carte.ctl.add('OK:PN532\n');
    expect(l.lecteurNfc, isTrue);
    expect(l.message, startsWith('Connecté'));
    await l.deconnecter();
  });

  test('croquis NFC : bus gardé, PRET avant le lecteur, nouvel essai', () {
    final code = croquisLecteurNfc('arduino_uno');
    expect(code, contains('Wire.setWireTimeout(200000, true)'));
    expect(code, contains('&len, 100)'));
    expect(code.indexOf('envoyer("PRET Reseaux 3");'), lessThan(code.indexOf('lecteurPresent = demarrerLecteur();')));
    expect(code, contains('lecteurRepond() && demarrerLecteur()'));
    expect(croquisLecteurNfc('esp32'), contains('Wire.begin(21, 22);'));
  });
}
