// V5.8 : réglages de la conduite à la main (hors mode auto). Enregistrés dans
// le plan, avec les automatismes.

double _d(dynamic v, double def) => v is num ? v.toDouble() : def;

class ReglagesConduite {
  /// Accélération et freinage progressifs quand on règle une section (la
  /// progressivité est celle du mode auto : par train, sinon générale).
  bool progressive = true;

  /// Ralentir dans les courbes (et les aiguillages déviés) : puissance
  /// multipliée par [facteurCourbe], un peu avant d'y entrer.
  bool ralentirCourbes = false;
  double facteurCourbe = 0.7;
  double anticipationMm = 150;

  /// Ralentir à l'approche d'une gare (à moins de [distanceGareMm]).
  bool ralentirGares = false;
  double facteurGare = 0.5;
  double distanceGareMm = 300;

  /// Un train dont la position est devenue incertaine (ILS manqué) est arrêté
  /// au bout de [delaiIncertainS] secondes, en attendant un geste.
  bool arretSiIncertain = true;
  double delaiIncertainS = 8;

  ReglagesConduite();

  bool get parDefaut =>
      progressive &&
      !ralentirCourbes &&
      !ralentirGares &&
      facteurCourbe == 0.7 &&
      facteurGare == 0.5 &&
      distanceGareMm == 300 &&
      anticipationMm == 150 &&
      arretSiIncertain &&
      delaiIncertainS == 8;

  Map<String, dynamic> toJson() => {
        'progressive': progressive,
        'ralentir_courbes': ralentirCourbes,
        'facteur_courbe': facteurCourbe,
        'anticipation_mm': anticipationMm,
        'ralentir_gares': ralentirGares,
        'facteur_gare': facteurGare,
        'distance_gare_mm': distanceGareMm,
        'arret_si_incertain': arretSiIncertain,
        'delai_incertain_s': delaiIncertainS,
      };

  factory ReglagesConduite.fromJson(dynamic v) {
    final j = v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    return ReglagesConduite()
      ..progressive = j['progressive'] != false
      ..ralentirCourbes = j['ralentir_courbes'] == true
      ..facteurCourbe = _d(j['facteur_courbe'], 0.7).clamp(0.2, 1.0).toDouble()
      ..anticipationMm = _d(j['anticipation_mm'], 150).clamp(0, 1000).toDouble()
      ..ralentirGares = j['ralentir_gares'] == true
      ..facteurGare = _d(j['facteur_gare'], 0.5).clamp(0.2, 1.0).toDouble()
      ..distanceGareMm = _d(j['distance_gare_mm'], 300).clamp(50, 2000).toDouble()
      ..arretSiIncertain = j['arret_si_incertain'] != false
      ..delaiIncertainS = _d(j['delai_incertain_s'], 8).clamp(2, 60).toDouble();
  }
}
