// V2 — Modèle des trains simplifiés et des tags NFC (préparation de
// l'affichage des trains en simulation : positions estimées à partir de la
// vitesse moyenne entre deux déclenchements de rails détecteurs).

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

/// Position d'un train sur le plan : un chemin d'un rail posé, abscisse en mm
/// depuis le connecteur « de » du chemin. [sens] = +1 : vers « vers ».
class PositionTrain {
  final String rail;
  final int chemin;
  final double t;
  final int sens;
  const PositionTrain(this.rail, this.chemin, this.t, {this.sens = 1});

  Map<String, dynamic> toJson() => {'rail': rail, 'chemin': chemin, 't': t, 'sens': sens};
  factory PositionTrain.fromJson(Map<String, dynamic> j) => PositionTrain(
      '${j['rail']}', (j['chemin'] as num?)?.toInt() ?? 0, _d(j['t']),
      sens: (j['sens'] as num?)?.toInt() ?? 1);
}

class TrainSimple {
  final String id; // T1…
  String nom;
  String? tagNfc; // UID du tag associé (hex)
  double longueurMm; // longueur de la rame
  double vitesseMmS; // vitesse moyenne estimée (0 = inconnue)
  PositionTrain? position;
  int couleur; // ARGB

  TrainSimple(this.id,
      {this.nom = 'Train',
      this.tagNfc,
      this.longueurMm = 250,
      this.vitesseMmS = 0,
      this.position,
      this.couleur = 0xFFAE5F40});

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'tag_nfc': tagNfc,
        'longueur_mm': longueurMm,
        'vitesse_mm_s': vitesseMmS,
        'position': position?.toJson(),
        'couleur': couleur,
      };

  factory TrainSimple.fromJson(Map<String, dynamic> j) => TrainSimple('${j['id']}',
      nom: (j['nom'] as String?) ?? 'Train',
      tagNfc: j['tag_nfc'] as String?,
      longueurMm: _d(j['longueur_mm'], 250),
      vitesseMmS: _d(j['vitesse_mm_s']),
      position: j['position'] is Map ? PositionTrain.fromJson(_m(j['position'])) : null,
      couleur: (j['couleur'] as num?)?.toInt() ?? 0xFFAE5F40);
}

/// Tag NFC enregistré (configurateur NFC).
class TagNfc {
  final String uid; // hexadécimal majuscule, sans séparateur
  String nom;
  String? trainId;
  int couleur; // ARGB (LED RGB éventuelle)
  TagNfc(this.uid, {this.nom = '', this.trainId, this.couleur = 0xFFFFFFFF});

  Map<String, dynamic> toJson() =>
      {'uid': uid, 'nom': nom, 'train': trainId, 'couleur': couleur};
  factory TagNfc.fromJson(Map<String, dynamic> j) => TagNfc(normaliserUid('${j['uid']}'),
      nom: (j['nom'] as String?) ?? '',
      trainId: j['train'] as String?,
      couleur: (j['couleur'] as num?)?.toInt() ?? 0xFFFFFFFF);
}

/// UID en hexadécimal majuscule sans séparateur (« 04:A2 1b » -> « 04A21B »).
String normaliserUid(String s) => s.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();

/// Liste de tags/trains (sérialisation).
List<TagNfc> lireTags(dynamic v) =>
    [for (final e in _l(v)) TagNfc.fromJson(_m(e))].where((t) => t.uid.isNotEmpty).toList();
List<TrainSimple> lireTrains(dynamic v) =>
    [for (final e in _l(v)) TrainSimple.fromJson(_m(e))];
