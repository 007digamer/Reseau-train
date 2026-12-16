// Câblage du lecteur PN532 (I2C), cohérent avec les broches des croquis.
import 'firmware.dart';

class LigneCablage {
  final String module; // broche du PN532
  final String carte; // broche de la carte
  final String niveau;
  const LigneCablage(this.module, this.carte, this.niveau);
}

String nomBrocheNfc(String typeCarte, int n) {
  if (typeCarte == 'esp32') return 'GPIO$n';
  if (typeCarte == 'arduino_uno' && n >= 14) return 'A${n - 14}';
  return 'D$n';
}

List<LigneCablage> cablagePn532(String typeCarte, {BrochesNfc? broches}) {
  final b = broches ?? brochesNfc(typeCarte);
  final esp = typeCarte == 'esp32';
  final v = esp ? '3,3 V' : '5 V';
  String n(int p) => nomBrocheNfc(typeCarte, p);
  return [
    LigneCablage('VCC', esp ? '3V3' : '5V', 'alimentation $v'),
    const LigneCablage('GND', 'GND', 'masse commune'),
    LigneCablage('SDA', n(b.sda), 'données I2C, $v'),
    LigneCablage('SCL', n(b.scl), 'horloge I2C, $v'),
    LigneCablage('IRQ', n(b.irq), 'signal du lecteur, $v'),
    LigneCablage('RSTO', n(b.reset), 'réinitialisation, $v'),
  ];
}

const Map<String, String> kCartesNfc = {
  'arduino_mega': 'Arduino Mega 2560',
  'arduino_uno': 'Arduino Uno R3',
  'esp32': 'ESP32 DevKit',
};

const Map<String, String> kSourcesNfc = {
  'Notice du module V3 à interrupteurs (copie hébergée par DroneBot Workshop)':
      'https://forum.dronebotworkshop.com/wp-content/uploads/wpforo/attachments/3007/8847-Manual.pdf',
  'Notice Elechouse PN532 (alimentation ; ancienne carte à pastilles)':
      'https://www.elechouse.com/elechouse/images/product/PN532%20NFC%20Module/PN532%20NFC%20RFID%20Module%20Manual.pdf',
  'Guide Adafruit PN532 (I2C, IRQ, Mega 20/21)': 'https://learn.adafruit.com/adafruit-pn532-rfid-nfc',
  'Bibliothèque Adafruit PN532': 'https://github.com/adafruit/Adafruit-PN532',
  'ESP32 : broches I2C par défaut': 'https://docs.espressif.com/projects/arduino-esp32/en/latest/api/i2c.html',
  'ESP32 : fiche technique (tension maximale des broches)': 'https://documentation.espressif.com/esp32_datasheet_en.pdf',
};
