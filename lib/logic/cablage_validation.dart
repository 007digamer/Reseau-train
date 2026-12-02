// V2 — Validation du câblage : compatibilité des types de broches, courts-
// circuits évidents, broches requises non reliées, matériel non commandable.
import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/electrique.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

enum Gravite { erreur, avertissement, info }

class Probleme {
  final Gravite niveau;
  final String texte;
  final List<Borne> bornes;
  const Probleme(this.niveau, this.texte, [this.bornes = const []]);
}

/// Type d'une borne : type de broche, ou « rail » / « bobine » / « moteur » /
/// « signal » / « commun » / « passif » pour les points d'un rail posé,
/// « rail » pour une borne d'alimentation de voie.
String typeBorne(Layout l, DefResolver def, Borne b) {
  switch (b.genre) {
    case GenreBorne.composant:
      return l.cablage.composant(b.element)?.def?.broche(b.broche)?.type ?? 'passif';
    case GenreBorne.alimentation:
      return 'rail';
    case GenreBorne.rail:
      for (final r in l.rails) {
        if (r.id != b.element) continue;
        final p = def(r.defId).pointElectrique(b.broche);
        return p == null ? 'passif' : natureRole(p.role);
      }
      return 'passif';
  }
}

String _nom(Layout l, DefResolver def, Borne b) {
  switch (b.genre) {
    case GenreBorne.composant:
      final c = l.cablage.composant(b.element);
      final br = c?.def?.broche(b.broche);
      return '${c?.nom ?? b.element}.${br?.nom ?? b.broche}';
    case GenreBorne.alimentation:
      return 'Alim ${b.element} ${b.broche == 'g' ? 'rail gauche' : 'rail droit'}';
    case GenreBorne.rail:
      for (final r in l.rails) {
        if (r.id != b.element) continue;
        final p = def(r.defId).pointElectrique(b.broche);
        return '${b.element}.${p?.nom ?? b.broche}';
      }
      return b.cle;
  }
}

const _sources = {'v5', 'v3', 'v12'};
const _logiques = {'gpio', 'logique', 'vcc', 'v5', 'v3', 'vin'};

/// Vérifie la compatibilité de deux bornes reliées directement par un fil.
Probleme? verifierFil(Layout l, DefResolver def, Fil f) {
  final ta = typeBorne(l, def, f.a), tb = typeBorne(l, def, f.b);
  final nA = _nom(l, def, f.a), nB = _nom(l, def, f.b);
  bool paire(bool Function(String) x, bool Function(String) y) =>
      (x(ta) && y(tb)) || (x(tb) && y(ta));
  bool est(String t, String v) => t == v;
  final b = [f.a, f.b];

  if (f.a == f.b) return Probleme(Gravite.erreur, 'Fil bouclé sur $nA', b);
  if (paire((t) => _sources.contains(t) || t == 'vin' || t == 'puissance', (t) => t == 'gnd')) {
    return Probleme(Gravite.erreur, 'Court-circuit : $nA relié à $nB (alimentation sur la masse)', b);
  }
  if (paire((t) => _sources.contains(t), (t) => _sources.contains(t)) && ta != tb) {
    return Probleme(Gravite.erreur, 'Deux tensions différentes reliées : $nA et $nB', b);
  }
  if (paire((t) => t == 'v12' || t == 'puissance', (t) => _logiques.contains(t))) {
    return Probleme(Gravite.erreur, '12 V sur une broche logique : $nA – $nB', b);
  }
  if (paire((t) => t == 'rail', (t) => _logiques.contains(t) || t == 'signal')) {
    return Probleme(Gravite.erreur, 'Tension de voie sur une entrée logique : $nA – $nB', b);
  }
  if (paire((t) => t == 'sortie', (t) => t == 'gnd' || t == 'v12' || t == 'puissance' || _logiques.contains(t))) {
    return Probleme(Gravite.erreur, 'Sortie de pont en H reliée à une alimentation ou à la logique : $nA – $nB', b);
  }
  if (paire((t) => t == 'sortie', (t) => t == 'sortie')) {
    return Probleme(Gravite.avertissement, 'Deux sorties de pont reliées : $nA – $nB (court-circuit si elles diffèrent)', b);
  }
  if (est(ta, 'gpio') && est(tb, 'gpio')) {
    return Probleme(Gravite.avertissement, 'Deux E/S numériques reliées : $nA – $nB', b);
  }
  if (paire((t) => t == 'gpio', (t) => _sources.contains(t) || t == 'gnd')) {
    return Probleme(Gravite.avertissement, 'E/S numérique reliée à une alimentation : $nA – $nB', b);
  }
  if (paire((t) => t == 'puissance', (t) => t == 'vcc' || t == 'v5' || t == 'v3')) {
    return Probleme(Gravite.avertissement, 'Entrée 12 V reliée à une sortie 5 V / 3,3 V : $nA – $nB', b);
  }
  if (paire((t) => t == 'bobine' || t == 'moteur', (t) => t == 'gpio')) {
    return Probleme(Gravite.avertissement,
        'Bobine / moteur directement sur une E/S : prévoir un relais ou un pont en H ($nA – $nB)', b);
  }
  if (paire((t) => t == 'signal', (t) => t == 'sortie' || t == 'puissance' || t == 'v12')) {
    return Probleme(Gravite.erreur, 'Signal de détecteur relié à une sortie de puissance : $nA – $nB', b);
  }
  return null;
}

List<Probleme> validerCablage(Layout l, DefResolver def, Topologie topo) {
  final res = <Probleme>[];
  final cab = l.cablage;
  if (cab.vide) return res;
  final existe = existeBorne(l, def);

  for (final f in cab.fils) {
    if (!existe(f.a) || !existe(f.b)) {
      res.add(Probleme(Gravite.avertissement, 'Fil ${f.id} : une extrémité n\'existe plus', [f.a, f.b]));
      continue;
    }
    final p = verifierFil(l, def, f);
    if (p != null) res.add(p);
  }

  // Nœuds : courts-circuits indirects.
  final reseau = Reseau(cab, existe: existe);
  final vus = <int>{};
  for (final f in cab.fils) {
    if (!existe(f.a) || !existe(f.b)) continue;
    final n = reseau.net(f.a);
    if (n == null || !vus.add(n)) continue;
    final m = reseau.membres(f.a);
    final types = {for (final b in m) typeBorne(l, def, b)};
    final src = types.where(_sources.contains).toSet();
    final nomsBornes = m.take(4).map((b) => _nom(l, def, b)).join(', ');
    if (types.contains('gnd') && (src.isNotEmpty || types.contains('puissance') || types.contains('vin'))) {
      // Déjà signalé fil par fil seulement si direct.
      final dejaDirect = res.any((p) => p.niveau == Gravite.erreur && p.bornes.any(m.contains));
      if (!dejaDirect) {
        res.add(Probleme(Gravite.erreur, 'Court-circuit via le nœud : $nomsBornes…', m));
      }
    }
    if (src.length > 1 && !res.any((p) => p.bornes.any(m.contains))) {
      res.add(Probleme(Gravite.erreur, 'Tensions différentes sur un même nœud : $nomsBornes…', m));
    }
    // Les deux files d'une même alimentation de voie ne doivent pas se toucher.
    for (final a in l.alimentations) {
      final g = Borne.alimentation(a.id, 'g'), d = Borne.alimentation(a.id, 'd');
      if (reseau.net(g) == n && reseau.net(d) == n) {
        res.add(Probleme(Gravite.erreur, 'Alimentation ${a.id} : rail gauche et droit reliés (court-circuit de voie)', [g, d]));
      }
    }
    // Deux sorties de canaux L298N différents sur un même nœud de voie.
    final sorties = m.where((b) => typeBorne(l, def, b) == 'sortie').toList();
    final composantsSortie = {for (final b in sorties) b.element};
    if (sorties.length > 1 && composantsSortie.length > 1) {
      res.add(Probleme(Gravite.avertissement, 'Sorties de deux modules reliées entre elles', sorties));
    }
  }

  // Broches requises non reliées (composants utilisés).
  for (final c in cab.composants) {
    final d = c.def;
    if (d == null) {
      res.add(Probleme(Gravite.avertissement, '${c.nom} : type de composant inconnu'));
      continue;
    }
    final utilise = d.broches.any((b) => cab.filsDe(Borne.composant(c.id, b.id)).isNotEmpty);
    if (!utilise) {
      res.add(Probleme(Gravite.info, '${c.nom} : aucun fil'));
      continue;
    }
    for (final b in d.broches) {
      if (b.requis && cab.filsDe(Borne.composant(c.id, b.id)).isEmpty) {
        res.add(Probleme(Gravite.avertissement, '${c.nom} : broche ${b.nom} requise non reliée',
            [Borne.composant(c.id, b.id)]));
      }
    }
    // Chaque module logique a besoin d'une masse commune avec la carte.
    if (d.categorie == 'puissance' || d.categorie == 'relais') {
      final gnd = d.broches.where((b) => b.type == 'gnd').toList();
      final relie = gnd.any((b) => reseau.membres(Borne.composant(c.id, b.id)).any((x) =>
          x.genre == GenreBorne.composant &&
          x.element != c.id &&
          (cab.composant(x.element)?.def?.estCarte ?? false)));
      if (!relie && d.broches.any((b) => b.type == 'logique' && cab.filsDe(Borne.composant(c.id, b.id)).isNotEmpty)) {
        res.add(Probleme(Gravite.avertissement, '${c.nom} : la masse n\'est pas commune avec la carte de commande'));
      }
    }
  }

  // Éléments du plan sans câblage.
  final mat = deduireMateriel(l, def, topo);
  res.addAll(mat.problemes.map((t) => Probleme(Gravite.avertissement, t)));
  for (final a in l.alimentations) {
    final sid = topo.sectionParAlim[a.id];
    if (sid != null && !mat.sections.containsKey(sid)) {
      final cable = cab.filsDe(Borne.alimentation(a.id, 'g')).isNotEmpty ||
          cab.filsDe(Borne.alimentation(a.id, 'd')).isNotEmpty;
      res.add(Probleme(
          cable ? Gravite.avertissement : Gravite.info,
          cable
              ? 'Alimentation ${a.id} : câblée mais aucun L298N / relais piloté ne la commande'
              : 'Alimentation ${a.id} : non câblée (non pilotable)'));
    }
  }
  for (final r in l.rails) {
    final d = def(r.defId);
    if (d.estAiguillage && !mat.aiguillages.containsKey(r.id)) {
      res.add(Probleme(Gravite.info, 'Aiguillage ${r.id} : non câblé (non pilotable)'));
    }
    if (d.estPlaque && !mat.plaques.containsKey(r.id)) {
      res.add(Probleme(Gravite.info, 'Plaque ${r.id} : moteur non câblé sur un L298N'));
    }
    if (d.capteur == 'detection' && !mat.detecteurs.containsKey(r.id)) {
      res.add(Probleme(Gravite.info, 'Détecteur ${r.id} : signal non relié à une E/S'));
    }
  }

  // Conflit de broche : une même E/S utilisée par deux fonctions différentes.
  final utilisees = <String, List<String>>{};
  void usage(PinCarte? p, String fonction) {
    if (p == null) return;
    utilisees.putIfAbsent(p.toString(), () => []).add(fonction);
  }

  for (final s in mat.sections.values) {
    usage(s.in1, 'section ${s.sectionId} IN1');
    usage(s.in2, 'section ${s.sectionId} IN2');
    usage(s.en, 'section ${s.sectionId} EN');
    usage(s.relais, 'section ${s.sectionId} relais');
  }
  mat.detecteurs.forEach((k, v) => usage(v, 'détecteur $k'));
  mat.aiguillages.forEach((k, v) {
    for (final c in v) {
      usage(c?.pin, 'aiguillage $k');
      usage(c?.pin2, 'aiguillage $k');
    }
  });
  utilisees.forEach((k, v) {
    final distinctes = v.toSet();
    if (distinctes.length > 1) {
      res.add(Probleme(Gravite.avertissement, 'Broche $k partagée : ${distinctes.join(', ')}'));
    }
  });
  return res;
}
