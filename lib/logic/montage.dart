// V4.6 : assistant de montage (fil par fil) et liste de matériel, déduits du
// câblage.
import 'dart:ui' show Offset;

import '../model/cablage.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import 'cablage_validation.dart' show typeBorne;
import 'extensions.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

const List<String> kGroupesMontage = [
  'Masses',
  'Alimentation 5 V des modules',
  'Signaux de la carte',
  'Voie, moteurs et accessoires',
  '16 V alternatif (aiguillages)',
  'Alimentations de puissance (en dernier, hors tension)',
];

class EtapeMontage {
  final int groupe;
  final String texte;
  final Fil fil;
  const EtapeMontage(this.groupe, this.texte, this.fil);
}

String nomBorneMontage(Layout l, DefResolver def, Borne b) {
  switch (b.genre) {
    case GenreBorne.composant:
      final k = l.cablage.composant(b.element);
      return '${k?.nom ?? b.element} ${k?.def?.broche(b.broche)?.nom ?? b.broche}';
    case GenreBorne.alimentation:
      return 'Voie ${b.element} rail ${b.broche == 'g' ? 'gauche' : 'droit'}';
    case GenreBorne.rail:
      final r = l.rails.where((x) => x.id == b.element).firstOrNull;
      final pt = r == null ? null : def(r.defId).pointElectrique(b.broche);
      return '${b.element} ${pt?.nom ?? b.broche}';
  }
}

List<EtapeMontage> etapesMontage(Layout l, DefResolver def) {
  final res = Reseau(l.cablage, existe: existeBorne(l, def));
  bool carte(Borne b) => b.genre == GenreBorne.composant && (l.cablage.composant(b.element)?.def?.estCarte ?? false);
  bool source(Borne b) =>
      b.genre == GenreBorne.composant && l.cablage.composant(b.element)?.def?.categorie == 'alimentation';
  final etapes = <EtapeMontage>[];
  for (final f in l.cablage.fils) {
    var a = f.a, b = f.b;
    // La carte (ou la source) en premier : « Mega D22 → Relais 1 IN1 ».
    if (carte(b) || (source(b) && !carte(a))) (a, b) = (b, a);
    final types = {typeBorne(l, def, a), typeBorne(l, def, b)};
    final alternatif = res.membres(a).any((x) => typeBorne(l, def, x) == 'ac');
    final int g;
    if (source(a) || source(b)) {
      g = 5;
    } else if (alternatif) {
      g = 4;
    } else if (types.contains('gnd')) {
      g = 0;
    } else if (types.any(const {'vcc', 'v5', 'v3', 'vin'}.contains)) {
      g = 1;
    } else if (carte(a)) {
      g = 2;
    } else {
      g = 3;
    }
    etapes.add(EtapeMontage(g, '${nomBorneMontage(l, def, a)} → ${nomBorneMontage(l, def, b)}', f));
  }
  etapes.sort((x, y) => x.groupe != y.groupe ? x.groupe.compareTo(y.groupe) : compareIds(x.fil.id, y.fil.id));
  return etapes;
}

/// Longueur estimée d'un fil (mm) : trajet en angle droit + 20 % + 10 cm.
double longueurFil(Offset a, Offset b) => ((a.dx - b.dx).abs() + (a.dy - b.dy).abs()) * 1.2 + 100;

class BlocMateriel {
  final String titre;
  final List<String> lignes;
  const BlocMateriel(this.titre, this.lignes);
}

List<BlocMateriel> listeMateriel(Layout l, DefResolver def, Topologie topo, Offset? Function(Borne) position) {
  final comps = l.cablage.composants;
  final compte = <String, int>{};
  for (final k in comps) {
    final n = k.def?.nom ?? k.type;
    compte[n] = (compte[n] ?? 0) + 1;
  }
  final m = deduireMateriel(l, def, topo);
  int nb(String type) => comps.where((k) => k.type == type).length;

  final longueurs = <String, (int, double)>{};
  final res = Reseau(l.cablage, existe: existeBorne(l, def));
  for (final f in l.cablage.fils) {
    final a = position(f.a), b = position(f.b);
    if (a == null || b == null) continue;
    final cle = res.membres(f.a).any((x) => typeBorne(l, def, x) == 'ac')
        ? '16 V ~ (fil souple 0,5 mm²)'
        : f.a.genre != GenreBorne.composant || f.b.genre != GenreBorne.composant
            ? 'Vers la voie et les moteurs (0,25 à 0,5 mm²)'
            : 'Entre carte et modules (fils Dupont)';
    final (n, t) = longueurs[cle] ?? (0, 0.0);
    longueurs[cle] = (n + 1, t + longueurFil(a, b));
  }

  // Courants indicatifs.
  final voiesRelais = comps
      .where((k) => k.def?.categorie == 'relais')
      .fold<int>(0, (n, k) => n + k.def!.broches.where((b) => b.type == 'logique').length);
  final cartes = comps.where((k) => k.def?.estCarte ?? false).length;
  final ma5 = cartes * 100 + voiesRelais * 70 + m.feux.length * 15 + nb('led') * 15 + (l.avecNfc ? 150 : 0) + (l.pontEsp32 ? 250 : 0);
  final canaux = m.sections.length + m.plaques.length;
  String amperes(double a) => '${a.ceil()} A';

  return [
    BlocMateriel('Modules et composants', [for (final e in compte.entries) '${e.value} × ${e.key}']),
    BlocMateriel('Petit matériel', [
      if (nb('feu_tricolore') > 0) '${nb('feu_tricolore') * 3} × résistance 220–330 Ω (si les feux n\'en ont pas)',
      if (nb('led') > 0) '${nb('led')} × résistance de LED (si non intégrée)',
      if (nb('passage_niveau') > 0)
        '${nb('passage_niveau') * 2} × micro-servo (SG90), ${nb('passage_niveau') * 2} × LED rouge + résistance 220–330 Ω',
      if (l.pontEsp32) '1 × ESP32 DevKit (pont Wi-Fi) + résistances 1 kΩ et 2 kΩ',
      if (l.avecNfc) '1 × lecteur NFC PN532 (I2C)',
      for (final e in extensionsDe(l))
        '${e.nom} : ${liaisonDe(e) == LiaisonExt.i2c ? 'I2C adresse ${adresseDe(e)} (SDA / SCL en parallèle sur ceux de la carte principale)' : 'liaison série Serial${serieDe(e)} (TX et RX croisés)'}, masses reliées',
    ]),
    BlocMateriel('Alimentations (estimation)', [
      if (ma5 > 0)
        '5 V : environ $ma5 mA au pire → ${ma5 > 400 ? 'alimentation 5 V ${amperes(ma5 / 1000 * 1.5)} séparée pour les relais (JD-VCC)' : 'l\'USB suffit'}',
      if (canaux > 0) '12 V continu : ${amperes(canaux * 0.5)} minimum ($canaux sortie(s) à 0,5 A)',
      if (m.aiguillages.isNotEmpty || m.boitiers.isNotEmpty) '16 V alternatif : 1 A (une bobine à la fois)',
      if (extensionsDe(l).isNotEmpty)
        'Extensions Uno (${extensionsDe(l).length}) : alimentation à décider (5 V de la carte principale si le courant tient, sinon alimentation propre avec masse commune)',
    ]),
    BlocMateriel('Fil (estimation, composants placés comme sur le plan)', [
      for (final e in longueurs.entries) '${e.key} : ${e.value.$1} fil(s), environ ${(e.value.$2 / 1000).toStringAsFixed(1)} m',
    ]),
  ].where((b) => b.lignes.isNotEmpty).toList();
}

/// Position d'une borne sur le plan (mm).
Offset? positionBorneMontage(Layout l, DefResolver def, Borne b, Pose? Function(Emplacement) pose) {
  switch (b.genre) {
    case GenreBorne.composant:
      return l.cablage.composant(b.element)?.positionBroche(b.broche);
    case GenreBorne.rail:
      final r = l.rails.where((x) => x.id == b.element).firstOrNull;
      final pt = r == null ? null : def(r.defId).pointElectrique(b.broche);
      return pt == null ? null : rotateOffset(Offset(pt.x, pt.y), r!.cap) + Offset(r.x, r.y);
    case GenreBorne.alimentation:
      final a = l.alimentations.where((x) => x.id == b.element).firstOrNull;
      return a == null ? null : pose(a.pos)?.offset;
  }
}
