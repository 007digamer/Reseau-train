// V6.4 : un seul relais collé à la fois.
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/firmware.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/options_croquis.dart';

import 'firmware_test.dart' show plan, brochesAvr, resoudre, ecrire;

void main() {
  test('activé par défaut, désactivable et enregistré', () {
    expect(OptionsCroquis().unSeulRelais, isTrue);
    final o = OptionsCroquis()..unSeulRelais = false;
    expect(OptionsCroquis.fromJson(o.toJson()).unSeulRelais, isFalse);
  });

  test('le croquis coupe les autres relais seulement si la protection est active', () {
    for (final actif in [true, false]) {
      final l = plan('arduino_mega', brochesAvr);
      l.croquis.unSeulRelais = actif;
      final code = genererFirmware(l, resoudre, calculerTopologie(l, resoudre)).code;
      expect(code.contains('void libererRelais(int genre, int sauf) {'), actif);
      ecrire('v64_relais_$actif', code);
    }
  });
}
