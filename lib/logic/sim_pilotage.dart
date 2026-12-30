// V5.9 : conduite à la main d'un train précis. La consigne (puissance, sens)
// est celle du train : l'application l'applique à la section où il roule et
// alimente la section suivante juste avant son arrivée ; une section qu'il
// vient de quitter est coupée. Un seul train par section : la consigne ne
// pilote jamais une section occupée par un autre train.
part of 'sim_session.dart';

/// Consigne d'un train.
class ConsigneTrain {
  ConsigneTrain(this.pct, this.avant);
  double pct;

  /// Sens voulu ; null : celui de la section actuelle.
  bool? avant;
}

/// Distance (mm) devant le train à partir de laquelle la section suivante est alimentée.
const double kAnticipationSection = 150;

class PilotageTrains {
  PilotageTrains(this.s);
  final SimSession s;
  final Map<String, ConsigneTrain> consignes = {};

  /// Train -> avertissement affiché (freiné, section occupée…).
  final Map<String, String> avertissements = {};

  /// Train -> sections qu'il alimente actuellement.
  final Map<String, Set<String>> _alimentees = {};
  Timer? _horloge;
  bool _interne = false;

  bool estPilote(String train) => consignes.containsKey(train);
  ConsigneTrain? de(String train) => consignes[train];

  /// Puissance voulue pour [train] (celle de la consigne, sinon celle de sa section).
  double puissance(TrainSimple t) {
    final c = consignes[t.id];
    if (c != null) return c.pct;
    final sid = s._sectionDe(t);
    return sid == null ? 0 : s.consigne(sid);
  }

  bool sens(TrainSimple t) {
    final c = consignes[t.id];
    if (c?.avant != null) return c!.avant!;
    final sid = s._sectionDe(t);
    return sid == null ? true : s.sensVoulu(sid);
  }

  /// Règle la puissance (%) et/ou le sens du train. Retourne le motif du refus.
  String? piloter(String trainId, {double? pct, bool? avant}) {
    final t = s.c.layout.trains.where((x) => x.id == trainId).firstOrNull;
    if (t == null || t.position == null) return 'Ce train n\'est pas posé sur le plan.';
    final sid = s._sectionDe(t);
    if (sid == null) return '${t.nom} n\'est pas sur une voie.';
    if (!s.c.topo.sectionsAlimentees.contains(sid)) {
      return '${t.nom} est sur une section sans alimentation : rien à piloter.';
    }
    s.pilote?.reprendreEnMain(trainId);
    final c = consignes.putIfAbsent(trainId, () => ConsigneTrain(s.consigne(sid), null));
    if (pct != null) c.pct = pct.clamp(0, 100).toDouble();
    if (avant != null) c.avant = avant;
    _horloge ??= Timer.periodic(const Duration(milliseconds: 100), (_) => tic());
    tic();
    return null;
  }

  /// Rend le train : ses sections sont coupées (il s'arrête).
  void liberer(String trainId, {bool couper = true}) {
    if (consignes.remove(trainId) == null) return;
    avertissements.remove(trainId);
    final sections = _alimentees.remove(trainId) ?? {};
    if (couper) {
      _interne = true;
      for (final id in sections) {
        if (!_alimentees.values.any((x) => x.contains(id))) {
          s._consignes.remove(id);
          s._sensVoulu.remove(id);
          s._rampe.remove(id);
          s.commanderSection(id, pct: 0, auto: true);
        }
      }
      _interne = false;
    }
    if (consignes.isEmpty) {
      _horloge?.cancel();
      _horloge = null;
    }
    s.rafraichir();
  }

  void toutLiberer({bool couper = false}) {
    for (final id in consignes.keys.toList()) {
      liberer(id, couper: couper);
    }
  }

  /// Une commande directe sur [section] reprend la main sur les trains qui y roulent.
  void surCommandeSection(String section) {
    if (_interne || consignes.isEmpty) return;
    for (final e in _alimentees.entries.toList()) {
      if (e.value.contains(section)) liberer(e.key, couper: false);
    }
  }

  /// Section devant le train (alimentée un peu avant l'arrivée).
  String? sectionDevant(PointVoie q) => s.c.planVoie.section(s.c.planVoie.avancer(q, kAnticipationSection, s._etatVoie));

  /// Sections occupées par le corps du train : nez et queue.
  Set<String> sectionsCorps(TrainSimple t, PointVoie q) {
    final v = s.c.planVoie;
    final res = <String>{};
    final nez = v.section(q);
    if (nez != null) res.add(nez);
    final queue = v.section(v.avancer(q.demiTour, math.max(t.longueurMm, 1), s._etatVoie));
    if (queue != null) res.add(queue);
    return res;
  }

  /// Un pas (10 fois par seconde) : applique les consignes aux sections.
  void tic() {
    if (consignes.isEmpty) return;
    final v = s.c.planVoie;
    // Position et sections de tous les trains posés.
    final corps = <String, Set<String>>{};
    final nez = <String, PointVoie>{};
    for (final t in s.c.layout.trains) {
      if (t.position == null) continue;
      final q = s.c.suivi.marche(t, v, s.alimSection);
      if (q == null) continue;
      nez[t.id] = q;
      corps[t.id] = sectionsCorps(t, q);
    }
    _interne = true;
    try {
      for (final id in consignes.keys.toList()) {
        final t = s.c.layout.trains.where((x) => x.id == id).firstOrNull;
        final q = nez[id];
        final mien = corps[id];
        if (t == null || q == null || mien == null) {
          liberer(id, couper: false);
          continue;
        }
        final c = consignes[id]!;
        final tete = v.section(q);
        if (tete == null) continue;
        final autres = <String, String>{}; // section -> nom du train qui l'occupe
        for (final e in corps.entries) {
          if (e.key == id) continue;
          final nom = s.c.layout.trains.where((x) => x.id == e.key).map((x) => x.nom).firstOrNull ?? e.key;
          for (final sec in e.value) {
            autres[sec] = nom;
          }
        }
        String? avert;
        final alim = <String>{...mien};
        final devant = sectionDevant(q);
        if (devant != null && !mien.contains(devant)) {
          if (autres.containsKey(devant)) {
            avert = 'Section devant occupée par ${autres[devant]} : arrêt avant d\'y entrer';
          } else if (s.c.topo.sectionsAlimentees.contains(devant)) {
            alim.add(devant);
          }
        }
        // Un garage sur relais vit du courant de sa ligne : ne pas la couper.
        for (final sec in alim.toList()) {
          final ligne = s.ligneRelais(sec);
          if (ligne != null) alim.add(ligne);
        }
        final partagees = [for (final sec in mien) if (autres.containsKey(sec)) autres[sec]!];
        if (partagees.isNotEmpty) {
          avert = 'Même section que ${partagees.first} : ils roulent ensemble (un train par section)';
        }
        // Tête : commande douce (rampe) ; les autres sections recopient la puissance réelle de la tête.
        final sensTete = c.avant != null && s.sensVoulu(tete) != c.avant;
        final ligne = s.ligneRelais(tete);
        if (ligne != null && autres.containsKey(ligne)) {
          // La ligne est prise : on ne touche qu'au relais.
          avert = 'Garage alimenté par la ligne où roule ${autres[ligne]} : il suit sa vitesse';
          if ((s.section(tete).pct > 0) != (c.pct > 0)) s.commanderSection(tete, pct: c.pct, auto: true);
        } else if (s.consigne(tete) != c.pct || sensTete) {
          s.piloterSection(tete, pct: c.pct, avant: c.avant);
        }
        final source = ligne ?? tete;
        final reel = s.section(source);
        for (final sec in alim) {
          if (sec == tete || sec == source || !s.c.topo.sectionsAlimentees.contains(sec)) continue;
          s._consignes.remove(sec);
          s._sensVoulu.remove(sec);
          s._rampe.remove(sec);
          final x = s.section(sec);
          if (s.ligneRelais(sec) != null) {
            if ((x.pct > 0) != (reel.pct > 0)) s.commanderSection(sec, pct: reel.pct, auto: true);
            continue;
          }
          if (x.pct != reel.pct || x.avant != reel.avant) s.commanderSection(sec, pct: reel.pct, avant: reel.avant, auto: true);
        }
        // Sections quittées : coupées.
        final avant = _alimentees[id] ?? {};
        for (final sec in avant.difference(alim)) {
          if (_alimentees.entries.any((e) => e.key != id && e.value.contains(sec))) continue;
          if (corps.entries.any((e) => e.key != id && e.value.contains(sec))) continue;
          s._consignes.remove(sec);
          s._sensVoulu.remove(sec);
          s._rampe.remove(sec);
          if (s.section(sec).pct != 0) s.commanderSection(sec, pct: 0, auto: true);
        }
        _alimentees[id] = alim;
        if (s.retenue(tete)) avert = 'Freiné : le canton suivant est occupé (anti-collision)';
        if (avert == null) {
          avertissements.remove(id);
        } else if (avertissements[id] != avert) {
          avertissements[id] = avert;
          s.rafraichir();
        }
      }
    } finally {
      _interne = false;
    }
  }
}
