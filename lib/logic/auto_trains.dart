// V5.2 : mode automatique. Chaque train « auto » roule, freine à l'approche de
// sa gare (détecteur de la gare, sinon position estimée), attend, puis repart
// à la vitesse précédente. La traction se règle par section : un seul train par
// section pour des arrêts indépendants.
import 'dart:math' as math;

import '../model/horaires.dart';

enum PhaseAuto { roule, freine, attente, manuel }

class EtatAuto {
  PhaseAuto phase = PhaseAuto.roule;
  double pct = 0; // puissance demandée (progressive)
  double croisiere = 40;
  String? gare; // gare visée ou occupée
  String? ignore; // gare que le train vient de quitter
  double depuisDepart = 0; // s
  double delaiFrein = 0; // s avant de freiner
  double resteAttente = 0; // s
  double? departHeure; // minute du réseau du départ prévu

  /// V5.9 : tirage (arrêt ou non) par gare pour la promenade au hasard.
  final Map<String, bool> tirages = {};
}

/// Une gare devant le train : distance (mm) ou null si elle n'est pas sur la route.
typedef DistanceGare = double? Function(String gare);

class GareVue {
  final String id;
  final bool avecDetecteur;
  const GareVue(this.id, {required this.avecDetecteur});
}

class PiloteAuto {
  PiloteAuto(this.r, {math.Random? hasard}) : _rnd = hasard ?? math.Random();
  ReglagesAuto r;
  final math.Random _rnd;
  final Map<String, EtatAuto> etats = {};

  // V5.9 : trains en mission (itinéraire de gare à gare) ----------------------
  /// Train -> gare où il doit s'arrêter ; il ignore toutes les autres gares.
  final Map<String, String> cibles = {};

  /// Train -> vitesse de croisière (%) et attente en gare (s) imposées par la mission.
  final Map<String, double> vitessesMission = {}, attentesMission = {};

  /// Trains qui attendent que la mission ait réglé les aiguillages de leur trajet.
  final Set<String> retenus = {};

  /// Trains qui doivent s'arrêter en route : le chemin prévu est occupé.
  final Set<String> bloques = {};

  /// Seuls les trains en mission sont pilotés (mode lancé par un itinéraire).
  bool solo = false;

  bool enMission(String train) => cibles.containsKey(train) || retenus.contains(train);

  /// Reprend la promenade libre pour ce train (fin de mission).
  void liberer(String train) {
    cibles.remove(train);
    vitessesMission.remove(train);
    attentesMission.remove(train);
    retenus.remove(train);
    bloques.remove(train);
    etats.remove(train);
  }

  /// Temps réel écoulé depuis le démarrage (s), pour l'horloge du réseau.
  double ecoule = 0;

  /// Minute courante du réseau (non ramenée à 24 h).
  double get minute => r.heureDebut + ecoule * r.facteur / 60;

  EtatAuto etat(String train, {double? puissanceActuelle}) => etats.putIfAbsent(train, () {
        final a = puissanceActuelle ?? 0;
        return EtatAuto()
          ..pct = a
          ..croisiere = r.train(train).vitesse ?? (a > 0 ? a : r.vitesse);
      });

  bool sArrete(String train, String gare) {
    // En mission : on ne s'arrête qu'à la gare visée.
    if (cibles.containsKey(train)) return cibles[train] == gare;
    if (!r.gare(gare).arret || r.train(train).sauter.contains(gare)) return false;
    if (!r.hasard) return true;
    final e = etats[train];
    if (e == null) return true;
    return e.tirages.putIfAbsent(gare, () => _rnd.nextDouble() * 100 < r.probArret);
  }

  /// Le détecteur de [gare] vient d'être franchi par [train].
  bool arriveDetecteur(String train, String gare) {
    final e = etats[train];
    if (e == null || e.phase != PhaseAuto.roule || e.ignore == gare || !sArrete(train, gare)) return false;
    e
      ..phase = PhaseAuto.freine
      ..gare = gare
      ..delaiFrein = r.gare(gare).delaiFrein;
    return true;
  }

  /// Prochaine minute de départ à partir de [min] pour ce train à cette gare.
  double prochainDepart(String train, String gare, double min) {
    final g = r.gare(gare);
    final candidats = <double>[];
    final jour = (min / 1440).floor() * 1440.0;
    for (final d in g.departs) {
      if (d.train != null && d.train != train) continue;
      var t = jour + d.minute;
      if (t < min) t += 1440;
      candidats.add(t);
    }
    if (g.cadence > 0) {
      var t = g.decalage + ((min - g.decalage) / g.cadence).ceil() * g.cadence.toDouble();
      if (t < min) t += g.cadence;
      candidats.add(t);
    }
    return candidats.isEmpty ? min : candidats.reduce(math.min);
  }

  void _entrerEnGare(String train, EtatAuto e) {
    final g = r.gare(e.gare!), t = r.train(train);
    final mission = attentesMission[train];
    final base = mission ?? t.attente ?? g.attente ?? r.attente;
    final alea = mission != null ? 0.0 : g.alea ?? r.alea;
    e
      ..phase = PhaseAuto.attente
      ..pct = 0
      ..resteAttente = base + (alea > 0 ? _rnd.nextDouble() * alea : 0);
    e.departHeure = r.horloge && (g.departs.isNotEmpty || g.cadence > 0)
        ? prochainDepart(train, e.gare!, minute + e.resteAttente * r.facteur / 60)
        : null;
  }

  /// Secondes réelles avant le départ.
  double secondesRestantes(String train) {
    final e = etats[train];
    if (e == null || e.phase != PhaseAuto.attente) return 0;
    final h = e.departHeure;
    return h == null ? math.max(0, e.resteAttente) : math.max(0, (h - minute) * 60 / r.facteur);
  }

  /// Avance le train de [dt] secondes. [vitesse] : mm/s estimés (0 inconnus).
  /// Retourne l'événement : « arrivee », « depart » ou null.
  String? avancer(String train, double dt,
      {required Iterable<GareVue> gares, required DistanceGare distance, double vitesse = 0}) {
    final e = etat(train);
    final t = r.train(train);
    final accel = math.max(1.0, t.accel ?? r.accel), frein = math.max(1.0, t.frein ?? r.frein);
    switch (e.phase) {
      case PhaseAuto.manuel:
        return null;
      case PhaseAuto.roule:
        e.depuisDepart += dt;
        e.croisiere = vitessesMission[train] ?? t.vitesse ?? e.croisiere;
        if (bloques.contains(train)) {
          // Chemin occupé : on freine et on attend qu'il se libère.
          e.pct = math.max(0, e.pct - frein * dt);
          return null;
        }
        e.pct = e.pct < e.croisiere ? math.min(e.croisiere, e.pct + accel * dt) : e.croisiere;
        for (final g in gares) {
          final d = distance(g.id);
          if (d == null) e.tirages.remove(g.id); // la gare n'est plus devant : nouveau tirage au prochain passage
          // Réarmement de la gare quittée.
          if (e.ignore == g.id) {
            final loin = g.avecDetecteur ? e.depuisDepart > 8 : (d == null || d > 400) && e.depuisDepart > 3;
            if (loin) e.ignore = null;
            continue;
          }
          if (g.avecDetecteur || d == null || vitesse <= 0 || !sArrete(train, g.id)) continue;
          final freinage = vitesse * (e.pct / frein) / 2;
          if (d <= freinage + r.gare(g.id).marge) {
            e
              ..phase = PhaseAuto.freine
              ..gare = g.id
              ..delaiFrein = 0;
            break;
          }
        }
        return null;
      case PhaseAuto.freine:
        if (e.delaiFrein > 0) {
          e.delaiFrein -= dt;
          return null;
        }
        e.pct = math.max(0, e.pct - frein * dt);
        if (e.pct > 0) return null;
        _entrerEnGare(train, e);
        return 'arrivee';
      case PhaseAuto.attente:
        e.resteAttente -= dt;
        if (retenus.contains(train)) return null; // la mission règle encore les aiguillages
        final h = e.departHeure;
        if (h != null ? minute < h : e.resteAttente > 0) return null;
        e
          ..phase = PhaseAuto.roule
          ..ignore = e.gare
          ..gare = null
          ..departHeure = null
          ..depuisDepart = 0;
        return 'depart';
    }
  }

  /// Une commande manuelle reprend la main sur ce train.
  void reprendreEnMain(String train) => etats[train]?.phase = PhaseAuto.manuel;

  void rendre(String train, double puissance) {
    etats.remove(train);
    etat(train, puissanceActuelle: puissance);
  }
}

/// Puissance envoyée à la carte : par pas de 5 % pour limiter les échanges.
double palier(double pct) => (pct / 5).round() * 5.0;
