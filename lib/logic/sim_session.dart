// Session de simulation partagée par les vues (plan, 3D, câblage, blocs) :
// moteur de programme, commandes manuelles (aiguillages, traction, lampes,
// relais, plaques), recopie vers la carte réelle et suivi des trains.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../model/automatismes.dart';
import '../model/programme.dart';
import '../model/trains.dart';
import '../services/liaison.dart';
import '../services/sons.dart';
import '../view3d/projection.dart';
import 'auto_trains.dart';
import 'parcours.dart';
import 'presence_tag.dart';
import 'pistes_son.dart';
import 'protocole.dart';
import 'reseau_electrique.dart';
import 'signalisation.dart';
import 'sim_engine.dart';
import 'suivi_trains.dart';

class SimSession extends ChangeNotifier {
  SimSession(this.c, {Liaison? liaison, DateTime Function()? horloge, Sonneur? sonneur})
      : sonneur = sonneur ?? SonneurAppareil(),
        liaison = liaison ?? Liaison.instance,
        horloge = horloge ?? DateTime.now {
    this.liaison.addListener(_surLiaison);
    _abo = this.liaison.messages.listen(_surMessage);
    _etaitPrete = this.liaison.prete;
    c.addListener(_majAutomatismes);
    // Sans notification : la session est créée pendant la construction de l'écran.
    _majAutomatismes(notifier: false);
    // Carte déjà connectée : redemander l'état des détecteurs et des feux.
    if (_etaitPrete) {
      final m = materielDe(c);
      if (m.detecteurs.isNotEmpty) this.liaison.envoyer('ETATS');
      _renvoyerFeux();
    }
    _majHorlogeTrains();
  }

  final DateTime Function() horloge;
  final Sonneur sonneur;

  // ------------------------------------------------------------ mode auto
  PiloteAuto? pilote;
  Timer? _horlogeAuto;
  DateTime? _dernierAuto;

  bool get modeAuto => pilote != null;
  ReglagesSons get sons => c.layout.automatismes.sons;

  /// Démarre le mode auto ; message si c'est impossible.
  String? demarrerAuto() {
    if (actif) return 'Arrête d\'abord le programme par blocs.';
    avancerTrains();
    final trains = [for (final t in c.layout.trains) if (t.position != null) t];
    if (trains.isEmpty) return 'Aucun train placé sur le plan.';
    pilote = PiloteAuto(c.layout.automatismes.auto);
    for (final t in trains) {
      pilote!.etat(t.id, puissanceActuelle: section(_sectionDe(t) ?? '').pct);
    }
    _dernierAuto = horloge();
    _horlogeAuto = Timer.periodic(const Duration(milliseconds: 100), (_) => ticAuto());
    notifyListeners();
    return null;
  }

  /// [couper] : arrête aussi la traction des trains conduits.
  void arreterAuto({bool couper = true}) {
    final p = pilote;
    if (p == null) return;
    _horlogeAuto?.cancel();
    _horlogeAuto = null;
    pilote = null;
    sonneur.taire();
    if (couper) {
      for (final t in c.layout.trains) {
        final sid = t.position == null ? null : _sectionDe(t);
        if (sid != null && p.etats[t.id]?.phase != PhaseAuto.manuel) commanderSection(sid, pct: 0);
      }
    }
    notifyListeners();
  }

  String? _sectionDe(TrainSimple t) {
    final q = c.suivi.marche(t, c.planVoie, alimSection);
    return q == null ? null : c.planVoie.section(q);
  }

  /// Un pas du mode auto (appelé 10 fois par seconde).
  void ticAuto() {
    final p = pilote;
    if (p == null) return;
    final now = horloge();
    final dt = now.difference(_dernierAuto ?? now).inMicroseconds / 1e6;
    _dernierAuto = now;
    p.ecoule += dt;
    p.r = c.layout.automatismes.auto;
    avancerTrains();
    final gares = c.layout.automatismes.gares;
    final demandes = <String, double>{}; // section -> puissance (la plus basse l'emporte)
    final suivantes = <String, (double, bool)>{};
    for (final t in c.layout.trains) {
      if (t.position == null || !p.r.train(t.id).auto) continue;
      final q = c.suivi.marche(t, c.planVoie, alimSection);
      if (q == null) continue;
      final sid = c.planVoie.section(q);
      if (sid == null) continue;
      p.etat(t.id, puissanceActuelle: section(sid).pct);
      final ev = p.avancer(t.id, dt,
          gares: [for (final g in gares) GareVue(g.id, avecDetecteur: g.detecteur != null)],
          distance: (id) {
            final g = gares.where((x) => x.id == id).firstOrNull;
            return g == null ? null : c.planVoie.distanceVers(q, g.pos, _etatVoie);
          },
          vitesse: c.suivi.etat(t).vitesse);
      final e = p.etats[t.id]!;
      if (e.phase != PhaseAuto.manuel) {
        demandes[sid] = math.min(palier(e.pct), demandes[sid] ?? 100);
        // La section suivante est préparée avant que le train y entre.
        if (e.pct > 0) {
          final devant = c.planVoie.section(c.planVoie.avancer(q, 150, _etatVoie));
          final libre = !c.layout.trains
              .any((u) => u.id != t.id && u.position != null && _sectionDe(u) == devant);
          if (devant != null && devant != sid && libre) suivantes[devant] = (palier(e.pct), section(sid).avant);
        }
      }
      if (ev != null) _annoncer(t.id, ev == 'arrivee' ? e.gare : e.ignore, depart: ev == 'depart');
    }
    for (final d in demandes.entries) {
      _alimenter(d.key, d.value);
    }
    for (final d in suivantes.entries) {
      if (!demandes.containsKey(d.key)) _alimenter(d.key, d.value.$1, avant: d.value.$2);
    }
    notifyListeners();
  }

  void _alimenter(String sid, double pct, {bool? avant}) {
    final s = section(sid);
    if (s.pct == pct && (avant == null || s.avant == avant)) return;
    commanderSection(sid, pct: pct, avant: avant, auto: true);
  }

  /// Rend un train repris à la main au mode auto.
  void rendreAuto(String train) {
    final t = c.layout.trains.where((x) => x.id == train).firstOrNull;
    if (t == null || pilote == null) return;
    pilote!.rendre(train, section(_sectionDe(t) ?? '').pct);
    notifyListeners();
  }

  // ------------------------------------------------------------ sons
  String _nomAnnonce(String id) {
    final n = c.layout.automatismes.auto.trains[id]?.nomAnnonce ?? '';
    return n.isNotEmpty ? n : (c.layout.trains.where((x) => x.id == id).firstOrNull?.nom ?? 'train');
  }

  /// Vrai si un lecteur MP3 est câblé à la carte connectée.
  bool get sonCarte => liaison.prete && materielDe(c).dfTx != null;

  /// Envoie les sons à la tablette, au lecteur MP3 de la carte, ou aux deux
  /// (réglage « sortie »). Le lecteur MP3 ne joue qu'une piste à la fois : on
  /// envoie l'annonce plutôt que le carillon.
  void jouerSons(List<Son> liste, {int? piste}) {
    final s = sons;
    final carte = s.sortie != 'appareil';
    if (s.sortie != 'carte') sonneur.jouer(liste, s);
    if (!carte || !s.actif || !sonCarte) return;
    final p = piste ?? liste.map((x) => x.piste).whereType<int>().lastOrNull;
    if (p != null) liaison.envoyer(cmdSon(p, s.volumeCarte));
  }

  void annonceLibre(AnnonceLibre a) {
    final i = sons.libres.indexOf(a);
    jouerSons([if (sons.carillon) const Son.synthese('carillon'), Son.annonce(a.texte)], piste: pisteLibre(c.layout, i));
  }

  void _annoncer(String train, String? gareId, {required bool depart}) {
    final g = c.layout.automatismes.gares.where((x) => x.id == gareId).firstOrNull;
    if (g == null) return;
    final r = c.layout.automatismes.auto.gare(g.id);
    final s = sons;
    final liste = <Son>[];
    if (depart ? s.annonceDepart : s.annonceArrivee) {
      if (s.carillon) liste.add(Son.synthese('carillon', piste: pisteCarillon()));
      final fichier = depart ? r.fichierDepart : r.fichierArrivee;
      if (fichier != null) {
        liste.add(Son.fichier(fichier, piste: pisteGare(c.layout, g.id, depart: depart)));
      } else {
        final propre = depart ? r.texteDepart : r.texteArrivee;
        final p = pilote;
        liste.add(Son.annonce(remplirAnnonce(
            propre.isNotEmpty ? propre : (depart ? s.modeleDepart : s.modeleArrivee),
            train: _nomAnnonce(train),
            gare: g.nom,
            heure: p == null ? '' : ecrireHeure(p.minute),
            attente: p == null ? '' : '${p.secondesRestantes(train).round()}'),
            piste: pisteGare(c.layout, g.id, depart: depart)));
      }
    }
    if (liste.isNotEmpty) jouerSons(liste);
  }
  final EditorController c;
  final Liaison liaison;

  SimEngine? moteur;
  Programme? programme;
  double vitesse = 1; // facteur de temps

  /// Vue 3D : conservée quand on bascule 2D / 3D ou plein écran.
  final Camera3D camera3d = Camera3D();
  double exagerationZ = 1;
  Timer? _minuterie;
  DateTime _dernier = DateTime.now();
  // ------------------------------------------------------------ trains
  Timer? _horlogeTrains;
  DateTime? _dernierTrains;
  bool _trainsDeplaces = false;
  final PresenceTag _presence = PresenceTag();

  /// Train dont le tag vient d'être lu (proposé au placement).
  String? tagLu;

  int _etatVoie(String id) => etatRail(id);

  /// Ce que reçoit réellement la section (rien si l'anti-collision la retient).
  Alim alimSection(String? id) {
    final s = id == null ? null : (moteur?.sections ?? _sections)[id];
    return s == null ? const Alim(0, true) : Alim(retenue(id!) ? 0 : s.pct, s.avant);
  }

  void avancerTrains() {
    final now = horloge();
    final avant = _dernierTrains;
    _dernierTrains = now;
    c.suivi.reel = liaison.prete; // V5.4 : carnet d'entretien
    if (c.suivi.actifs(c.layout).isEmpty) return;
    final dt = avant == null ? 0.0 : now.difference(avant).inMicroseconds / 1e6 * (actif ? vitesse : 1);
    if (c.suivi.avancer(c.layout, c.planVoie, dt, _etatVoie, alimSection)) {
      _trainsDeplaces = true;
      c.trainsChange.value++;
    }
  }

  /// L'horloge ne tourne que s'il y a des trains sur le plan.
  void _majHorlogeTrains() {
    if (c.suivi.actifs(c.layout).isEmpty) {
      _horlogeTrains?.cancel();
      _horlogeTrains = null;
    } else {
      if (_horlogeTrains != null) return;
      _dernierTrains = horloge();
      _horlogeTrains = Timer.periodic(const Duration(milliseconds: 100), (_) => avancerTrains());
    }
  }

  void _trainsModifies() {
    _majHorlogeTrains();
    c.trainsChange.value++;
    c.noter(() {}); // position et vitesses enregistrées avec le plan
    notifyListeners();
  }

  void placerTrain(String id, PointVoie p, {bool recule = false}) {
    final t = c.layout.trains.where((x) => x.id == id).firstOrNull;
    if (t == null || c.planVoie.ecartement(p.rail) != t.ecartement) return;
    avancerTrains();
    c.suivi.placer(c.layout, c.planVoie, t, p, alimSection, recule: recule);
    _trainsModifies();
  }

  void retirerTrain(String id) {
    c.suivi.retirer(c.layout, id);
    _trainsModifies();
  }

  void identifierTrain(String inconnu, String connu) {
    final t = c.layout.trains.where((x) => x.id == connu).firstOrNull;
    if (t == null) return;
    c.suivi.identifier(c.layout, inconnu, t);
    _trainsModifies();
  }

  StreamSubscription<MessageCarte>? _abo;
  bool _etaitPrete = false;

  // Commandes manuelles (hors programme).
  final Map<String, TensionSection> _sections = {};
  final Map<String, bool> _lumieres = {};
  final Map<String, bool> _relais = {}; // « K1/2 »

  // Dernier état du moteur déjà recopié vers le plan et la carte.
  final Map<String, int> _vuAig = {}, _vuPlq = {};
  final Map<String, String> _vuSec = {};
  final Map<String, bool> _vuLum = {}, _vuRel = {};

  bool get actif => moteur != null;

  // ------------------------------------------------------------ états
  int etatRail(String id) => moteur?.aiguillages[id] ?? moteur?.plaques[id] ?? c.rail(id)?.etat ?? 0;

  TensionSection section(String id) =>
      (moteur?.sections ?? _sections).putIfAbsent(id, () => TensionSection(0, true));

  bool lumiere(String comp) => (moteur?.lumieres ?? _lumieres)[comp] ?? false;
  bool relais(String comp, int voie) => (moteur?.relais ?? _relais)['$comp/$voie'] ?? false;

  // ------------------------------------------------------------ commandes
  void commanderAiguillage(String rail, int etat) {
    moteur?.aiguillages[rail] = etat;
    _vuAig[rail] = etat;
    c.reglerEtatRail(rail, etat);
    liaison.envoyer(cmdAiguillage(rail, etat));
    notifyListeners();
  }

  /// Commande manuelle (appui long) : un aiguillage non câblé ne bouge pas,
  /// comme sur le réseau réel. Retourne `null` si exécutée, sinon le motif du refus.
  String? commanderAiguillageManuel(String rail, int etat) {
    final m = materielDe(c);
    final sorties = m.aiguillages[rail];
    if (sorties != null && etat >= 0 && etat < sorties.length && sorties[etat] != null) {
      commanderAiguillage(rail, etat);
      return null;
    }
    if (m.boitiers.containsKey(rail)) {
      return 'Aiguillage $rail : commandé par un boîtier Jouef (voir « Boîtiers Jouef » dans le pilotage). Action refusée.';
    }
    if (sorties != null) {
      return 'Aiguillage $rail : la position ${etat + 1} n\'a pas de relais câblé. Action refusée.';
    }
    return 'Aiguillage $rail non câblé (relais + moteur, ou boîtier Jouef). Action refusée.';
  }

  /// Idem pour une plaque tournante : motif du refus, ou `null` si câblée.
  String? plaqueRefusee(String rail) => materielDe(c).plaques.containsKey(rail)
      ? null
      : 'Plaque tournante $rail non câblée (moteur + carte). Action refusée.';

  // Boîtiers Jouef : commande manuelle, sans carte (16 V alternatif direct).
  final Map<String, int> _boitiers = {};

  /// Position (0 = A, 1 = B) de l'inverseur [toggle] du boîtier [id].
  int boitierPos(String id, int toggle) => _boitiers['$id/$toggle'] ?? 0;

  /// Bascule un inverseur de boîtier. Retourne `null` si exécuté, sinon le
  /// message qui explique pourquoi c'est impossible (rien n'est modifié).
  String? basculerBoitier(String id, int toggle, int position) {
    final k = c.layout.cablage.composant(id);
    if (k == null || k.type != 'boitier_jouef') return 'Boîtier $id introuvable dans le câblage.';
    final m = materielDe(c);
    for (final e in m.boitiers.entries) {
      for (var etat = 0; etat < e.value.length; etat++) {
        final t = e.value[etat];
        if (t == null || t.boitierId != id || t.toggle != toggle || t.position != position) continue;
        _boitiers['$id/$toggle'] = position;
        moteur?.aiguillages[e.key] = etat;
        _vuAig[e.key] = etat;
        c.reglerEtatRail(e.key, etat); // la bobine reçoit les 16 V directement : pas de carte
        notifyListeners();
        return null;
      }
    }
    return '${k.nom} : l\'inverseur $toggle (${position == 0 ? 'A' : 'B'}) n\'est relié à aucun moteur d\'aiguillage alimenté en 16 V alternatif '
        '(commun → alimentation, sortie → bobine). Action refusée.';
  }

  void commanderPlaque(String rail, int voie) {
    moteur?.plaques[rail] = voie;
    _vuPlq[rail] = voie;
    c.reglerEtatRail(rail, voie);
    liaison.envoyer(cmdPlaque(rail, voie));
    notifyListeners();
  }

  void commanderSection(String id, {double? pct, bool? avant, bool auto = false}) {
    // Commande manuelle : elle l'emporte sur le mode auto.
    if (!auto && pilote != null) {
      for (final t in c.layout.trains) {
        if (t.position != null && _sectionDe(t) == id) pilote!.reprendreEnMain(t.id);
      }
    }
    avancerTrains(); // jusqu'ici avec l'ancienne puissance
    final s = section(id);
    if (pct != null) s.pct = pct.clamp(0, 100).toDouble();
    if (avant != null) s.avant = avant;
    _vuSec[id] = '${s.pct.round()}/${s.avant}';
    _majRetenues(sauf: id);
    _envoyerSection(id);
    avancerTrains(); // prend en compte le nouveau réglage
    notifyListeners();
  }

  // ------------------------------------------------------------ anti-collision
  final Set<String> _retenues = {};

  /// Section coupée parce que le canton suivant est occupé.
  bool retenue(String id) => _retenues.contains(id);

  bool _doitRetenir(String id) {
    final a = c.layout.automatismes;
    if (!a.antiCollision) return false;
    final s = cantonSuivant(a, id, etatRail, avant: section(id).avant);
    return s != null && c.occupation.occupe(a, s);
  }

  void _envoyerSection(String id) {
    if (_doitRetenir(id)) {
      _retenues.add(id);
    } else {
      _retenues.remove(id);
    }
    final s = section(id);
    liaison.envoyer(cmdSection(id, retenue(id) ? 0 : s.pct.round(), s.avant));
  }

  /// Coupe ou rétablit les sections dont la situation a changé.
  bool _majRetenues({String? sauf}) {
    var change = false;
    for (final id in {...c.layout.automatismes.cantons.map((x) => x.section), ..._retenues}) {
      if (id == sauf || _doitRetenir(id) == retenue(id)) continue;
      change = true;
      final s = section(id);
      if (s.pct > 0) {
        _envoyerSection(id);
      } else {
        _doitRetenir(id) ? _retenues.add(id) : _retenues.remove(id);
      }
    }
    return change;
  }

  void activerAntiCollision(bool on) {
    c.noter(() => c.layout.automatismes.antiCollision = on);
    notifyListeners();
  }

  void libererCanton(String id) {
    c.occupation.liberer(id);
    _majAutomatismes();
    notifyListeners();
  }

  /// Détecteur annoncé par la carte, ou simulé à l'écran.
  /// Arrête la section de la gare (un seul train par section).
  void arreterGare(Gare g) {
    final sid = c.sectionDe(g.pos);
    if (sid != null) commanderSection(sid, pct: 0);
  }

  void signalerDetecteur(String rail, bool actif, {int? ms}) {
    // Un état répété sans date (réponse à ETATS) n'est pas un nouveau passage.
    if (actif && (ms != null || !c.occupation.detecteurs.contains(rail))) {
      avancerTrains();
      final train = c.suivi.passage(rail, horloge().microsecondsSinceEpoch / 1e6, ms,
          l: c.layout, v: c.planVoie, etatRail: _etatVoie, alim: alimSection);
      if (train != null) {
        _trainsDeplaces = true;
        _majHorlogeTrains();
        c.trainsChange.value++;
        c.noter(() {});
        for (final g in c.layout.automatismes.gares) {
          if (g.detecteur == rail) pilote?.arriveDetecteur(train, g.id);
        }
      }
    }
    if (actif && (ms != null || !c.occupation.detecteurs.contains(rail))) {
      for (final p in c.layout.automatismes.passages) {
        _passages.putIfAbsent(p.id, EtatPassage.new).detecteur(p, rail, _secondes);
      }
      majPassages();
    }
    c.occupation.detecteur(c.layout.automatismes, rail, actif, etatRail, avant: (id) => section(id).avant);
    if (actif) {
      for (final g in c.layout.automatismes.gares) {
        // En mode auto, c'est le pilote qui décide de l'arrêt.
        if (g.detecteur == rail && pilote == null) arreterGare(g);
      }
    }
    _majAutomatismes();
    notifyListeners();
  }

  // ------------------------------------------------------------ passages à niveau
  final Map<String, EtatPassage> _passages = {};
  Timer? _horlogePassages;
  double get _secondes => horloge().microsecondsSinceEpoch / 1e6;

  void basculerPassage(String id) {
    _passages.putIfAbsent(id, EtatPassage.new).basculer();
    majPassages();
    notifyListeners();
  }

  /// Applique les échéances, informe la carte des changements et arme le réveil.
  void majPassages() {
    final a = c.layout.automatismes;
    final t = _secondes;
    var change = false;
    double? prochaine;
    final fermes = <String>{};
    for (final p in a.passages) {
      final e = _passages[p.id];
      if (e == null) continue;
      e.tic(t);
      if (e.ferme) fermes.add(p.id);
      final x = e.echeance;
      if (x != null && (prochaine == null || x < prochaine)) prochaine = x;
    }
    for (final p in a.passages) {
      final ferme = fermes.contains(p.id);
      if (ferme == c.passagesFermes.contains(p.id)) continue;
      change = true;
      if (liaison.prete && materielDe(c).passages.containsKey(p.id)) liaison.envoyer(cmdPassage(p.id, ferme));
    }
    c.passagesFermes
      ..clear()
      ..addAll(fermes);
    _horlogePassages?.cancel();
    _horlogePassages = prochaine == null
        ? null
        : Timer(Duration(milliseconds: ((prochaine - t) * 1000).ceil() + 20), majPassages);
    if (change) c.rafraichir();
  }

  // ------------------------------------------------------------ feux
  final Set<String> feuxForces = {}; // mis au rouge à la main
  bool _enMaj = false;

  void forcerFeu(String id) {
    if (!feuxForces.remove(id)) feuxForces.add(id);
    _majAutomatismes();
    notifyListeners();
  }

  void _majAutomatismes({bool notifier = true}) {
    if (_enMaj) return;
    _enMaj = true;
    final a = c.layout.automatismes;
    var change = _majRetenues();
    final ids = {for (final f in a.feux) f.id};
    c.couleursFeux.removeWhere((k, _) => !ids.contains(k));
    for (final f in a.feux) {
      final v = couleurFeu(a, f, etatAig: etatRail, occupation: c.occupation, forces: feuxForces);
      if (c.couleursFeux[f.id] == v) continue;
      c.couleursFeux[f.id] = v;
      change = true;
      if (liaison.prete && materielDe(c).feux.containsKey(f.id)) liaison.envoyer(cmdFeu(f.id, lettreFeu(v)));
    }
    if (change && notifier) c.rafraichir();
    _enMaj = false;
  }

  final List<Timer> _envois = [];

  /// Envoi espacé : le tampon série d'un Uno ne fait que 64 octets.
  void _renvoyerFeux() {
    final m = materielDe(c);
    var i = 0;
    for (final id in m.passages.keys) {
      final ferme = c.passagesFermes.contains(id);
      _envois.add(Timer(Duration(milliseconds: 60 * ++i), () => liaison.envoyer(cmdPassage(id, ferme))));
    }
    for (final e in c.couleursFeux.entries) {
      if (!m.feux.containsKey(e.key)) continue;
      _envois.add(Timer(Duration(milliseconds: 60 * ++i), () => liaison.envoyer(cmdFeu(e.key, lettreFeu(e.value)))));
    }
  }

  // ------------------------------------------------------------ itinéraires
  String? itineraireEnCours;
  int _generationItineraire = 0;

  /// Positionne les aiguillages l'un après l'autre (alimentation 16 V ménagée).
  /// Retourne les refus (aiguillage non câblé, position inconnue…).
  Future<List<String>> lancerItineraire(Itineraire it, {Duration pause = const Duration(milliseconds: 600)}) async {
    if (itineraireEnCours != null) return const ['Un itinéraire est déjà en cours.'];
    final g = ++_generationItineraire;
    itineraireEnCours = it.id;
    notifyListeners();
    final refus = <String>[];
    var premier = true;
    for (final e in it.positions.entries.toList()) {
      final r = c.rail(e.key);
      if (r == null || e.value >= c.def(r.defId).etats.length) {
        refus.add('Aiguillage ${e.key} : absent du plan ou position inconnue.');
        continue;
      }
      if (!premier) await Future<void>.delayed(pause);
      if (g != _generationItineraire) return refus;
      final x = commanderAiguillageManuel(e.key, e.value);
      if (x != null) {
        refus.add(x);
      } else {
        premier = false;
      }
    }
    itineraireEnCours = null;
    notifyListeners();
    return refus;
  }

  void _annulerItineraire() {
    _generationItineraire++;
    itineraireEnCours = null;
  }

  void commanderLumiere(String comp, bool on) {
    (moteur?.lumieres ?? _lumieres)[comp] = on;
    _lumieres[comp] = on;
    _vuLum[comp] = on;
    liaison.envoyer(cmdLumiere(comp, on));
    notifyListeners();
  }

  /// Lampes du câblage (LED, ampoules).
  List<String> get lampes => [
        for (final k in c.layout.cablage.composants)
          if (k.type == 'led' || k.type == 'ampoule') k.id
      ];

  /// Lampes effectivement câblées à une sortie de la carte : les seules que
  /// l'interrupteur général peut commander (une lampe posée mais non câblée
  /// ne peut pas s'allumer).
  List<String> get lampesCablees {
    final cablees = materielDe(c).lumieres.keys.toSet();
    return [for (final id in lampes) if (cablees.contains(id)) id];
  }

  /// Vrai quand au moins une lampe est câblée et que toutes le sont allumées.
  bool get toutesLumieresAllumees {
    final l = lampesCablees;
    return l.isNotEmpty && l.every(lumiere);
  }

  /// Interrupteur général : allume ou éteint les lampes câblées.
  void commanderToutesLumieres(bool on) {
    for (final id in lampesCablees) {
      (moteur?.lumieres ?? _lumieres)[id] = on;
      _lumieres[id] = on;
      _vuLum[id] = on;
      liaison.envoyer(cmdLumiere(id, on));
    }
    notifyListeners();
  }

  void commanderRelais(String comp, int voie, bool on) {
    final cle = '$comp/$voie';
    (moteur?.relais ?? _relais)[cle] = on;
    _relais[cle] = on;
    _vuRel[cle] = on;
    liaison.envoyer(cmdRelais(comp, voie, on));
    notifyListeners();
  }

  /// Simule l'appui sur un bouton physique du câblage : exécute son action
  /// exactement comme la carte (aiguillage vers la position choisie, bascule
  /// d'un relais ou d'une lampe). Retourne `null` si l'action est exécutée, ou
  /// le message d'erreur qui explique pourquoi elle est impossible (rien n'est
  /// alors modifié).
  String? appuyerBouton(String idBouton) {
    final k = c.layout.cablage.composant(idBouton);
    if (k == null || k.type != 'bouton') return 'Bouton $idBouton introuvable dans le câblage.';
    final m = materielDe(c);
    if (!m.boutons.containsKey(k.id)) {
      return '${k.nom} : bouton non câblé. Relie une borne à une E/S de la carte et l\'autre à la masse (GND).';
    }
    final cible = '${k.params['cible'] ?? ''}';
    if (cible.isEmpty) return '${k.nom} : aucune action choisie (choisis « Action du bouton »).';
    if (cible.startsWith('aig:')) {
      final id = cible.substring(4);
      final r = c.rail(id);
      if (r == null) return '${k.nom} : l\'aiguillage $id n\'existe plus sur le réseau.';
      if (!c.def(r.defId).estAiguillage) return '${k.nom} : le rail $id n\'est pas un aiguillage.';
      final nb = c.def(r.defId).etats.length;
      final etat = (k.params['etat'] as num?)?.toInt() ?? 0;
      if (etat < 0 || etat >= nb) {
        return '${k.nom} : la position ${etat + 1} n\'existe pas sur l\'aiguillage $id ($nb positions).';
      }
      if (!m.aiguillages.containsKey(id)) {
        return '${k.nom} : l\'aiguillage $id n\'est pas câblé à la carte (relais + moteur). Action refusée.';
      }
      final sorties = m.aiguillages[id]!;
      if (etat >= sorties.length || sorties[etat] == null) {
        return '${k.nom} : la position ${etat + 1} de l\'aiguillage $id n\'a pas de relais câblé. Action refusée.';
      }
      commanderAiguillage(id, etat);
      return null;
    }
    if (cible.startsWith('rel:')) {
      final cle = cible.substring(4);
      final parts = cle.split('/');
      final voie = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (voie == null || !(m.relais[parts[0]]?.containsKey(voie) ?? false)) {
        return '${k.nom} : la voie $cle du relais n\'est pas câblée à la carte. Action refusée.';
      }
      commanderRelais(parts[0], voie, !relais(parts[0], voie));
      return null;
    }
    if (cible.startsWith('lum:')) {
      final id = cible.substring(4);
      if (!m.lumieres.containsKey(id)) {
        return '${k.nom} : la lampe $id n\'est pas câblée à la carte. Action refusée.';
      }
      commanderLumiere(id, !lumiere(id));
      return null;
    }
    return '${k.nom} : action inconnue ($cible).';
  }

  /// Arrêt d'urgence : programme stoppé, traction coupée partout.
  void toutArreter() {
    arreterAuto(couper: false);
    sonneur.taire();
    avancerTrains();
    _minuterie?.cancel();
    _minuterie = null;
    moteur = null;
    for (final s in _sections.values) {
      s.pct = 0;
    }
    _vuSec.clear();
    _retenues.clear();
    _annulerItineraire();
    avancerTrains();
    liaison.envoyer('STOP');
    notifyListeners();
  }

  // ------------------------------------------------------------ programme
  void demarrer(Programme p) {
    arreterAuto(couper: false);
    arreter();
    programme = p;
    final m = SimEngine(c.layout, c.def, c.topo, p);
    // Le programme part de l'état courant.
    m.lumieres.addAll(_lumieres);
    m.relais.addAll(_relais);
    _vuAig
      ..clear()
      ..addAll(m.aiguillages);
    _vuPlq
      ..clear()
      ..addAll(m.plaques);
    _vuLum
      ..clear()
      ..addAll(m.lumieres);
    _vuRel
      ..clear()
      ..addAll(m.relais);
    _vuSec.clear();
    moteur = m;
    m.demarrer();
    _synchroniser();
    _dernier = DateTime.now();
    _minuterie = Timer.periodic(const Duration(milliseconds: 50), (_) => _tic());
    notifyListeners();
  }

  void arreter() {
    if (moteur == null) return;
    _minuterie?.cancel();
    _minuterie = null;
    _lumieres.addAll(moteur!.lumieres);
    _relais.addAll(moteur!.relais);
    moteur = null;
    // Arrêter un programme coupe la traction.
    _sections.clear();
    _retenues.clear();
    liaison.envoyer('STOP');
    notifyListeners();
  }

  void _tic() {
    final m = moteur;
    if (m == null) return;
    final now = DateTime.now();
    final dt = now.difference(_dernier).inMicroseconds / 1e6 * vitesse;
    _dernier = now;
    m.avancer(dt);
    _synchroniser();
    notifyListeners();
  }

  /// Recopie les changements décidés par le programme vers le plan et la carte.
  void _synchroniser() {
    final m = moteur;
    if (m == null) return;
    m.aiguillages.forEach((k, v) {
      if (_vuAig[k] == v) return;
      _vuAig[k] = v;
      c.reglerEtatRail(k, v);
      liaison.envoyer(cmdAiguillage(k, v));
    });
    m.plaques.forEach((k, v) {
      if (_vuPlq[k] == v) return;
      _vuPlq[k] = v;
      c.reglerEtatRail(k, v);
      liaison.envoyer(cmdPlaque(k, v));
    });
    m.sections.forEach((k, v) {
      final s = '${v.pct.round()}/${v.avant}';
      if (_vuSec[k] == s || (_vuSec[k] == null && v.pct == 0)) return;
      _vuSec[k] = s;
      _envoyerSection(k);
    });
    m.lumieres.forEach((k, v) {
      if (_vuLum[k] == v) return;
      _vuLum[k] = v;
      liaison.envoyer(cmdLumiere(k, v));
    });
    m.relais.forEach((k, v) {
      if (_vuRel[k] == v) return;
      _vuRel[k] = v;
      final i = k.indexOf('/');
      final voie = int.tryParse(k.substring(i + 1));
      if (i > 0 && voie != null) liaison.envoyer(cmdRelais(k.substring(0, i), voie, v));
    });
  }

  // ------------------------------------------------------------ carte
  void _surLiaison() {
    if (liaison.prete && !_etaitPrete) {
      arreterAuto(couper: false);
      // La liaison vient d'envoyer STOP : traction à zéro ; on rétablit les
      // lampes et relais (jamais d'impulsion d'aiguillage à la connexion).
      for (final s in (moteur?.sections ?? _sections).values) {
        s.pct = 0;
      }
      _vuSec.clear();
      _retenues.clear();
      c.suivi.suspendre(); // l'horloge de la carte repart de zéro
      c.occupation.detecteurs.clear(); // la carte renvoie leur état après STOP
      _majAutomatismes();
      _renvoyerFeux();
      for (final e in (moteur?.lumieres ?? _lumieres).entries) {
        if (e.value) liaison.envoyer(cmdLumiere(e.key, true));
      }
      for (final e in (moteur?.relais ?? _relais).entries) {
        final i = e.key.indexOf('/');
        final voie = int.tryParse(e.key.substring(i + 1));
        if (e.value && i > 0 && voie != null) {
          liaison.envoyer(cmdRelais(e.key.substring(0, i), voie, true));
        }
      }
    }
    _etaitPrete = liaison.prete;
    notifyListeners();
  }

  /// États annoncés par la carte (boutons physiques) : jamais renvoyés.
  void _surMessage(MessageCarte m) {
    switch (m.type) {
      case TypeMessage.detecteur:
        signalerDetecteur(m.id, m.valeur != 0, ms: m.instant);
        return;
      case TypeMessage.uid:
        if (_presence.lire(m.id, horloge())) {
          final t = c.layout.trains.where((x) => x.tagNfc == m.id).firstOrNull;
          if (t != null) {
            tagLu = t.id;
            notifyListeners();
          }
        }
        return;
      case TypeMessage.libre:
        _presence.oublier();
        return;
      case TypeMessage.aiguillage:
        moteur?.aiguillages[m.id] = m.valeur;
        _vuAig[m.id] = m.valeur;
        c.reglerEtatRail(m.id, m.valeur);
      case TypeMessage.lumiere:
        moteur?.lumieres[m.id] = m.valeur != 0;
        _lumieres[m.id] = _vuLum[m.id] = m.valeur != 0;
      case TypeMessage.relais:
        final k = '${m.id}/${m.voie}';
        moteur?.relais[k] = m.valeur != 0;
        _relais[k] = _vuRel[k] = m.valeur != 0;
      default:
        return;
    }
    notifyListeners();
  }

  void oublierTagLu() {
    tagLu = null;
    notifyListeners();
  }

  /// Simule le passage d'un aimant sur un ILS (toucher sur le plan).
  void impulsionDetecteur(String id) {
    if (c.occupation.detecteurs.contains(id)) basculerDetecteur(id);
    basculerDetecteur(id);
    basculerDetecteur(id);
  }

  /// Bascule un détecteur à la main (test de programme).
  void basculerDetecteur(String rail) {
    moteur?.basculerDetecteur(rail);
    signalerDetecteur(rail, moteur?.detecteursActifs.contains(rail) ?? !c.occupation.detecteurs.contains(rail));
    _synchroniser();
    notifyListeners();
  }

  /// Couleur d'un segment de voie pour les vues : couleur de section ; dès
  /// que la traction est utilisée, section sous tension vive, hors tension grisée.
  Color couleurSegment(String ks) {
    final sid = c.topo.sectionParSegment[ks];
    final base = c.couleurSection(sid);
    const neutre = Color(0xFFB5AFA3);
    // V4 : la ligne mise en avant reste en couleur vive.
    if (sid != null && sid == c.ligneIsolee) return base.withAlpha(255);
    final sections = moteur?.sections ?? _sections;
    if (moteur == null && !sections.values.any((s) => s.pct > 0)) return Color.lerp(neutre, base, 0.55)!;
    final pct = (sid == null ? null : sections[sid]?.pct) ?? 0;
    if (pct <= 0) return Color.lerp(neutre, base, 0.2)!;
    return base.withAlpha(255);
  }

  @override
  void dispose() {
    // En quittant la simulation, on ne laisse pas rouler sans commande.
    if (moteur != null || _sections.values.any((s) => s.pct > 0)) liaison.envoyer('STOP');
    _minuterie?.cancel();
    _horlogeTrains?.cancel();
    _horlogeAuto?.cancel();
    _horlogePassages?.cancel();
    c.passagesFermes.clear();
    sonneur.dispose();
    // Traction coupée en quittant : les intervalles en cours sont abandonnés.
    c.suivi.suspendre();
    if (_trainsDeplaces) c.onModifie?.call();
    _abo?.cancel();
    _annulerItineraire();
    for (final t in _envois) {
      t.cancel();
    }
    c.removeListener(_majAutomatismes);
    c.ligneIsolee = null; // la mise en avant ne survit pas à la simulation
    liaison.removeListener(_surLiaison);
    super.dispose();
  }
}

/// Matériel commandable du plan courant.
Materiel materielDe(EditorController c) => c.materiel;
