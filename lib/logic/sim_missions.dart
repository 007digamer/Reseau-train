// V5.9 : exécution des itinéraires de gare à gare (missions) et promenade au
// hasard du mode auto. Partie de [SimSession] pour partager ses commandes.
part of 'sim_session.dart';

enum EtatMission { attendDepart, cherche, aiguillages, roule, enGare, finie, erreur }

/// Un train qui exécute un itinéraire.
class Mission {
  Mission(this.it, this.train) : arrets = _arretsDe(it);
  final Itineraire it;
  final String train;
  final List<bool> arrets;
  EtatMission etat = EtatMission.attendDepart;
  String message = 'En attente du départ';

  /// Dernière étape atteinte (-1 : pas encore partie).
  int idx = -1;
  int sens = 1; // aller / retour
  int sensProchain = 1; // sens (aller / retour) une fois le tronçon en cours terminé
  PlanChemin? plan;

  /// Étapes du tronçon en cours : points de passage puis l'arrêt.
  List<int> troncon = [];
  List<(String, int)> file = []; // aiguillages à régler
  double pause = 0;
  double depuisPlan = 0;
  final Set<String> reservees = {};
  bool detecteurVu = false;
  double? minutePrecedente;

  bool get active => etat != EtatMission.finie && etat != EtatMission.erreur;

  static List<bool> _arretsDe(Itineraire it) {
    final n = it.etapes.length;
    return [
      for (var i = 0; i < n; i++)
        it.etapes[i].arret || i == n - 1 || (it.mode == ModeItineraire.allerRetour && i == 0)
    ];
  }
}

/// Pause (s) entre deux aiguillages (alimentation 16 V ménagée) et après une plaque.
const double kPauseAiguillage = 0.6, kPausePlaque = 3.0;

/// Distance (mm) avant un aiguillage en deçà de laquelle on ne le manœuvre plus.
const double kDistanceAiguillage = 350;

class Missions {
  Missions(this.s);
  final SimSession s;
  final List<Mission> liste = [];

  PlanVoie get _v => s.c.planVoie;
  List<Mission> get actives => [for (final m in liste) if (m.active) m];

  Mission? de(String itineraire) => liste.where((m) => m.it.id == itineraire).lastOrNull;
  Mission? pourTrain(String train) => actives.where((m) => m.train == train).firstOrNull;
  bool enCours(String itineraire) => actives.any((m) => m.it.id == itineraire);

  /// Lance l'itinéraire [it] avec [train] (sinon celui de l'itinéraire). Retourne le motif du refus.
  String? lancer(Itineraire it, {String? train}) {
    if (!it.gareAGare) return 'Cet itinéraire est un ancien itinéraire d\'aiguillages.';
    final gares = s.c.layout.automatismes.gares;
    for (final e in it.etapes) {
      if (!gares.any((g) => g.id == e.gare)) return 'Gare ${e.gare} introuvable : modifie l\'itinéraire.';
    }
    if (it.etapes.length < 2) return 'Il faut au moins deux gares.';
    final id = train ?? it.train;
    final t = s.c.layout.trains.where((x) => x.id == id).firstOrNull;
    if (t == null) return 'Choisis un train pour cet itinéraire.';
    if (t.position == null) return '${t.nom} n\'est pas posé sur le plan.';
    if (enCours(it.id)) return 'Cet itinéraire est déjà en cours.';
    if (pourTrain(t.id) != null) return '${t.nom} exécute déjà un itinéraire.';
    s.pilotage.liberer(t.id, couper: false); // la mission prend le train
    liste.removeWhere((m) => m.it.id == it.id && !m.active);
    if (s.pilote == null) {
      final r = s.demarrerAuto();
      if (r != null) return r;
      s.pilote!.solo = true;
    }
    final m = Mission(it, t.id);
    liste.add(m);
    if (it.depart == DepartItineraire.maintenant) {
      _demarrer(m);
    } else {
      m.message = it.depart == DepartItineraire.heure
          ? 'Départ à ${ecrireHeure(it.heure.toDouble())}'
          : 'Départ quand le détecteur ${it.detecteur ?? '?'} s\'active';
    }
    s.rafraichir();
    return null;
  }

  /// Arrête la mission de l'itinéraire [id] ; le train s'immobilise.
  void arreter(String id) {
    for (final m in actives.where((m) => m.it.id == id).toList()) {
      _terminer(m, EtatMission.finie, 'Arrêté', couper: true);
    }
  }

  void toutArreter() {
    for (final m in actives.toList()) {
      _terminer(m, EtatMission.finie, 'Arrêté', couper: false);
    }
  }

  void _liberer(Mission m) {
    final p = s.pilote;
    p?.cibles.remove(m.train);
    p?.vitessesMission.remove(m.train);
    p?.attentesMission.remove(m.train);
    p?.retenus.remove(m.train);
    p?.bloques.remove(m.train);
    m.reservees.clear();
    m.plan = null;
    m.file.clear();
  }

  void _terminer(Mission m, EtatMission etat, String message, {bool couper = true}) {
    _liberer(m);
    m.etat = etat;
    m.message = message;
    final t = s.c.layout.trains.where((x) => x.id == m.train).firstOrNull;
    final sid = t == null || t.position == null ? null : s._sectionDe(t);
    final e = s.pilote?.etats[m.train];
    if (couper && sid != null && s.pilote != null) {
      e
        ?..phase = PhaseAuto.attente
        ..pct = 0
        ..resteAttente = 0;
      s.commanderSection(sid, pct: 0, auto: true);
    }
    final p = s.pilote;
    if (p != null && p.solo && actives.isEmpty) s.arreterAuto(couper: false);
    s.rafraichir();
  }

  // ------------------------------------------------------------ départ
  void _demarrer(Mission m) {
    final p = s.pilote;
    final t = _train(m);
    if (p == null || t == null) return;
    final q = s.c.suivi.marche(t, _v, s.alimSection);
    final sid = q == null ? null : _v.section(q);
    if (q == null || sid == null) return _terminer(m, EtatMission.erreur, 'Train hors de la voie.');
    final e = p.etat(m.train, puissanceActuelle: s.section(sid).pct);
    e
      ..phase = PhaseAuto.attente
      ..pct = 0
      ..resteAttente = 0
      ..departHeure = null
      ..gare = null;
    p.retenus.add(m.train);
    if (s.section(sid).pct > 0) s.commanderSection(sid, pct: 0, auto: true);
    // Déjà en gare à la première étape : on part de là.
    final g0 = _gare(m.it.etapes.first.gare);
    if (g0 != null && _prochede(q, g0.pos, 120)) {
      m.idx = 0;
      e.gare = g0.id;
    }
    m.etat = EtatMission.cherche;
    m.message = 'Recherche du chemin…';
    m.depuisPlan = 99;
  }

  // ------------------------------------------------------------ pas de temps
  void tic(double dt) {
    final p = s.pilote;
    if (p == null) return;
    for (final m in actives.toList()) {
      final t = _train(m);
      if (t == null || t.position == null) {
        _terminer(m, EtatMission.erreur, 'Train retiré du plan.');
        continue;
      }
      if (m.etat != EtatMission.attendDepart && p.etats[m.train]?.phase == PhaseAuto.manuel) {
        _terminer(m, EtatMission.erreur, 'Train repris à la main : itinéraire arrêté.', couper: false);
        continue;
      }
      switch (m.etat) {
        case EtatMission.attendDepart:
          if (_departAtteint(m, p)) _demarrer(m);
        case EtatMission.enGare:
          // Le plan du tronçon suivant se prépare juste avant la fin de l'attente.
          if (p.secondesRestantes(m.train) <= 2.0) {
            m.etat = EtatMission.cherche;
            m.depuisPlan = 99;
            m.message = 'Recherche du chemin…';
          }
        case EtatMission.cherche:
          m.depuisPlan += dt;
          if (m.depuisPlan >= 2.0) {
            m.depuisPlan = 0;
            _planifier(m, t, p);
          }
        case EtatMission.aiguillages:
          _regler(m, dt, p);
        case EtatMission.roule:
          _suivre(m, t, p, dt);
        case EtatMission.finie:
        case EtatMission.erreur:
          break;
      }
    }
  }

  bool _departAtteint(Mission m, PiloteAuto p) {
    switch (m.it.depart) {
      case DepartItineraire.maintenant:
        return true;
      case DepartItineraire.heure:
        final now = p.minute;
        final prev = m.minutePrecedente;
        m.minutePrecedente = now;
        if (prev == null) return false;
        final cible = (now / 1440).floor() * 1440.0 + m.it.heure;
        return prev < cible && now >= cible;
      case DepartItineraire.detecteur:
        final actif = m.it.detecteur != null && s.c.occupation.detecteurs.contains(m.it.detecteur);
        final front = actif && !m.detecteurVu;
        m.detecteurVu = actif;
        return front;
    }
  }

  // ------------------------------------------------------------ planification
  /// Étape qui suit [i] en allant dans le sens [sens] : (étape, nouveau sens) ou null.
  (int, int)? _suivante(Mission m, int i, int sens) {
    final n = m.it.etapes.length;
    switch (m.it.mode) {
      case ModeItineraire.uneFois:
        return i + 1 < n ? (i + 1, 1) : null;
      case ModeItineraire.boucle:
        return ((i + 1) % n, 1);
      case ModeItineraire.allerRetour:
        if (sens > 0) return i + 1 < n ? (i + 1, 1) : (i - 1, -1);
        return i - 1 >= 0 ? (i - 1, -1) : (i + 1, 1);
    }
  }

  /// Tronçon à parcourir : points de passage puis prochain arrêt ; null si l'itinéraire est fini.
  ({List<int> etapes, int sens})? _prochainTroncon(Mission m) {
    final n = m.it.etapes.length;
    final etapes = <int>[];
    var i = m.idx, sens = m.sens;
    for (var k = 0; k <= n; k++) {
      final x = i < 0 ? (0, 1) : _suivante(m, i, sens);
      if (x == null) break;
      i = x.$1;
      sens = x.$2;
      etapes.add(i);
      if (m.arrets[i] || k == n) return (etapes: etapes, sens: sens);
    }
    return etapes.isEmpty ? null : (etapes: etapes, sens: sens);
  }

  void _planifier(Mission m, TrainSimple t, PiloteAuto p) {
    final prochain = _prochainTroncon(m);
    if (prochain == null) {
      _terminer(m, EtatMission.finie, 'Terminé', couper: false);
      return;
    }
    final q = s.c.suivi.marche(t, _v, s.alimSection);
    if (q == null) return _terminer(m, EtatMission.erreur, 'Train hors de la voie.');
    final cibles = [for (final i in prochain.etapes) _gare(m.it.etapes[i].gare)!.pos];
    final plan = Planificateur(_v).chercherVia(q, cibles,
        bloquees: _bloquees(m),
        imposes: _imposes(m, enMarche: false),
        actuels: _actuels(),
        choix: m.it.chemin);
    final dernier = m.it.etapes[prochain.etapes.last];
    final nomGare = _gare(dernier.gare)!.nom;
    if (plan == null) {
      m.message = 'Aucun chemin libre vers $nomGare : j\'attends…';
      s.rafraichir();
      return;
    }
    if (plan.demiTour) {
      final sid = s._sectionDe(t);
      if (sid != null) s.commanderSection(sid, avant: !s.section(sid).avant, auto: true);
    }
    m.plan = plan;
    m.troncon = prochain.etapes;
    m.reservees
      ..clear()
      ..addAll(plan.aiguillages.keys);
    m.file = [
      for (final e in plan.aiguillages.entries)
        if (s.etatRail(e.key) != e.value) (e.key, e.value)
    ];
    m.pause = 0;
    m.sensProchain = prochain.sens; // l'étape atteinte ne change qu'à l'arrivée
    final e = m.it.etapes[prochain.etapes.last];
    p.cibles[m.train] = e.gare;
    final v = e.vitesse ?? m.it.vitesse;
    if (v != null) {
      p.vitessesMission[m.train] = v;
    } else {
      p.vitessesMission.remove(m.train);
    }
    final a = e.attente ?? m.it.attente;
    if (a != null) {
      p.attentesMission[m.train] = a;
    } else {
      p.attentesMission.remove(m.train);
    }
    m.etat = EtatMission.aiguillages;
    m.message = 'Vers $nomGare';
    s.rafraichir();
  }

  /// Règle un aiguillage à la fois ; le train part quand tout est en place.
  void _regler(Mission m, double dt, PiloteAuto p) {
    m.pause -= dt;
    if (m.pause > 0) return;
    if (m.file.isEmpty) {
      p.retenus.remove(m.train);
      p.bloques.remove(m.train);
      m.etat = EtatMission.roule;
      m.depuisPlan = 0;
      return;
    }
    final (rail, etat) = m.file.first;
    if (s.etatRail(rail) == etat) {
      m.file.removeAt(0);
      return;
    }
    // Jamais sous un train.
    if (_railsSousTrains().contains(rail)) {
      m.message = 'Attente : aiguillage $rail occupé';
      return;
    }
    final r = s.c.rail(rail);
    final plaque = r != null && s.c.def(r.defId).selonEtat;
    String? refus;
    if (plaque) {
      refus = s.plaqueRefusee(rail);
      if (refus == null) s.commanderPlaque(rail, etat);
    } else {
      refus = s.commanderAiguillageManuel(rail, etat);
    }
    if (refus != null) {
      _terminer(m, EtatMission.erreur, refus);
      return;
    }
    m.file.removeAt(0);
    m.pause = plaque ? kPausePlaque : kPauseAiguillage;
  }

  /// Pendant le trajet : points de passage franchis, chemin libre ?
  void _suivre(Mission m, TrainSimple t, PiloteAuto p, double dt) {
    final q = s.c.suivi.marche(t, _v, s.alimSection);
    if (q == null) return;
    // Points de passage franchis.
    while (m.troncon.length > 1 && _prochede(q, _gare(m.it.etapes[m.troncon.first].gare)!.pos, 120)) {
      m.troncon.removeAt(0);
    }
    m.depuisPlan += dt;
    if (m.depuisPlan < 2.0) return;
    m.depuisPlan = 0;
    final cibles = [for (final i in m.troncon) _gare(m.it.etapes[i].gare)!.pos];
    final fixes = <String, int>{
      ..._imposes(m, enMarche: true),
      // Sans re-routage, les aiguillages déjà réglés pour ce trajet ne bougent plus.
      if (!m.it.reroutage) for (final r in m.reservees) r: s.etatRail(r),
    };
    final plan = Planificateur(_v).chercherVia(q, cibles,
        bloquees: _bloquees(m), imposes: fixes, actuels: _actuels(), choix: m.it.chemin, demiTourPermis: false);
    final nomGare = _gare(m.it.etapes[m.troncon.last].gare)!.nom;
    if (plan == null) {
      p.bloques.add(m.train);
      m.message = 'Chemin vers $nomGare occupé : j\'attends…';
      s.rafraichir();
      return;
    }
    if (p.bloques.remove(m.train)) {
      m.message = 'Vers $nomGare';
      s.rafraichir();
    }
    // Nouveau chemin : on règle ce qui change (loin devant le train seulement).
    final aChanger = [
      for (final e in plan.aiguillages.entries)
        if (s.etatRail(e.key) != e.value) (e.key, e.value)
    ];
    m.plan = plan;
    m.reservees
      ..clear()
      ..addAll(plan.aiguillages.keys);
    if (aChanger.isNotEmpty) {
      m.file = aChanger;
      m.pause = 0;
      p.bloques.add(m.train); // le train attend que les aiguillages soient réglés
      p.retenus.remove(m.train);
      m.etat = EtatMission.aiguillages;
      m.message = 'Nouveau chemin vers $nomGare';
      s.rafraichir();
    }
  }

  /// Le train vient de s'arrêter à [gare] (événement du pilote).
  void arrivee(String train, String? gare) {
    final m = pourTrain(train);
    if (m == null || m.etat == EtatMission.attendDepart) return;
    final dest = m.troncon.isEmpty ? null : m.troncon.last;
    if (dest == null || m.it.etapes[dest].gare != gare) return;
    m.sens = m.sensProchain;
    m.idx = dest;
    m.reservees.clear();
    m.plan = null;
    m.troncon = [];
    final p = s.pilote!;
    final suite = _prochainTroncon(m);
    final nom = _gare(gare ?? '')?.nom ?? '';
    if (suite == null) {
      _terminer(m, EtatMission.finie, 'Terminé à $nom', couper: false);
      return;
    }
    p.bloques.remove(train);
    p.retenus.add(train);
    m.etat = EtatMission.enGare;
    m.message = 'En gare : $nom';
    s.rafraichir();
  }

  // ------------------------------------------------------------ voie libre ?
  TrainSimple? _train(Mission m) => s.c.layout.trains.where((x) => x.id == m.train).firstOrNull;

  Gare? _gare(String id) => s.c.layout.automatismes.gares.where((g) => g.id == id).firstOrNull;

  /// Le train en [q] est à moins de [mm] de [e] (devant ou derrière).
  bool _prochede(PointVoie q, Emplacement e, double mm) {
    for (final c in _v.ciblesDe(e)) {
      if (c.$1 == q.rail && c.$2 == q.chemin && (c.$3 - q.t).abs() <= mm) return true;
    }
    final d = _v.distanceVers(q, e, s._etatVoie, max: mm) ?? _v.distanceVers(q.demiTour, e, s._etatVoie, max: mm);
    return d != null && d <= mm;
  }

  Map<String, int> _actuels() => {
        for (final r in s.c.layout.rails)
          if (s.c.def(r.defId).etats.length > 1) r.id: s.etatRail(r.id)
      };

  /// Sections à éviter : autres trains (et la section devant ceux qui roulent ou
  /// sont conduits à la main), trajets réservés par d'autres missions, sections à éviter.
  Set<String> _bloquees(Mission m) {
    final res = <String>{...m.it.eviter};
    for (final u in s.c.layout.trains) {
      if (u.id == m.train || u.position == null) continue;
      final q = s.c.suivi.marche(u, _v, s.alimSection);
      if (q == null) continue;
      final sid = _v.section(q);
      if (sid == null) continue;
      res.add(sid);
      final roule = s.section(sid).pct > 0 ||
          s.pilote?.etats[u.id]?.phase == PhaseAuto.manuel ||
          s.pilotage.estPilote(u.id);
      if (roule) {
        final devant = _v.section(_v.avancer(q, 250, s._etatVoie));
        if (devant != null) res.add(devant);
      }
    }
    for (final o in actives) {
      if (o != m && o.plan != null) res.addAll(o.plan!.sections);
    }
    return res;
  }

  /// Aiguillages qui ne doivent pas changer : réservés par d'autres missions,
  /// sous un train ou juste devant lui.
  Map<String, int> _imposes(Mission m, {required bool enMarche}) {
    final res = <String, int>{};
    for (final o in actives) {
      if (o == m) continue;
      for (final r in o.reservees) {
        res[r] = s.etatRail(r);
      }
    }
    // Le train de la mission, à l'arrêt, ne risque rien : seuls les autres sont protégés devant eux.
    for (final r in _railsSousTrains(devant: kDistanceAiguillage, sauf: enMarche ? null : m.train)) {
      res[r] = s.etatRail(r);
    }
    return res;
  }

  /// Rails recouverts par un train (et, avec [devant], ceux qu'il va atteindre).
  Set<String> _railsSousTrains({double devant = 0, String? sauf}) {
    final res = <String>{};
    for (final u in s.c.layout.trains) {
      if (u.position == null) continue;
      final q = s.c.suivi.marche(u, _v, s.alimSection);
      if (q == null) continue;
      res.addAll(_v.railsOccupes(q, math.max(u.longueurMm, 1), s._etatVoie));
      if (devant > 0 && u.id != sauf) {
        var cumul = 0.0;
        for (final x in _v.troncons(q, s._etatVoie)) {
          res.add(x.rail);
          cumul += x.longueur;
          if (cumul >= devant) break;
        }
      }
    }
    return res;
  }

  // ------------------------------------------------------------ promenade au hasard
  final Map<String, double> _chrono = {};
  final Map<String, String> _decide = {};
  final math.Random _rnd = math.Random();

  /// Mode auto libre : à l'approche d'un aiguillage pris par le talon, choisit
  /// la branche au hasard parmi celles qui sont libres.
  void promenade(TrainSimple t, PointVoie q, double dt) {
    final p = s.pilote;
    if (p == null || !p.r.hasard) return;
    final c = (_chrono[t.id] ?? 0) + dt;
    if (c < 0.5) {
      _chrono[t.id] = c;
      return;
    }
    _chrono[t.id] = 0;
    if (_decide[t.id] == q.rail) _decide.remove(t.id);
    var cumul = 0.0;
    var premier = true;
    for (final x in _v.troncons(q, s._etatVoie)) {
      if (!premier && cumul >= 200 && cumul <= 700 && _decide[t.id] != x.rail) {
        final r = s.c.rail(x.rail);
        if (r != null) _choisirBranche(t, r, x);
      }
      premier = false;
      cumul += x.longueur;
      if (cumul > 700) break;
    }
  }

  void _choisirBranche(TrainSimple t, RailInstance r, Troncon x) {
    final d = s.c.def(r.defId);
    if (d.etats.length < 2 || d.selonEtat) return;
    final ch = d.chemins[x.chemin];
    final entree = x.sens > 0 ? ch.de : ch.vers;
    final candidats = [
      for (var pi = 0; pi < d.chemins.length; pi++)
        if (d.chemins[pi].de == entree || d.chemins[pi].vers == entree) pi
    ];
    if (candidats.length < 2) return; // pris par la pointe : on passe
    _decide[t.id] = r.id;
    if (_railsSousTrains().contains(r.id)) return;
    for (final m in actives) {
      if (m.reservees.contains(r.id)) return;
    }
    final occupees = <String>{};
    for (final u in s.c.layout.trains) {
      if (u.id == t.id || u.position == null) continue;
      final sid = s._sectionDe(u);
      if (sid != null) occupees.add(sid);
      if (s.pilotage.estPilote(u.id)) {
        // Train conduit à la main : la section devant lui compte aussi.
        final qu = s.c.suivi.marche(u, _v, s.alimSection);
        final devant = qu == null ? null : s.pilotage.sectionDevant(qu);
        if (devant != null) occupees.add(devant);
      }
    }
    final libres = <int>[];
    for (var st = 0; st < d.etats.length; st++) {
      final pi = candidats.where(d.etats[st].contains).firstOrNull;
      if (pi == null) continue;
      final g = d.chemins[pi].geom;
      final secs = _v.sectionsDe(r.id, pi, 0, g.length);
      if (secs.any(occupees.contains)) continue;
      libres.add(st);
    }
    if (libres.isEmpty) return;
    final choix = libres[_rnd.nextInt(libres.length)];
    if (choix != s.etatRail(r.id)) s.commanderAiguillageManuel(r.id, choix);
  }
}
