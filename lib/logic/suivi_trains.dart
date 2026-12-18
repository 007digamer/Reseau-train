// V5 : suivi des trains. Entre deux ILS la position est estimée avec les
// vitesses apprises ; chaque ILS recale le train et mesure le tronçon parcouru.
// Règle du réseau : un seul train par canton.
import '../model/layout.dart';
import '../model/trains.dart';
import 'calibrage.dart';
import 'parcours.dart';

/// Alimentation d'une section : puissance réellement envoyée et sens.
class Alim {
  final double pct;
  final bool avant;
  const Alim(this.pct, this.avant);
}

typedef AlimDe = Alim Function(String? section);

/// État d'exécution d'un train (non enregistré).
class EtatSuivi {
  String? ils; // dernier ILS franchi
  double t = 0; // instant (s, horloge de l'application)
  int? ms; // instant (ms, horloge de la carte)
  double parcouru = 0; // mm affichés depuis le dernier ILS
  double avance = 0; // mm estimés depuis le dernier ILS (non bornés)
  double sommePct = 0, duree = 0; // puissance moyenne sur le tronçon
  bool mesurable = false; // ni arrêt ni inversion depuis le dernier ILS
  bool sensConnu = true;
  bool incertain = false; // ILS attendu jamais déclenché
  bool? avant; // dernier sens d'alimentation vu
  double vitesse = 0; // mm/s estimés
  String? attendu; // prochain ILS
}

class SuiviTrains {
  final Map<String, EtatSuivi> etats = {};

  /// Trains détectés par un ILS sans qu'on sache lesquels (non enregistrés).
  final List<TrainSimple> inconnus = [];

  /// V5.4 : faux en simulation pure : rien n'est ajouté aux carnets.
  bool reel = true;
  int _n = 0;

  /// V5.8 : ILS sautés par le train reconnu lors du dernier [passage] (capteur
  /// qui a raté le train) ; vide sinon.
  List<String> dernierManques = const [];

  /// V5.8 : le dernier [passage] a créé un train inconnu (personne n'était attendu).
  bool dernierInattendu = false;

  static bool estInconnu(TrainSimple t) => t.id.startsWith('?');

  /// Trains présents sur le plan.
  List<TrainSimple> actifs(Layout l) => [for (final t in l.trains) if (t.position != null) t, ...inconnus];

  EtatSuivi etat(TrainSimple t) => etats.putIfAbsent(t.id, EtatSuivi.new);

  /// Point de l'aimant, orienté dans le sens de marche actuel.
  PointVoie? marche(TrainSimple t, PlanVoie v, AlimDe alim) {
    final p = t.position;
    if (p == null) return null;
    final brut = PointVoie(p.rail, p.chemin, p.t, p.sens);
    return alim(v.section(brut)).avant == t.avantRef ? brut : brut.demiTour;
  }

  /// Point de l'aimant, orienté vers l'avant de la loco (affichage).
  static PointVoie? nez(TrainSimple t) {
    final p = t.position;
    return p == null ? null : PointVoie(p.rail, p.chemin, p.t, t.recule ? -p.sens : p.sens);
  }

  void _poser(TrainSimple t, PointVoie p, Alim a) {
    t.position = PositionTrain(p.rail, p.chemin, p.t, sens: p.sens);
    t.avantRef = a.avant;
  }

  /// Pose à la main [t] au point [p] (orienté dans le sens de marche). Un train
  /// inconnu du même canton est le même : ses mesures sont reprises.
  void placer(Layout l, PlanVoie v, TrainSimple t, PointVoie p, AlimDe alim, {bool recule = false}) {
    final section = v.section(p);
    final a = alim(section);
    for (final u in List.of(inconnus)) {
      final q = marche(u, v, alim);
      if (section != null && q != null && v.section(q) == section) _fusionner(u, t);
    }
    t.recule = recule;
    _poser(t, p, a);
    etats[t.id] = EtatSuivi()..avant = a.avant;
  }

  void retirer(Layout l, String id) {
    for (final t in l.trains) {
      if (t.id == id) t.position = null;
    }
    inconnus.removeWhere((t) => t.id == id);
    etats.remove(id);
  }

  /// Le train inconnu [inconnu] est en fait [connu].
  void identifier(Layout l, String inconnu, TrainSimple connu) {
    final u = inconnus.where((t) => t.id == inconnu).firstOrNull;
    if (u == null || u.ecartement != connu.ecartement) return;
    connu.position = u.position;
    connu.avantRef = u.avantRef;
    final e = etats[u.id];
    _fusionner(u, connu);
    if (e != null) etats[connu.id] = e;
  }

  void _fusionner(TrainSimple inconnu, TrainSimple connu) {
    for (final e in inconnu.mesures.entries) {
      final m = connu.mesures.putIfAbsent(e.key, () => {});
      for (final x in e.value.entries) {
        m[x.key] = m[x.key] == null ? x.value : (m[x.key]! + x.value) / 2;
      }
    }
    connu.distanceMm += inconnu.distanceMm;
    connu.tempsS += inconnu.tempsS;
    inconnus.remove(inconnu);
    etats.remove(inconnu.id);
  }

  /// La carte a redémarré (ou la simulation a été quittée) : les intervalles en
  /// cours ne sont plus mesurables.
  void suspendre() {
    for (final e in etats.values) {
      e.mesurable = false;
      e.ms = null;
    }
  }

  /// Fait avancer les trains de [dt] secondes ; vrai si l'affichage change.
  bool avancer(Layout l, PlanVoie v, double dt, EtatDe etatRail, AlimDe alim) {
    var change = false;
    for (final t in actifs(l)) {
      var p = marche(t, v, alim);
      if (p == null) continue;
      final e = etat(t);
      final section = v.section(p);
      final a = alim(section);
      if (e.avant != null && e.avant != a.avant) {
        // Inversion : on repart dans l'autre sens, intervalle non mesurable.
        e.mesurable = false;
        e.parcouru = e.avance = 0;
        e.incertain = false;
        change = true;
      }
      e.avant = a.avant;
      if (a.pct <= 0) {
        if (e.vitesse != 0) change = true;
        e.mesurable = false;
        e.vitesse = 0;
        continue;
      }
      if (dt <= 0) continue;
      e.sommePct += a.pct * dt;
      e.duree += dt;
      if (reel) t.tempsS += dt;
      if (!e.sensConnu) continue;
      final suivant = v.prochains(p, etatRail).firstOrNull;
      e.attendu = suivant?.ils;
      final troncon = e.ils != null && suivant != null ? cleTroncon(e.ils!, suivant.ils) : null;
      final vit = vitesseEstimee(t, troncon, a.pct) ?? 0;
      e.vitesse = vit;
      if (vit <= 0) continue;
      e.avance += vit * dt;
      // Jamais au-delà du prochain ILS tant qu'il ne s'est pas déclenché.
      var d = vit * dt;
      if (suivant != null && d > suivant.distance - 2) {
        d = suivant.distance > 2 ? suivant.distance - 2 : 0;
        // Bien au-delà de l'ILS attendu : il a sans doute été manqué.
        final troncon = e.parcouru + suivant.distance;
        if (e.avance - troncon > troncon * 0.6 + 200) e.incertain = true;
      }
      if (d <= 0) continue;
      final q = v.avancer(p, d, etatRail);
      e.parcouru += d;
      if (reel) t.distanceMm += d;
      var a2 = a;
      final s2 = v.section(q);
      if (s2 != section) {
        a2 = alim(s2);
        e.avant = a2.avant;
      }
      _poser(t, q, a2);
      change = true;
    }
    return change;
  }

  /// L'ILS [ils] vient de se déclencher à l'instant [t] (s) / [ms] (carte).
  /// Retourne l'identifiant du train concerné.
  String? passage(String ils, double t, int? ms,
      {required Layout l, required PlanVoie v, required EtatDe etatRail, required AlimDe alim}) {
    dernierManques = const [];
    dernierInattendu = false;
    final cible = v.pointIls(ils);
    if (cible == null) return null;
    final sectionIls = v.section(cible);

    // Choix du train : rang le plus petit, puis distance la plus courte.
    // 0 attendu et alimenté · 1 sens encore inconnu · 2 seul train du canton ·
    // 3 un ILS a été manqué · 4 il revient en arrière · 5 attendu, à l'arrêt.
    TrainSimple? train;
    Rencontre? chemin;
    var enArriere = false;
    var rang = 99;
    var ecart = double.infinity;

    for (final x in actifs(l)) {
      final p = marche(x, v, alim);
      if (p == null) continue;
      final e = etat(x);
      final a = alim(v.section(p));
      // Rebond : le même ILS vient de le recaler et n'est pas devant lui.
      if (e.ils == ils && e.parcouru < 40 && v.prochains(p, etatRail).firstOrNull?.ils != ils) return x.id;
      var rx = 99;
      Rencontre? cx;
      var arriere = false;
      void voir(int r, Rencontre c, {bool inverse = false}) {
        if (r > rx || (r == rx && c.distance >= cx!.distance)) return;
        rx = r;
        cx = c;
        arriere = inverse;
      }

      for (final depart in e.sensConnu ? [p] : [p, p.demiTour]) {
        final devant = v.prochains(depart, etatRail, nombre: 3);
        final i = devant.indexWhere((r) => r.ils == ils);
        if (i == 0) {
          voir(!e.sensConnu ? 1 : (a.pct > 0 ? 0 : 5), devant[i]);
        } else if (i > 0 && e.sensConnu && a.pct > 0) {
          voir(3, devant[i]);
        }
      }
      if (e.sensConnu) {
        final r = v.prochains(p.demiTour, etatRail).firstOrNull;
        if (r != null && r.ils == ils) voir(4, r, inverse: true);
      }
      if (sectionIls != null && v.section(p) == sectionIls && rx > 2) rx = 2;
      if (rx == 99) continue;
      final d = cx?.distance ?? double.maxFinite;
      if (rx > rang || (rx == rang && d >= ecart)) continue;
      rang = rx;
      ecart = d;
      train = x;
      chemin = cx;
      enArriere = arriere;
    }

    final x = train;
    // ILS sautés : le train roulait dans le bon sens et l'ILS touché est plus loin que le prochain.
    if (x != null && !enArriere && etat(x).sensConnu) {
      final p = marche(x, v, alim);
      final d = p == null ? const <Rencontre>[] : v.prochains(p, etatRail, nombre: 3);
      final i = d.indexWhere((r) => r.ils == ils);
      if (i > 0) dernierManques = [for (final r in d.take(i)) r.ils];
    }
    if (x == null) {
      dernierInattendu = true;
      // Personne n'était attendu : train inconnu, à calibrer depuis le début.
      final u = TrainSimple('?${++_n}', nom: 'Inconnu $_n', couleur: 0xFF757575)
        ..ecartement = v.ecartement(cible.rail);
      final a = alim(sectionIls);
      _poser(u, cible, a);
      inconnus.add(u);
      etats[u.id] = EtatSuivi()
        ..ils = ils
        ..t = t
        ..ms = ms
        ..avant = a.avant
        ..mesurable = true
        ..sensConnu = false;
      return u.id;
    }

    final e = etat(x);
    final r = chemin;
    // Reste du trajet jusqu'à l'ILS (l'estimation n'y était pas encore).
    if (reel && r != null && !enArriere) x.distanceMm += r.distance;
    if (r != null && !enArriere && e.mesurable && e.ils != null && e.ils != ils) {
      final dt = ms != null && e.ms != null ? ((ms - e.ms!) & 0xFFFFFFFF) / 1000 : t - e.t;
      final pct = e.duree > 0 ? e.sommePct / e.duree : alim(sectionIls).pct;
      final vit = dt > 0.05 ? (e.parcouru + r.distance) / dt : 0.0;
      if (pct > 0 && vit >= 5 && vit <= 5000) {
        apprendre(x, cleTroncon(e.ils!, ils), pct, vit);
        x.vitesseMmS = vit;
      }
    }
    final arrivee = r?.point ?? cible;
    final a = alim(v.section(arrivee));
    _poser(x, arrivee, a);
    e
      ..ils = ils
      ..t = t
      ..ms = ms
      ..parcouru = 0
      ..avance = 0
      ..sommePct = 0
      ..duree = 0
      ..mesurable = true
      ..incertain = false
      ..sensConnu = r != null
      ..avant = a.avant;
    return x.id;
  }
}
