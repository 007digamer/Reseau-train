// Définition d'un type de rail (catalogue ou custom), construite depuis le JSON.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'electrique.dart';
import 'geometry.dart';

class ConnectorDef {
  final int id;
  final Pose pose; // repère local de la pièce, cap = direction SORTANTE
  const ConnectorDef(this.id, this.pose);
}

class PathDef {
  final TrackPath geom;
  final int de; // connecteur de départ
  final int vers; // connecteur d'arrivée, -1 si extrémité fermée (butoir)
  const PathDef(this.geom, this.de, this.vers);
}

class _RawPath {
  final TrackPath geom;
  final bool ferme;
  _RawPath(this.geom, [this.ferme = false]);
}

double _d(dynamic v, double def) => v is num ? v.toDouble() : def;

const List<String> kGabarits = [
  'droit',
  'courbe',
  'aiguillage',
  'aiguillage_triple',
  'aiguillage_courbe',
  'croisement',
  'butoir',
  'plaque_tournante',
];

/// Champs saisis pour chaque gabarit (éditeur du catalogue).
const Map<String, List<String>> kChampsGabarit = {
  'droit': ['longueur'],
  'courbe': ['rayon', 'angle', 'cote'],
  'aiguillage': ['longueur', 'rayon', 'angle', 'cote'],
  'aiguillage_triple': ['longueur', 'rayon', 'angle'],
  'aiguillage_courbe': ['rayon', 'angle', 'rayon2', 'angle2', 'cote'],
  'croisement': ['longueur', 'angle'],
  'butoir': ['longueur'],
  'plaque_tournante': ['diametre', 'diametre_fosse', 'pas', 'sorties'],
};

/// Plaque tournante : pont pivotant au centre, N voies d'accès indexées.
class PlaqueDef {
  final Offset centre; // repère local de la pièce
  final double rayon; // rayon des connecteurs (demi-longueur du pont)
  final double rayonFosse; // rayon dessiné de la fosse
  final double pas; // pas d'indexation, degrés
  final List<int> sorties; // index des voies (angle = index × pas)
  const PlaqueDef(this.centre, this.rayon, this.rayonFosse, this.pas, this.sorties);

  /// Angle (cap sortant, repère local) de la voie d'index [idx].
  double angleSortie(int idx) => normDeg(180 + idx * pas);
}

/// Lit « sorties » : liste d'index [0, 2, 4] ou texte "0,2,4" ; sinon
/// « nb_sorties » voies consécutives.
List<int> lireSorties(dynamic v, dynamic nb) {
  final res = <int>{};
  if (v is List) {
    for (final e in v) {
      if (e is num) res.add(e.toInt());
    }
  } else if (v is String) {
    for (final e in v.split(RegExp(r'[,; ]+'))) {
      final n = int.tryParse(e.trim());
      if (n != null) res.add(n);
    }
  }
  if (res.isEmpty && nb is num) {
    for (var i = 0; i < nb.toInt(); i++) {
      res.add(i);
    }
  }
  return res.toList()..sort();
}

class TrackDef {
  final String id;
  final String nom;
  final String marque;
  final String categorie;
  final String? reference;
  final String? gamme; // ex. « ancienne (éclisses) », « Hornby code 100 »
  final String? note; // source manquante, remarque de vérification
  final String? source; // origine des cotes / de la référence
  final String? capteur; // contact | detection (rail de détection)
  final bool aVerifier;
  final String ecartement; // HO | HOe (V5.3)
  bool get estHoe => ecartement == 'HOe';
  double get voie => estHoe ? kEcartementHoe : kEcartement;
  double get ballast => estHoe ? kLargeurBallastHoe : kLargeurBallast;
  final String coeur; // isolant | metal | sans_objet
  final String connecteur; // Jouef | Melchior | Roco | Universel
  final bool relieInterne; // chemins reliés électriquement (croisement)
  final bool alimentation; // rail de raccordement
  final bool selonEtat; // seuls les chemins de l'état courant conduisent (plaque)
  final PlaqueDef? plaque;
  final bool custom; // type créé par l'utilisateur (absent du catalogue par défaut)
  final bool inconnu;
  final List<PathDef> chemins;
  final List<ConnectorDef> connecteurs;
  final List<String> nomsEtats;
  final List<List<int>> etats; // chemins actifs pour chaque état
  /// V2 : points électriques déclarés (null = points par défaut, approximatifs).
  final List<PointElectrique>? electriqueDef;
  final Map<String, dynamic> json;

  TrackDef._({
    required this.id,
    required this.nom,
    required this.marque,
    required this.categorie,
    required this.reference,
    required this.gamme,
    required this.note,
    required this.source,
    required this.capteur,
    required this.aVerifier,
    required this.ecartement,
    required this.coeur,
    required this.connecteur,
    required this.relieInterne,
    required this.alimentation,
    required this.selonEtat,
    required this.plaque,
    required this.custom,
    required this.inconnu,
    required this.chemins,
    required this.connecteurs,
    required this.nomsEtats,
    required this.etats,
    required this.electriqueDef,
    required this.json,
  });

  /// Points électriques effectifs : ceux du catalogue, sinon des points par
  /// défaut placés approximativement selon le type de pièce.
  late final List<PointElectrique> pointsElectriques =
      electriqueDef ?? pointsElectriquesParDefaut();

  bool get electriqueParDefaut => electriqueDef == null;

  PointElectrique? pointElectrique(String id) {
    for (final p in pointsElectriques) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Points par défaut : aiguillage = commun + une bobine par position ;
  /// plaque tournante = pont (2 rails), moteur (2 fils), contact d'index ;
  /// rail détecteur = signal + commun ; rail d'alimentation = 2 rails.
  List<PointElectrique> pointsElectriquesParDefaut() {
    final res = <PointElectrique>[];
    final pl = plaque;
    if (pl != null) {
      final c = pl.centre;
      final r = pl.rayonFosse;
      res
        ..add(PointElectrique(id: 'pg', role: 'rail_g', nom: 'Pont rail G', x: c.dx - 8, y: c.dy))
        ..add(PointElectrique(id: 'pd', role: 'rail_d', nom: 'Pont rail D', x: c.dx + 8, y: c.dy))
        ..add(PointElectrique(
            id: 'pm1', role: 'plaque_moteur', nom: 'Moteur 1', x: c.dx - 10, y: c.dy + r + 14))
        ..add(PointElectrique(
            id: 'pm2', role: 'plaque_moteur', nom: 'Moteur 2', x: c.dx + 10, y: c.dy + r + 14))
        ..add(PointElectrique(
            id: 'pidx', role: 'plaque_entree', nom: 'Contact d\'index', x: c.dx + 30, y: c.dy + r + 14));
      return res;
    }
    if (chemins.isEmpty) return res;
    final g0 = chemins.first.geom;
    if (estAiguillage) {
      // Boîtier moteur le long du tronc commun, du côté opposé à la déviation.
      var cote = 1.0; // +1 = à droite du sens de parcours
      for (final ch in chemins.skip(1)) {
        if (ch.geom.kind == PathKind.courbe) {
          cote = ch.geom.gauche ? 1.0 : -1.0;
          break;
        }
      }
      if (chemins.first.geom.kind == PathKind.courbe) {
        cote = chemins.first.geom.gauche ? 1.0 : -1.0;
      }
      final n = etats.length;
      final base = math.min(g0.length * 0.3, 60.0);
      Pose pose(double t) => g0.poseAt(t.clamp(0.0, g0.length).toDouble());
      Offset decal(double t) {
        final ps = pose(t);
        return ps.offset - ps.normaleGauche * (28.0 * cote);
      }

      final oc = decal(base);
      res.add(PointElectrique(id: 'mc', role: 'moteur_commun', nom: 'Commun', x: oc.dx, y: oc.dy));
      for (var e = 0; e < n; e++) {
        final o = decal(base + 9.0 * (e + 1));
        res.add(PointElectrique(
            id: 'm$e',
            role: 'moteur_pos',
            nom: 'Bobine ${e < nomsEtats.length ? nomsEtats[e] : 'position ${e + 1}'}',
            x: o.dx,
            y: o.dy,
            etat: e));
      }
      return res;
    }
    final mi = g0.poseAt(g0.length / 2);
    Offset decaler(double d) => mi.offset + mi.normaleGauche * d;
    if (capteur != null) {
      final a = decaler(-24), b = decaler(-34);
      res
        ..add(PointElectrique(id: 'ds', role: 'detecteur_signal', nom: 'Signal', x: a.dx, y: a.dy))
        ..add(PointElectrique(id: 'dc', role: 'detecteur_commun', nom: 'Commun', x: b.dx, y: b.dy));
    }
    if (alimentation) {
      final a = decaler(voie / 2 + 6), b = decaler(-voie / 2 - 6);
      res
        ..add(PointElectrique(
            id: 'g', role: 'rail_g', nom: 'Rail gauche', x: a.dx, y: a.dy, chemin: 0))
        ..add(PointElectrique(
            id: 'd', role: 'rail_d', nom: 'Rail droit', x: b.dx, y: b.dy, chemin: 0));
    }
    return res;
  }

  bool get estAiguillage => etats.length > 1 && plaque == null;
  bool get estPlaque => plaque != null;
  bool get aPlusieursEtats => etats.length > 1;

  late final Rect bornes = _calcBornes();
  late final double rayonEnglobant = _calcRayon();
  Offset get centreLocal => bornes.center;

  Rect _calcBornes() {
    Rect? r;
    for (final p in chemins) {
      for (final s in p.geom.samplePoses(0, p.geom.length, pas: 8)) {
        r = etendreRect(r, s.offset);
      }
    }
    final pl = plaque;
    var b = (r ?? Rect.zero).inflate(ballast / 2);
    if (pl != null) {
      b = b.expandToInclude(Rect.fromCircle(center: pl.centre, radius: pl.rayonFosse));
    }
    return b;
  }

  double _calcRayon() {
    final b = bornes;
    return [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]
        .map((o) => o.distance)
        .reduce(math.max);
  }

  String get description {
    String f(double v) => v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(1);
    final pl = plaque;
    if (pl != null) {
      return 'Ø ${f(pl.rayon * 2)} · ${pl.sorties.length} voies · pas ${f(pl.pas)}°';
    }
    final parts = <String>[];
    for (final p in chemins) {
      final g = p.geom;
      parts.add(g.kind == PathKind.droit
          ? 'L ${f(g.longueur)}'
          : 'R ${f(g.rayon)} · ${f(g.angle)}°');
    }
    return parts.toSet().join(' / ');
  }

  factory TrackDef.inconnu(String id) => TrackDef.fromJson({
        'id': id,
        'nom': 'Inconnu ($id)',
        'marque': '?',
        'gabarit': 'droit',
        'longueur': 100,
        'à_vérifier': true,
        '_inconnu': true,
      });

  factory TrackDef.fromJson(Map<String, dynamic> j, {bool custom = false}) {
    final id = j['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('« id » manquant');
    }
    final raws = <_RawPath>[];
    List<List<int>>? etats;
    List<String>? noms;
    var categorie = (j['categorie'] as String?) ?? '';
    if (categorie.isEmpty && j['capteur'] != null) categorie = 'detection';
    var relie = j['relie_interne'] == true;
    var selonEtat = j['selon_etat'] == true;
    PlaqueDef? plaque;
    final gab = j['gabarit'] as String?;
    const o = Pose(0, 0, 0);

    void positif(String nom, double v) {
      if (v <= 0) throw FormatException('$id : « $nom » doit être > 0');
    }

    if (gab != null) {
      final l = _d(j['longueur'], 0);
      final r = _d(j['rayon'], 0);
      final a = _d(j['angle'], 0);
      final g = (j['cote'] ?? j['sens'] ?? 'gauche') != 'droite';
      switch (gab) {
        case 'droit':
          positif('longueur', l);
          raws.add(_RawPath(TrackPath.droit(o, l)));
          if (categorie.isEmpty) categorie = 'droit';
        case 'courbe':
          positif('rayon', r);
          positif('angle', a);
          raws.add(_RawPath(TrackPath.courbe(o, r, a, g)));
          if (categorie.isEmpty) categorie = 'courbe';
        case 'aiguillage':
          positif('longueur', l);
          positif('rayon', r);
          positif('angle', a);
          raws.add(_RawPath(TrackPath.droit(o, l)));
          raws.add(_RawPath(TrackPath.courbe(o, r, a, g)));
          etats = [
            [0],
            [1]
          ];
          noms = ['droit', 'dévié'];
          if (categorie.isEmpty) categorie = 'aiguillage';
        case 'aiguillage_triple':
          positif('longueur', l);
          positif('rayon', r);
          positif('angle', a);
          raws.add(_RawPath(TrackPath.droit(o, l)));
          raws.add(_RawPath(TrackPath.courbe(o, r, a, true)));
          raws.add(_RawPath(TrackPath.courbe(o, r, a, false)));
          etats = [
            [0],
            [1],
            [2]
          ];
          noms = ['droit', 'dévié gauche', 'dévié droite'];
          if (categorie.isEmpty) categorie = 'aiguillage';
        case 'aiguillage_courbe':
          final r2 = _d(j['rayon2'], 0);
          final a2 = _d(j['angle2'], 0);
          positif('rayon', r);
          positif('angle', a);
          positif('rayon2', r2);
          positif('angle2', a2);
          raws.add(_RawPath(TrackPath.courbe(o, r, a, g)));
          raws.add(_RawPath(TrackPath.courbe(o, r2, a2, g)));
          etats = [
            [0],
            [1]
          ];
          noms = ['voie 1', 'voie 2'];
          if (categorie.isEmpty) categorie = 'aiguillage';
        case 'croisement':
          positif('longueur', l);
          positif('angle', a);
          raws.add(_RawPath(TrackPath.droit(o, l)));
          final ar = a * kDegToRad;
          raws.add(_RawPath(TrackPath.droit(
              Pose(l / 2 - l / 2 * math.cos(ar), -l / 2 * math.sin(ar), a),
              l)));
          if (!j.containsKey('relie_interne')) relie = true;
          if (categorie.isEmpty) categorie = 'croisement';
        case 'butoir':
          positif('longueur', l);
          raws.add(_RawPath(TrackPath.droit(o, l), true));
          if (categorie.isEmpty) categorie = 'butoir';
        case 'plaque_tournante':
          final dia = _d(j['diametre'], 0);
          final pas = _d(j['pas'], 0);
          positif('diametre', dia);
          positif('pas', pas);
          final rp = dia / 2;
          final rf = math.max(_d(j['diametre_fosse'], dia) / 2, 1.0);
          final sorties = lireSorties(j['sorties'], j['nb_sorties']);
          if (sorties.isEmpty) {
            throw FormatException('$id : « sorties » vide (ex. 0,1,2,3)');
          }
          final pl = PlaqueDef(Offset(rp, 0), rp, rf, pas, sorties);
          plaque = pl;
          // Un chemin (pont) par paire de voies opposées, ou fermé sinon.
          final cheminDeSortie = <int, int>{};
          for (final idx in sorties) {
            if (cheminDeSortie.containsKey(idx)) continue;
            final phi = pl.angleSortie(idx);
            int? opp;
            for (final k in sorties) {
              if (k != idx &&
                  !cheminDeSortie.containsKey(k) &&
                  diffDeg(pl.angleSortie(k), phi + 180).abs() < 0.01) {
                opp = k;
                break;
              }
            }
            final ar = phi * kDegToRad;
            final debut = Pose(rp + rp * math.cos(ar), rp * math.sin(ar), normDeg(phi + 180));
            raws.add(_RawPath(TrackPath.droit(debut, dia), opp == null));
            cheminDeSortie[idx] = raws.length - 1;
            if (opp != null) cheminDeSortie[opp] = raws.length - 1;
          }
          etats = [for (final idx in sorties) [cheminDeSortie[idx]!]];
          noms = [
            for (final idx in sorties)
              'voie $idx (${(idx * pas).toStringAsFixed(idx * pas == (idx * pas).roundToDouble() ? 0 : 1)}°)'
          ];
          selonEtat = true;
          relie = false;
          if (categorie.isEmpty) categorie = 'plaque_tournante';
        default:
          throw FormatException('$id : gabarit inconnu « $gab »');
      }
    } else {
      final list = j['chemins'];
      if (list is! List || list.isEmpty) {
        throw FormatException('$id : il faut « gabarit » ou « chemins »');
      }
      for (final e in list) {
        final c = Map<String, dynamic>.from(e as Map);
        final s = Pose(_d(c['x'], 0), _d(c['y'], 0), _d(c['cap'], 0));
        final ferme = c['fin_fermee'] == true;
        if (c['type'] == 'courbe') {
          final r = _d(c['rayon'], 0), a = _d(c['angle'], 0);
          positif('rayon', r);
          positif('angle', a);
          raws.add(_RawPath(
              TrackPath.courbe(s, r, a, (c['sens'] ?? 'gauche') != 'droite'),
              ferme));
        } else {
          final l = _d(c['longueur'], 0);
          positif('longueur', l);
          raws.add(_RawPath(TrackPath.droit(s, l), ferme));
        }
      }
    }

    final je = j['etats'];
    if (je is List && je.isNotEmpty) {
      etats = je
          .map((e) => (e as List).map((x) => (x as num).toInt()).toList())
          .toList();
    }
    final jn = j['noms_etats'];
    if (jn is List) noms = jn.map((e) => '$e').toList();
    final etatsF = etats ?? [List<int>.generate(raws.length, (i) => i)];
    for (final e in etatsF) {
      for (final i in e) {
        if (i < 0 || i >= raws.length) {
          throw FormatException('$id : état référençant un chemin inexistant');
        }
      }
    }
    final nomsF = (noms != null && noms.length == etatsF.length)
        ? noms
        : (etatsF.length == 1
            ? ['fixe']
            : List<String>.generate(etatsF.length, (i) => 'position ${i + 1}'));

    // Connecteurs déduits des extrémités des chemins (fusion si coïncidents).
    final cons = <ConnectorDef>[];
    int trouverOuAjouter(Pose p) {
      for (final c in cons) {
        if ((c.pose.offset - p.offset).distance < 0.5 &&
            diffDeg(c.pose.cap, p.cap).abs() < 1.0) {
          return c.id;
        }
      }
      cons.add(ConnectorDef(cons.length, p));
      return cons.length - 1;
    }

    final chemins = <PathDef>[];
    for (final rp in raws) {
      final s = rp.geom.start;
      final de = trouverOuAjouter(Pose(s.x, s.y, normDeg(s.cap + 180)));
      final vers = rp.ferme ? -1 : trouverOuAjouter(rp.geom.end);
      chemins.add(PathDef(rp.geom, de, vers));
    }

    final marque = (j['marque'] as String?) ?? 'Inconnue';
    final ecart = '${j['ecartement'] ?? 'HO'}';
    if (ecart != 'HO' && ecart != 'HOe') {
      throw FormatException('$id : « ecartement » doit être HO ou HOe');
    }
    const systemes = ['Jouef', 'Melchior', 'Roco'];
    return TrackDef._(
      id: id,
      nom: (j['nom'] as String?) ?? id,
      marque: marque,
      categorie: categorie.isEmpty ? 'autre' : categorie,
      reference: j['reference'] as String?,
      gamme: j['gamme'] as String?,
      note: j['note'] as String?,
      source: j['source'] as String?,
      capteur: j['capteur'] as String?,
      aVerifier: j['à_vérifier'] == true,
      ecartement: ecart,
      coeur: (j['coeur'] as String?) ??
          (etatsF.length > 1 && plaque == null ? 'isolant' : 'sans_objet'),
      connecteur: (j['connecteur'] as String?) ??
          (systemes.contains(marque) ? marque : 'Universel'),
      relieInterne: relie,
      alimentation: j['alimentation'] == true,
      selonEtat: selonEtat,
      plaque: plaque,
      custom: custom,
      inconnu: j['_inconnu'] == true,
      chemins: chemins,
      connecteurs: cons,
      nomsEtats: nomsF,
      etats: etatsF,
      electriqueDef: lirePointsElectriques(j['electrique'], id),
      json: j,
    );
  }
}
