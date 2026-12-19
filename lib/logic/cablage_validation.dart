// V2 — Validation du câblage : compatibilité des types de broches, courts-
// circuits évidents, broches requises non reliées, matériel non commandable.
import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/electrique.dart';
import '../model/layout.dart';
import 'alertes.dart';
import 'extensions.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

export 'alertes.dart' show Gravite;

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
  if (ta == 'ac' || tb == 'ac') {
    if (ta == 'ac' && tb == 'ac') {
      return f.a.element == f.b.element
          ? Probleme(Gravite.erreur, 'Court-circuit de l\'alimentation 16 V alternatif : $nA – $nB', b)
          : Probleme(Gravite.avertissement, 'Deux sources alternatives reliées : $nA – $nB', b);
    }
    final autre = ta == 'ac' ? tb : ta;
    if (_logiques.contains(autre) || autre == 'signal') {
      return Probleme(Gravite.erreur, '16 V alternatif sur la logique : $nA – $nB (carte détruite)', b);
    }
    if (const {'gnd', 'v12', 'puissance', 'sortie'}.contains(autre)) {
      return Probleme(Gravite.erreur, 'Alternatif et continu reliés : $nA – $nB', b);
    }
    if (autre == 'rail') {
      return Probleme(Gravite.erreur, '16 V alternatif sur la voie : les trains Jouef sont en continu ($nA – $nB)', b);
    }
    if (autre == 'moteur') {
      return Probleme(Gravite.avertissement, 'Moteur sur du 16 V alternatif : $nA – $nB', b);
    }
    return null;
  }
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

  _validerAlternatif(l, def, reseau, res);
  _validerEsp32(l, def, reseau, res);
  _validerTensions(l, reseau, res);
  _validerBoitiers(l, def, reseau, res);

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

  for (final t in problemesExtensions(l)) {
    res.add(Probleme(Gravite.avertissement, t));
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
  mat.boutons.forEach((k, v) => usage(v, 'bouton $k'));
  mat.aiguillages.forEach((k, v) {
    for (final c in v) {
      usage(c?.pin, 'aiguillage $k');
      usage(c?.pin2, 'aiguillage $k');
    }
  });
  // Boutons physiques.
  final cibles = {for (final (cle, _) in ciblesBouton(l, def)) cle};
  for (final c in cab.composants) {
    if (c.type != 'bouton') continue;
    final a = Borne.composant(c.id, 'A'), b = Borne.composant(c.id, 'B');
    if (cab.filsDe(a).isEmpty && cab.filsDe(b).isEmpty) continue;
    if (!mat.boutons.containsKey(c.id)) {
      res.add(Probleme(Gravite.avertissement,
          '${c.nom} : relier une borne à une E/S de la carte et l\'autre à la masse', [a, b]));
    }
    final cible = c.params['cible'];
    if (cible == null) {
      res.add(Probleme(Gravite.info, '${c.nom} : aucune action choisie', [a]));
    } else if (!cibles.contains(cible)) {
      res.add(Probleme(Gravite.avertissement, '${c.nom} : l\'élément commandé n\'existe plus', [a]));
    } else {
      final cl = '$cible';
      final cable = cl.startsWith('aig:')
          ? mat.aiguillages.containsKey(cl.substring(4))
          : cl.startsWith('lum:')
              ? mat.lumieres.containsKey(cl.substring(4))
              : (() {
                  final q = cl.substring(4).split('/');
                  final v = q.length == 2 ? int.tryParse(q[1]) : null;
                  return v != null && (mat.relais[q[0]]?.containsKey(v) ?? false);
                })();
      if (!cable) {
        res.add(Probleme(Gravite.avertissement,
            '${c.nom} : l\'élément commandé n\'est pas câblé à la carte, le bouton sera sans effet', [a]));
      }
    }
  }

  utilisees.forEach((k, v) {
    final distinctes = v.toSet();
    if (distinctes.length > 1) {
      res.add(Probleme(Gravite.avertissement, 'Broche $k partagée : ${distinctes.join(', ')}'));
    }
  });
  return res;
}

const _typesContinu = {'v12', 'puissance', 'v5', 'v3', 'vin', 'gnd', 'sortie', 'rail'};

/// Contrôles propres au 16 V alternatif : mélanges indirects (par un nœud, un
/// contact de relais ou un bouton) et retour des moteurs d'aiguillage.
void _validerAlternatif(Layout l, DefResolver def, Reseau reseau, List<Probleme> res) {
  final cab = l.cablage;
  List<Borne> acDe(Borne b) => reseau.membres(b).where((x) => typeBorne(l, def, x) == 'ac').toList();
  bool continuSur(Borne b) =>
      reseau.membres(b).any((x) => _typesContinu.contains(typeBorne(l, def, x)));

  // Nœuds contenant une borne alternative.
  final vus = <int>{};
  for (final c in cab.composants) {
    if (c.type != 'alim_16vac') continue;
    for (final id in ['AC1', 'AC2']) {
      final b = Borne.composant(c.id, id);
      final n = reseau.net(b);
      if (n == null || !vus.add(n)) continue;
      final m = reseau.membres(b);
      if (m.length < 2) continue;
      final autre = Borne.composant(c.id, id == 'AC1' ? 'AC2' : 'AC1');
      final dejaDirect = res.any((p) => p.niveau == Gravite.erreur && p.bornes.any(m.contains));
      if (dejaDirect) continue;
      if (reseau.net(autre) == n) {
        res.add(Probleme(Gravite.erreur, '${c.nom} : les deux bornes ~ sont reliées (court-circuit)', m));
      } else if (m.any((x) {
        final t = typeBorne(l, def, x);
        return _typesContinu.contains(t) || t == 'gpio' || t == 'logique' || t == 'vcc' || t == 'signal';
      })) {
        res.add(Probleme(Gravite.erreur,
            'Alternatif mélangé au continu ou à la logique sur le nœud de ${c.nom} ${id == 'AC1' ? '~ 1' : '~ 2'}', m));
      }
    }
  }

  for (final c in cab.composants) {
    final d = c.def;
    if (d == null) continue;
    // Contacts d'une même voie de relais : soit alternatif, soit continu.
    if (d.categorie == 'relais' || c.type == 'bouton') {
      final groupes = <String, List<Borne>>{};
      for (final br in d.broches) {
        if (br.type != 'contact') continue;
        groupes.putIfAbsent(br.canal ?? '', () => []).add(Borne.composant(c.id, br.id));
      }
      groupes.forEach((voie, bornes) {
        final alt = bornes.any((b) => acDe(b).isNotEmpty);
        if (!alt) return;
        if (c.type == 'bouton') {
          res.add(Probleme(Gravite.erreur,
              '${c.nom} : 16 V alternatif sur un bouton relié à la carte (utiliser un relais)', bornes));
        } else if (bornes.any(continuSur)) {
          res.add(Probleme(Gravite.erreur,
              '${c.nom} voie $voie : alternatif et continu mélangés sur les contacts', bornes));
        }
      });
    }
    if (c.type == 'led') {
      final bornes = [Borne.composant(c.id, 'A'), Borne.composant(c.id, 'K')];
      if (bornes.any((b) => acDe(b).isNotEmpty)) {
        res.add(Probleme(Gravite.avertissement, '${c.nom} : LED sur du 16 V alternatif (ajouter une diode)', bornes));
      }
    }
  }

  // Bobine alimentée par un relais en alternatif : le commun du moteur doit
  // revenir sur l'autre borne de la même source.
  for (final r in l.rails) {
    final d = def(r.defId);
    if (!d.estAiguillage) continue;
    final communs = [
      for (final p in d.pointsElectriques)
        if (p.role == 'moteur_commun') Borne.rail(r.id, p.id)
    ];
    for (final p in d.pointsElectriques) {
      if (p.role != 'moteur_pos') continue;
      final bobine = Borne.rail(r.id, p.id);
      for (final x in reseau.membres(bobine)) {
        if (x.genre != GenreBorne.composant) continue;
        final k = cab.composant(x.element);
        final mm = RegExp(r'^(NO|NC)(\d+)$').firstMatch(x.broche);
        if (k?.def?.categorie != 'relais' || mm == null) continue;
        for (final src in acDe(Borne.composant(k!.id, 'COM${mm.group(2)}'))) {
          final retour = Borne.composant(src.element, src.broche == 'AC1' ? 'AC2' : 'AC1');
          if (communs.isNotEmpty && !communs.any((m) => reseau.net(m) == reseau.net(retour))) {
            res.add(Probleme(Gravite.avertissement,
                'Aiguillage ${r.id} : relier le commun du moteur à l\'autre borne ~ de l\'alimentation 16 V',
                [...communs, retour]));
            break;
          }
        }
      }
    }
  }
}


/// V3.2 — contrôles propres à l'ESP32 DevKit : broches d'entrée seule,
/// broches de démarrage, niveau 3,3 V face aux modules relais 5 V et
/// alimentations à ne pas mélanger.
void _validerEsp32(Layout l, DefResolver def, Reseau reseau, List<Probleme> res) {
  final cab = l.cablage;
  int? gpio(Borne b) {
    if (b.genre != GenreBorne.composant) return null;
    if (cab.composant(b.element)?.type != 'esp32') return null;
    final m = RegExp(r'^D(\d+)$').firstMatch(b.broche);
    return m == null ? null : int.parse(m.group(1)!);
  }

  bool estSortieLogique(Borne b) {
    if (b.genre != GenreBorne.composant) return false;
    final c = cab.composant(b.element);
    final d = c?.def;
    if (c == null || d == null) return false;
    if (d.categorie == 'puissance' || d.categorie == 'relais') {
      return d.broche(b.broche)?.type == 'logique';
    }
    return c.type == 'led' || c.type == 'ampoule';
  }

  final vus = <String>{};
  for (final f in cab.fils) {
    for (final (e, autre) in [(f.a, f.b), (f.b, f.a)]) {
      final n = gpio(e);
      if (n == null) continue;
      final nom = 'GPIO$n';
      final cle = '${e.cle}>${autre.cle}';
      if (!vus.add(cle)) continue;
      // Les LED / lampes sont câblées vers la masse : repérées par leur anode.
      final sortie = estSortieLogique(autre);
      if (sortie && kGpioEntreeSeuleEsp32.contains(n)) {
        res.add(Probleme(Gravite.erreur,
            '$nom est une entrée seule de l\'ESP32 (pas de sortie) : ${_nom(l, def, autre)} ne peut pas être commandé. Utilisez une autre broche.',
            [e, autre]));
      }
      final note = kNotesGpioEsp32[n];
      if (note != null && !(n == 21 || n == 22) ) {
        res.add(Probleme(n == 12 ? Gravite.erreur : Gravite.avertissement, '$nom : $note', [e]));
      }
    }
  }

  // Modules relais : niveau logique et alimentation.
  for (final c in cab.composants) {
    if (c.def?.categorie != 'relais') continue;
    final entrees = c.def!.broches.where((b) => b.type == 'logique').toList();
    final surEsp = entrees.any((b) => reseau.membres(Borne.composant(c.id, b.id)).any((x) => gpio(x) != null));
    if (!surEsp) continue;
    final vcc = c.def!.broches.where((b) => b.type == 'vcc');
    for (final b in vcc) {
      final m = reseau.membres(Borne.composant(c.id, b.id));
      final surVin = m.any((x) => x.genre == GenreBorne.composant && x.broche == 'VIN' && cab.composant(x.element)?.type == 'esp32');
      final sur3v3 = m.any((x) => x.genre == GenreBorne.composant && x.broche == '3V3' && cab.composant(x.element)?.type == 'esp32');
      if (surVin) {
        res.add(Probleme(Gravite.avertissement,
            '${c.nom} : module 5 V actif à l\'état bas commandé en 3,3 V. Au repos (3,3 V face à 5 V) le relais peut rester collé. '
            'Alimentez l\'optocoupleur (VCC) en 3V3 et la bobine (JD-VCC, cavalier retiré) en 5 V.',
            m.toList()));
      } else if (sur3v3) {
        res.add(Probleme(Gravite.info,
            '${c.nom} : VCC sur 3V3. Retirez le cavalier JD-VCC et alimentez JD-VCC en 5 V (VIN ou alimentation externe) : '
            'le 3V3 de l\'ESP32 ne peut pas fournir les bobines.',
            m.toList()));
      }
    }
  }

  // Alimentations : le 5 V du L298N ne doit pas rejoindre le 3V3, ni VIN en parallèle de l'USB.
  for (final c in cab.composants) {
    if (c.type != 'l298n') continue;
    final m = reseau.membres(Borne.composant(c.id, '5V'));
    if (m.any((x) => x.genre == GenreBorne.composant && x.broche == '3V3' && cab.composant(x.element)?.type == 'esp32')) {
      res.add(Probleme(Gravite.erreur, '${c.nom} : le 5 V du L298N est relié à la broche 3V3 de l\'ESP32 (carte détruite).', m.toList()));
    } else if (m.any((x) => x.genre == GenreBorne.composant && x.broche == 'VIN' && cab.composant(x.element)?.type == 'esp32')) {
      res.add(Probleme(Gravite.avertissement,
          '${c.nom} : le 5 V du L298N alimente VIN de l\'ESP32 ; ne branchez pas l\'USB en même temps (deux sources 5 V en conflit).',
          m.toList()));
    }
  }
}

/// Plage admise pour l'alternatif des moteurs d'aiguillage Jouef.
const double kAcMinV = 12, kAcMaxV = 18;

/// V3.2 — tensions réglées sur les alimentations : continu du L298N dans la
/// plage du plan, alternatif des moteurs d'aiguillage, rail plafonné.
void _validerTensions(Layout l, Reseau reseau, List<Probleme> res) {
  String v(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
  for (final k in l.cablage.composants) {
    final t = (k.params['tension'] as num?)?.toDouble();
    if (t == null) continue;
    if (k.type == 'alim_16vac' && (t < kAcMinV || t > kAcMaxV)) {
      res.add(Probleme(Gravite.avertissement,
          '${k.nom} : ${v(t)} V alternatif hors de la plage des moteurs d\'aiguillage (${kAcMinV.toStringAsFixed(0)} à ${kAcMaxV.toStringAsFixed(0)} V) : '
          '${t < kAcMinV ? 'les aiguillages risquent de ne pas basculer' : 'risque de surchauffe des bobines'}.',
          [Borne.composant(k.id, 'AC1')]));
    }
    if (k.type == 'alim_12v') {
      final alimenteL298 = reseau
          .membres(Borne.composant(k.id, 'P'))
          .any((x) => x.genre == GenreBorne.composant && x.broche == '12V' && l.cablage.composant(x.element)?.type == 'l298n');
      if (alimenteL298 && (t < l.tensionMinV || t > l.tensionMaxV)) {
        res.add(Probleme(Gravite.avertissement,
            '${k.nom} : ${v(t)} V sur le L298N, hors de la plage admise (${l.tensionMinV.toStringAsFixed(0)} à ${l.tensionMaxV.toStringAsFixed(0)} V).',
            [Borne.composant(k.id, 'P')]));
      } else if (alimenteL298 && t - kChuteL298n > l.tensionRailMaxV) {
        res.add(Probleme(Gravite.info,
            '${k.nom} : ${v(t)} V − chute du L298N = ${v(t - kChuteL298n)} V > tension de rail maximale ${v(l.tensionRailMaxV)} V : la consigne est plafonnée.',
            [Borne.composant(k.id, 'P')]));
      }
    }
  }
}


/// V3.2 — boîtier Jouef : le commun doit être alimenté en 16 V alternatif et
/// chaque cosse utilisée doit aboutir à une bobine d'aiguillage.
void _validerBoitiers(Layout l, DefResolver def, Reseau reseau, List<Probleme> res) {
  for (final k in l.cablage.composants) {
    if (k.type != 'boitier_jouef') continue;
    final d = k.def!;
    final com = Borne.composant(k.id, 'COM');
    final cosses = [
      for (final b in d.broches)
        if (b.id != 'COM' && l.cablage.fils.any((f) => f.touche(Borne.composant(k.id, b.id)))) b
    ];
    final alimente = reseau.membres(com).any(
        (x) => x.genre == GenreBorne.composant && l.cablage.composant(x.element)?.type == 'alim_16vac');
    if (cosses.isNotEmpty && !alimente) {
      res.add(Probleme(Gravite.avertissement,
          '${k.nom} : le commun n\'est pas relié à l\'alimentation 16 V alternatif : les inverseurs ne commandent rien.',
          [com]));
    }
    for (final b in cosses) {
      final bobine = reseau.membres(Borne.composant(k.id, b.id)).any(
          (x) => x.genre == GenreBorne.rail && typeBorne(l, def, x) == 'bobine');
      if (!bobine) {
        res.add(Probleme(Gravite.avertissement,
            '${k.nom}.${b.nom} : cette cosse n\'aboutit à aucune bobine d\'aiguillage.',
            [Borne.composant(k.id, b.id)]));
      }
    }
    res.add(Probleme(Gravite.info,
        '${k.nom} : brochage du boîtier Jouef modélisé (commun + 2 cosses A/B par inverseur) — à vérifier au multimètre sur le boîtier réel.',
        [com]));
  }
}
