// V6.8 : arrêt doux dans les voies de garage. La limite s'applique à la sortie
// envoyée à la carte : elle vaut pour le manuel, le mode auto, les itinéraires
// et les programmes.
part of 'sim_session.dart';

extension GaragesSession on SimSession {
  /// La section est-elle traitée comme voie de garage ?
  bool voieDeGarage(String section) => estVoieDeGarage(c.layout, c.topo, section);

  /// Coche ou décoche « voie de garage » (revenir à la détection efface le choix).
  void reglerVoieDeGarage(String section, bool garage) {
    c.noter(() {
      final g = c.layout.automatismes.garages;
      if (garage == garageDetecte(c.topo, section)) {
        g.remove(section);
      } else {
        g[section] = garage;
      }
    });
    _majGarages();
    rafraichir();
  }

  /// Arrêt en cours ou terminé dans la section (null : rien).
  ArretGarage? arretGarage(String section) => _arretsGarage[section];

  bool garageArrete(String section) => _arretsGarage[section]?.termine(horloge()) ?? false;

  /// Puissance réellement envoyée à la section.
  double _sortie(String id, double pct) {
    if (retenue(id)) return 0;
    final a = _arretsGarage[id];
    return a == null ? pct : math.min(pct, a.plafond(horloge()));
  }

  /// Distance (mm) jusqu'au fond de la voie sans quitter [section] ; null si
  /// l'on va vers la sortie.
  double? _distanceFond(PointVoie q, String section) {
    var total = 0.0;
    for (final x in c.planVoie.troncons(q, _etatVoie)) {
      final n = math.max(1, (x.longueur / 20).ceil());
      for (var i = 1; i <= n; i++) {
        // Un peu avant le point : sur une coupure, on reste du côté d'où l'on vient.
        final t = x.de + x.sens * math.max(0, x.longueur * i / n - 0.6);
        if (c.planVoie.section(PointVoie(x.rail, x.chemin, t, x.sens)) != section) return null;
      }
      total += x.longueur;
      if (total > 2 * kGarageMaxMm) return null; // boucle : pas de fond
    }
    return total;
  }

  /// Déclenche, poursuit et lève les arrêts (appelé à chaque avance des trains).
  void _majGarages() {
    if (_enGarage) return;
    _enGarage = true;
    try {
      _pasGarages();
    } finally {
      _enGarage = false;
    }
  }

  void _pasGarages() {
    final presents = <String>{};
    for (final t in c.suivi.actifs(c.layout)) {
      final q = c.suivi.marche(t, c.planVoie, alimSection);
      if (q == null) continue;
      final sid = c.planVoie.section(q);
      if (sid == null || !voieDeGarage(sid)) continue;
      var distance = _distanceFond(q, sid);
      if (distance == null) continue; // il ressort
      presents.add(sid);
      if (_arretsGarage[sid]?.train == t.id) continue;
      final pct = section(sid).pct;
      if (pct <= 0) continue;
      // En marche arrière, la queue du convoi arrive au fond avant la loco.
      final nez = SuiviTrains.nez(t);
      if (nez != null && nez.sens != q.sens) distance = math.max(0, distance - t.longueurMm);
      final mini = c.layout.tensionDemarrageV > 0 ? 1.0 : math.min(pct, kPlancherRalentissement);
      final vitesse = c.suivi.etats[t.id]?.vitesse ?? 0;
      _arretsGarage[sid] = ArretGarage(t.id, horloge(), pct, math.min(mini, pct), dureeArretGarage(vitesse, distance));
      _horlogeGarage ??= Timer.periodic(const Duration(milliseconds: 100), (_) => avancerTrains());
    }
    // Train sorti, sens inversé, retiré : la limite est levée.
    for (final sid in _arretsGarage.keys.toList()) {
      if (presents.contains(sid)) continue;
      _arretsGarage.remove(sid);
      _garagesFinis.remove(sid);
      if ((moteur?.sections ?? _sections).containsKey(sid)) _envoyerSection(sid);
      rafraichir();
    }
    // Descente en cours, puis consigne remise à zéro une fois le train arrêté.
    for (final e in _arretsGarage.entries) {
      final sid = e.key, a = e.value;
      final envoi = _sortie(sid, section(sid).pct).round();
      if (envoi != _garagesEnvoyes[sid]) {
        _envoyerSection(sid);
        rafraichir();
      }
      if (!a.termine(horloge()) || !_garagesFinis.add(sid)) continue;
      // Manuel : le curseur revient à zéro. Le mode auto et les programmes
      // gardent leur consigne, la limite les retient.
      if (moteur == null && pilote == null) {
        _consignes.remove(sid);
        _sensVoulu.remove(sid);
        _rampe.remove(sid);
        pilotage.consignes[a.train]?.pct = 0;
        section(sid).pct = 0;
        _vuSec[sid] = '0/${section(sid).avant}';
        _envoyerSection(sid);
      }
      rafraichir();
    }
    if (_arretsGarage.keys.every(_garagesFinis.contains)) {
      _horlogeGarage?.cancel();
      _horlogeGarage = null;
    }
  }
}
