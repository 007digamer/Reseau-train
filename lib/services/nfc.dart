// V2 — Configurateur NFC (primitif) : lecteur PN532 branché à un Arduino, lu
// par liaison série USB. Protocole texte, une ligne par message :
//   OK:PN532        lecteur prêt
//   ERR:<texte>     erreur
//   UID:04A2B3C4    tag lu (hexadécimal)
import '../model/trains.dart';

enum TypeLigneNfc { uid, ok, erreur, autre }

class LigneNfc {
  final TypeLigneNfc type;
  final String valeur;
  const LigneNfc(this.type, this.valeur);
}

LigneNfc analyserLigneNfc(String brut) {
  final l = brut.trim();
  if (l.toUpperCase().startsWith('UID:')) {
    final u = normaliserUid(l.substring(4));
    if (u.length >= 8 && u.length.isEven) return LigneNfc(TypeLigneNfc.uid, u);
    return LigneNfc(TypeLigneNfc.erreur, 'UID invalide : $l');
  }
  if (l.toUpperCase().startsWith('OK:')) return LigneNfc(TypeLigneNfc.ok, l.substring(3).trim());
  if (l.toUpperCase().startsWith('ERR:')) return LigneNfc(TypeLigneNfc.erreur, l.substring(4).trim());
  return LigneNfc(TypeLigneNfc.autre, l);
}

/// Découpe un flux d'octets en lignes (tampon entre deux lectures).
class DecoupeurLignes {
  String _reste = '';
  List<String> ajouter(String morceau) {
    final t = _reste + morceau;
    final lignes = t.split(RegExp(r'\r?\n'));
    _reste = lignes.removeLast();
    return lignes.where((l) => l.trim().isNotEmpty).toList();
  }
}

/// Port série disponible (nom affiché + identifiant).
class PortSerie {
  final String id;
  final String nom;
  const PortSerie(this.id, this.nom);
}

/// Transport série (implémenté par la plateforme ; remplaçable en test).
abstract class TransportSerie {
  Future<List<PortSerie>> lister();
  Future<void> ouvrir(PortSerie p, int baud);
  Stream<String> get texte;
  Future<void> ecrire(String texte);
  Future<void> fermer();
}

/// Croquis de test pour un PN532 en I2C (bibliothèque Adafruit PN532).
/// Uno : SDA = A4, SCL = A5 ; Mega : SDA = 20, SCL = 21. Mettre les
/// micro-interrupteurs du module en position I2C.
String croquisNfc({int irq = 2, int reset = 3}) => '''// Test lecteur NFC PN532 (I2C) — Réseaux V2
// Bibliothèque : « Adafruit PN532 » (Gestionnaire de bibliothèques).
// Câblage : VCC→5V, GND→GND, SDA→SDA, SCL→SCL, IRQ→D$irq, RSTO→D$reset.
#include <Wire.h>
#include <Adafruit_PN532.h>

#define PN532_IRQ   $irq
#define PN532_RESET $reset
Adafruit_PN532 nfc(PN532_IRQ, PN532_RESET);

void setup() {
  Serial.begin(115200);
  nfc.begin();
  if (!nfc.getFirmwareVersion()) {
    Serial.println("ERR:PN532 introuvable (vérifier I2C et câblage)");
    while (true) delay(1000);
  }
  nfc.SAMConfig();
  Serial.println("OK:PN532");
}

void loop() {
  uint8_t uid[7];
  uint8_t len = 0;
  if (nfc.readPassiveTargetID(PN532_MIFARE_ISO14443A, uid, &len, 300)) {
    Serial.print("UID:");
    for (uint8_t i = 0; i < len; i++) {
      if (uid[i] < 0x10) Serial.print('0');
      Serial.print(uid[i], HEX);
    }
    Serial.println();
    delay(900);  // évite les lectures en rafale
  }
}
''';
