// Trains et tags NFC. V5 : chaque train garde sa position et les vitesses
// apprises entre deux ILS (voir logic/calibrage.dart et logic/suivi_trains.dart).

import 'dart:math' as math;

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

/// V5.4 : ligne du carnet d'entretien.
class Entretien {
  final DateTime date;
  final String note;
  const Entretien(this.date, this.note);
}

List<double> _presets(dynamic v) {
  final l = [for (final e in _l(v)) if (e is num) e.toDouble().clamp(5, 100).toDouble()];
  return l.length == 3 ? l : [25, 45, 75];
}

class TrainSimple {
  final String id; // T1…
  String nom;
  String? tagNfc; // UID du tag associé (hex)
  double longueurMm; // longueur de la rame
  double vitesseMmS; // vitesse moyenne estimée (0 = inconnue)
  PositionTrain? position;
  int couleur; // ARGB

  /// V5.3 : HO | HOe ; le train ne se pose que sur la voie correspondante.
  String ecartement;
  bool get estHoe => ecartement == 'HOe';

  /// V5 : la loco roule en marche arrière (l'aimant, à l'avant, suit).
  bool recule;

  /// V5 : réglage « avant » de la section pour lequel `position.sens` est le
  /// sens de marche.
  bool avantRef;

  /// V5 : vitesses apprises : tronçon « ILS1>ILS2 » -> palier de puissance
  /// (pas de 5 %) -> mm/s.
  final Map<String, Map<int, double>> mesures;

  /// V5.4 : carnet d'entretien. Distance et temps de roulage estimés (carte
  /// connectée seulement) ; [seuilM] = rappel tous les n mètres (0 = aucun).
  double distanceMm, distanceEntretienMm, tempsS;
  int seuilM;
  final List<Entretien> journal;

  /// V5.8 : puissances (%) des trois préréglages de vitesse : lent, normal, rapide.
  List<double> presets;

  double get depuisEntretienMm => math.max(0, distanceMm - distanceEntretienMm);
  bool get aEntretenir => seuilM > 0 && depuisEntretienMm >= seuilM * 1000;

  void noterEntretien(String note, DateTime date) {
    journal.insert(0, Entretien(date, note));
    distanceEntretienMm = distanceMm;
  }

  TrainSimple(this.id,
      {this.nom = 'Train',
      this.tagNfc,
      this.longueurMm = 250,
      this.vitesseMmS = 0,
      this.position,
      this.couleur = 0xFFAE5F40,
      this.recule = false,
      this.avantRef = true,
      this.ecartement = 'HO',
      this.distanceMm = 0,
      this.distanceEntretienMm = 0,
      this.tempsS = 0,
      this.seuilM = 500,
      List<Entretien>? journal,
      List<double>? presets,
      Map<String, Map<int, double>>? mesures})
      : mesures = mesures ?? {},
        presets = presets ?? [25, 45, 75],
        journal = journal ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'tag_nfc': tagNfc,
        'longueur_mm': longueurMm,
        'vitesse_mm_s': vitesseMmS,
        'position': position?.toJson(),
        'couleur': couleur,
        'recule': recule,
        'avant_ref': avantRef,
        if (estHoe) 'ecartement': ecartement,
        'distance_mm': distanceMm.roundToDouble(),
        'distance_entretien_mm': distanceEntretienMm.roundToDouble(),
        'temps_s': tempsS.roundToDouble(),
        'seuil_m': seuilM,
        if (presets.length != 3 || presets[0] != 25 || presets[1] != 45 || presets[2] != 75) 'presets': presets,
        'journal': [for (final e in journal) {'date': e.date.toIso8601String(), 'note': e.note}],
        'mesures': {
          for (final e in mesures.entries) e.key: {for (final m in e.value.entries) '${m.key}': m.value}
        },
      };

  factory TrainSimple.fromJson(Map<String, dynamic> j) => TrainSimple('${j['id']}',
      nom: (j['nom'] as String?) ?? 'Train',
      tagNfc: j['tag_nfc'] as String?,
      longueurMm: _d(j['longueur_mm'], 250),
      vitesseMmS: _d(j['vitesse_mm_s']),
      position: j['position'] is Map ? PositionTrain.fromJson(_m(j['position'])) : null,
      couleur: (j['couleur'] as num?)?.toInt() ?? 0xFFAE5F40,
      recule: j['recule'] == true,
      avantRef: j['avant_ref'] != false,
      ecartement: j['ecartement'] == 'HOe' ? 'HOe' : 'HO',
      distanceMm: _d(j['distance_mm']),
      distanceEntretienMm: _d(j['distance_entretien_mm']),
      tempsS: _d(j['temps_s']),
      seuilM: (j['seuil_m'] as num?)?.toInt() ?? 500,
      presets: _presets(j['presets']),
      journal: [
        for (final e in (j['journal'] is List ? j['journal'] as List : const []))
          if (e is Map)
            Entretien(DateTime.tryParse('${e['date']}') ?? DateTime(2000), '${e['note'] ?? ''}')
      ],
      mesures: {
        for (final e in _m(j['mesures']).entries)
          e.key: {
            for (final m in _m(e.value).entries)
              if (int.tryParse(m.key) != null && m.value is num) int.parse(m.key): (m.value as num).toDouble()
          }
      });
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
