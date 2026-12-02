// V2 — Points de connexion électrique d'une pièce du catalogue (section
// « electrique » d'un type). Chaque point est une borne physique de la pièce
// (fil d'aiguillage, entrée de plaque tournante, sortie de rail détecteur,
// éclisse d'alimentation…), placée dans le repère local de la pièce (mm).
// Si la position exacte est inconnue, le point est « approximatif » : placé
// par défaut, modifiable plus tard dans l'éditeur du catalogue.

double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
int? _i(dynamic v) => v is num ? v.toInt() : null;

/// Rôles possibles d'un point électrique (clé JSON → libellé).
const Map<String, String> kRolesElectriques = {
  'rail_g': 'Rail gauche (alimentation)',
  'rail_d': 'Rail droit (alimentation)',
  'moteur_commun': 'Moteur d\'aiguillage — commun',
  'moteur_pos': 'Moteur d\'aiguillage — bobine (position)',
  'plaque_moteur': 'Plaque tournante — moteur',
  'plaque_entree': 'Plaque tournante — entrée (index, contact…)',
  'detecteur_signal': 'Détecteur — signal',
  'detecteur_commun': 'Détecteur — commun',
  'autre': 'Autre entrée électrique',
};

/// Nature électrique d'un rôle, pour la validation du câblage.
/// rail : à alimenter par une sortie de puissance (pont en H, relais, alim) ;
/// bobine / moteur : charge inductive (jamais directement sur l'Arduino) ;
/// signal : sortie d'un capteur (vers une entrée de l'Arduino) ;
/// commun : retour (masse ou commun d'alimentation) ; passif : libre.
String natureRole(String role) => switch (role) {
      'rail_g' || 'rail_d' => 'rail',
      'moteur_pos' => 'bobine',
      'moteur_commun' => 'commun',
      'plaque_moteur' => 'moteur',
      'plaque_entree' || 'detecteur_signal' => 'signal',
      'detecteur_commun' => 'commun',
      _ => 'passif',
    };

class PointElectrique {
  final String id; // unique dans la pièce
  final String role; // clé de kRolesElectriques
  final String nom;
  final double x, y; // repère local de la pièce, mm
  final bool approx; // position non mesurée
  final int? etat; // moteur_pos : position commandée par cette bobine
  final int? chemin; // rail_g / rail_d : chemin alimenté (null = le plus proche)

  const PointElectrique({
    required this.id,
    required this.role,
    required this.nom,
    required this.x,
    required this.y,
    this.approx = true,
    this.etat,
    this.chemin,
  });

  PointElectrique copie({
    String? id,
    String? role,
    String? nom,
    double? x,
    double? y,
    bool? approx,
    int? etat,
    bool effacerEtat = false,
  }) =>
      PointElectrique(
        id: id ?? this.id,
        role: role ?? this.role,
        nom: nom ?? this.nom,
        x: x ?? this.x,
        y: y ?? this.y,
        approx: approx ?? this.approx,
        etat: effacerEtat ? null : (etat ?? this.etat),
        chemin: chemin,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'nom': nom,
        'x': (x * 10).round() / 10,
        'y': (y * 10).round() / 10,
        'approx': approx,
        if (etat != null) 'etat': etat,
        if (chemin != null) 'chemin': chemin,
      };

  factory PointElectrique.fromJson(Map<String, dynamic> j) {
    final id = j['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('point électrique sans « id »');
    }
    final role = j['role'] is String && kRolesElectriques.containsKey(j['role'])
        ? j['role'] as String
        : 'autre';
    return PointElectrique(
      id: id,
      role: role,
      nom: (j['nom'] as String?) ?? id,
      x: _d(j['x']),
      y: _d(j['y']),
      approx: j['approx'] != false,
      etat: _i(j['etat']),
      chemin: _i(j['chemin']),
    );
  }
}

/// Lit la liste « electrique » d'un type ; null si absente (points par défaut).
List<PointElectrique>? lirePointsElectriques(dynamic v, String idType) {
  if (v == null) return null;
  if (v is! List) {
    throw FormatException('$idType : « electrique » doit être une liste');
  }
  final res = <PointElectrique>[];
  final ids = <String>{};
  for (final e in v) {
    if (e is! Map) continue;
    final p = PointElectrique.fromJson(Map<String, dynamic>.from(e));
    if (!ids.add(p.id)) {
      throw FormatException('$idType : point électrique « ${p.id} » en double');
    }
    res.add(p);
  }
  return res;
}
