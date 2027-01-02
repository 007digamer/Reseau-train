// État et logique de l'éditeur (indépendant du rendu) : vue, sélection
// simple / multiple (appui long, tap, rectangle), gestes, aimantation,
// positionnement précis, annuler / rétablir par instantanés.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show ScaleUpdateDetails;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../addons/api.dart';
import '../addons/elements.dart' as ext;
import '../addons/registre.dart';
import '../logic/signalisation.dart';
import '../logic/routage.dart';
import '../model/cablage.dart';
import '../services/reglages.dart';
import '../logic/alertes.dart';
import '../logic/courant.dart';
import '../logic/history.dart';
import '../logic/reseau_electrique.dart';
import '../logic/topology.dart';
import '../model/automatismes.dart';
import '../model/catalogue.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'mesure.dart';
import '../theme/theme.dart';
import '../logic/parcours.dart';
import '../logic/suivi_trains.dart';

/// Nombre de couleurs de section (taille de Pal.sections).
const int kNbCouleursSections = 12;

enum ModeEdition { selection, vue, coupure, alimentation, feu, gare, detecteur, passage, mesure }

enum _Geste { aucun, pan, zoom, deplacement, rotation, rotationDoigts, marqueur, rectangle, mesure, element }

class _ConnLibre {
  final String rail;
  final Pose local;
  final Pose monde;
  final String ecartement; // V5.3
  const _ConnLibre(this.rail, this.local, this.monde, this.ecartement);
}

/// Position affichée dans le panneau : point de référence + angle.
class PositionSel {
  final double x, y, angle;
  final bool centre; // true = centre de la sélection, false = origine (c0)
  const PositionSel(this.x, this.y, this.angle, this.centre);
}

/// Zoom et décalage d'une vue du plan.
class Cadrage {
  Cadrage(this.echelle, this.pan);
  double echelle;
  Offset pan;
}

class EditorController extends ChangeNotifier {
  EditorController({
    required Catalogue catalogue,
    required this.layout,
  }) : _catalogue = catalogue {
    topo = calculerTopologie(layout, def);
    courant = calculerCourant(layout, def, topo);
    for (final a in Registre.addons) {
      final d = layout.addons[a.id];
      if (d is Map<String, dynamic> && a.migrer(d)) d['version'] = a.version;
    }
  }

  /// V7.3 : modification annulable des données d'une extension.
  void modifierAddon(String id, void Function(Map<String, dynamic> donnees) f, {String? fusion}) {
    final a = Registre.addon(id);
    if (a == null) return;
    _commit(() {
      final d = layout.addons.putIfAbsent(id, () => <String, dynamic>{}) as Map<String, dynamic>;
      d['version'] = a.version;
      f(d);
    }, fusion: fusion == null ? null : '$id/$fusion');
  }

  Catalogue _catalogue;
  Catalogue get catalogue => _catalogue;
  Layout layout;
  final History _hist = History(50);
  late Topologie topo;
  /// V2 : polarité des files de chaque segment alimenté.
  late Courant courant;
  /// V2 : affiche le sens du courant (+ / −) sur les rails alimentés.
  bool afficherCourant = false; // V6.8 : masqué par défaut

  /// V6.9 : sections en marche arrière pendant la simulation (« S1,S3 »).
  final ValueNotifier<String> sectionsInversees = ValueNotifier('');
  (Courant, String, Courant)? _courantInverse;

  /// V6.9 : polarité réellement appliquée aux rails en simulation.
  Courant get courantSimule {
    final cle = sectionsInversees.value;
    if (cle.isEmpty) return courant;
    final cache = _courantInverse;
    if (cache != null && identical(cache.$1, courant) && cache.$2 == cle) return cache.$3;
    final ids = cle.split(',').toSet();
    final res = calculerCourant(layout, def, topo, inversees: {
      for (final a in layout.alimentations)
        if (ids.contains(topo.sectionParAlim[a.id])) a.id
    });
    _courantInverse = (courant, cle, res);
    return res;
  }
  final Map<String, TrackDef> _defs = {};
  VoidCallback? onModifie;
  int versionCatalogue = 0;

  // --- Vue : écran = monde * scale + pan ---
  // V6.7 : niveaux séparés — altitudes (mm) masquées et déplacement lié.
  final Set<int> niveauxCaches = {};
  bool niveauxSynchro = true;

  /// Exécute [f] avec le cadrage [k] à la place de celui de la vue principale
  /// (dessins des niveaux séparés), et y reporte les changements.
  T avecCadrage<T>(Cadrage k, T Function() f) {
    final s = scale, p = pan;
    scale = k.echelle;
    pan = k.pan;
    try {
      return f();
    } finally {
      k.echelle = scale;
      k.pan = pan;
      scale = s;
      pan = p;
    }
  }

  double scale = 0.4; // pixels par mm
  Offset pan = const Offset(40, 40);
  Size taille = Size.zero;
  bool _premiereVue = true;

  ModeEdition mode = ModeEdition.selection;

  /// V6.1 : mètre ruban.
  final List<Mesure> mesures = [];
  Mesure? mesureChoisie;

  /// Où le doigt s'est posé (le geste n'est reconnu qu'après un petit
  /// glissement : la mesure doit partir du point touché).
  Offset? posAppui;
  Mesure? _mesureEnCours; // premier point posé au toucher, second attendu
  bool _boutA = false; // extrémité tirée
  bool _mesureNeuve = false;
  final Set<String> selection = {}; // ordre d'ajout conservé (rail d'ancrage = 1er)
  bool multiSelection = false; // activée par appui long : tap = ajout / retrait
  Rect? rectSelection; // rectangle de sélection en cours (coordonnées écran)
  String? marqueurSelectionne;

  /// V7.2 : élément d'extension sélectionné (« addon/id »). La sélection
  /// effective exige qu'aucun rail ni marqueur ne le soit.
  String? _element;
  Offset _decalageElement = Offset.zero;
  ext.ElementPose? get elementSelectionne => selection.isEmpty && marqueurSelectionne == null
      ? ext.elementParCle(layout.addons, _element)
      : null;

  ext.ElementPose? elementSous(Offset monde) => ext.elementSousPoint(layout.addons, monde, 6 / scale);

  void _choisirElement(String cle) {
    selection.clear();
    multiSelection = false;
    marqueurSelectionne = null;
    _element = cle;
  }

  /// Pose un élément : à la suite de l'élément sélectionné, sinon au centre.
  void ajouterElement(Addon a, TypeElement t) {
    final avant = elementSelectionne;
    final libre = avant == null || avant.addon != a.id || t.extremites.isEmpty
        ? null
        : ext.extremiteLibre(avant, ext.elementsPoses(layout.addons));
    _commit(() {
      final centre = versMonde(Offset(taille.width / 2, taille.height / 2));
      final n = ext.ajouterElement(layout.addons, a, t, libre?.$1 ?? centre);
      if (libre != null) {
        final x = t.extremites.first;
        final cap = (libre.$2 + 180 - x.cap) % 360;
        n.placer(libre.$1 - rotateOffset(Offset(x.x, x.y), cap), cap);
      }
      mode = ModeEdition.selection;
      _choisirElement(n.cle);
    });
  }

  void _modifierElement(void Function(ext.ElementPose e) f, {String? fusion}) {
    final cle = elementSelectionne?.cle;
    if (cle == null) return;
    // Relu dans le plan au moment d'appliquer (après la photo pour « annuler »).
    _commit(() => f(ext.elementParCle(layout.addons, cle)!), fusion: fusion);
  }

  int? niveauActif; // null = tous
  Offset? snapIndicateur;

  /// Aimantation (activable) et suspension temporaire (touche Alt maintenue).
  bool snapActif = true;
  bool snapSuspendu = false;
  bool get aimantation => snapActif && !snapSuspendu;

  /// Rail seul : position de l'origine (c0) ou du centre.
  bool repereOrigine = true;

  bool get peutAnnuler => _hist.peutAnnuler;
  bool get peutRetablir => _hist.peutRetablir;

  // ------------------------------------------------------------ définitions
  /// Résolution d'un type : catalogue (défaut + modifications utilisateur),
  /// puis copie enregistrée dans le projet, sinon type « inconnu ».
  TrackDef def(String id) {
    final c = _defs[id];
    if (c != null) return c;
    TrackDef? d = _catalogue.parId[id];
    if (d == null) {
      final s = layout.definitionsSecours[id];
      if (s != null) {
        try {
          d = TrackDef.fromJson(s, custom: true);
        } catch (_) {}
      }
    }
    d ??= TrackDef.inconnu(id);
    _defs[id] = d;
    return d;
  }

  /// Types « perso » : créés dans l'éditeur du catalogue, ou présents
  /// seulement dans ce projet (copie d'un autre appareil).
  List<TrackDef> piecesPerso() {
    final l = <TrackDef>[
      ..._catalogue.rails.where((d) => d.custom),
      for (final id in layout.definitionsSecours.keys)
        if (!_catalogue.existe(id)) def(id),
    ].where((d) => !d.inconnu).toList();
    l.sort((a, b) => a.nom.compareTo(b.nom));
    return l;
  }

  void remplacerCatalogue(Catalogue c) {
    _catalogue = c;
    _defs.clear();
    versionCatalogue++;
    _apresModification(enregistrer: true);
  }

  // ------------------------------------------------------------ utilitaires
  /// Palette courante (fixée par le canvas à chaque construction).
  Pal pal = Pal.clair;

  /// V7 : position de chaque rail, vérifiée à chaque lecture (donc jamais
  /// périmée) : [rail] est appelé très souvent pendant le roulage.
  final Map<String, int> _indexRails = {};

  RailInstance? rail(String id) {
    final rails = layout.rails;
    var i = _indexRails[id];
    if (i != null && i < rails.length && rails[i].id == id) return rails[i];
    _indexRails.clear();
    for (var k = 0; k < rails.length; k++) {
      _indexRails[rails[k].id] = k;
    }
    i = _indexRails[id];
    return i == null ? null : rails[i];
  }

  Offset versMonde(Offset ecran) => (ecran - pan) / scale;
  Offset versEcran(Offset monde) => monde * scale + pan;

  bool estActif(RailInstance r) => niveauActif == null || r.niveau == niveauActif;

  Niveau niveauDe(int id) => layout.niveaux.firstWhere((n) => n.id == id,
      orElse: () => layout.niveaux.first);

  Color couleurSection(String? sectionId) {
    if (sectionId == null || !topo.sectionsAlimentees.contains(sectionId)) {
      return pal.ballastNeutre;
    }
    for (final s in layout.sections) {
      if (s.id == sectionId) return pal.sections[s.couleur % pal.sections.length];
    }
    return pal.ballastNeutre;
  }

  Section? section(String id) {
    for (final s in layout.sections) {
      if (s.id == id) return s;
    }
    return null;
  }

  String _encoder() => jsonEncode(layout.toJson());

  String? _cleFusion;
  DateTime _tFusion = DateTime(2000);

  /// Applique une modification annulable. Avec [fusion], les appels
  /// successifs de même clé à moins de 1,5 s ne forment qu'une étape
  /// d'annulation (boutons de décalage fin).
  void _commit(void Function() modification, {String? fusion}) {
    final maintenant = DateTime.now();
    final fusionner = fusion != null &&
        fusion == _cleFusion &&
        maintenant.difference(_tFusion) < const Duration(milliseconds: 1500);
    final avant = fusionner ? null : _encoder();
    _memoriserAncrages();
    modification();
    if (avant != null) _hist.push(avant);
    _cleFusion = fusion;
    _tFusion = maintenant;
    _apresModification();
  }

  // V6.7 : les coudes posés à la main suivent leur rail ou leur alimentation.
  final Map<String, Offset> _ancrages = {};

  Offset? _positionSurPlan(Borne b) {
    switch (b.genre) {
      case GenreBorne.composant:
        return null;
      case GenreBorne.rail:
        final r = rail(b.element);
        final pt = r == null ? null : def(r.defId).pointElectrique(b.broche);
        return r == null || pt == null
            ? null
            : rotateOffset(Offset(pt.x, pt.y), r.cap) + Offset(r.x, r.y);
      case GenreBorne.alimentation:
        for (final a in layout.alimentations) {
          if (a.id != b.element) continue;
          final pose = poseEmplacement(a.pos);
          return pose == null ? null : pose.offset + pose.normaleGauche * (b.broche == 'g' ? 9 : -9);
        }
        return null;
    }
  }

  void _memoriserAncrages() {
    _ancrages.clear();
    for (final f in layout.cablage.fils) {
      if (f.points.isEmpty) continue;
      for (final b in [f.a, f.b]) {
        final p = _positionSurPlan(b);
        if (p != null) _ancrages[b.cle] = p;
      }
    }
  }

  void _suivreAncrages() {
    if (_ancrages.isEmpty) return;
    for (final f in layout.cablage.fils) {
      if (f.points.isEmpty) continue;
      for (final (debut, b) in [(true, f.a), (false, f.b)]) {
        final avant = _ancrages[b.cle], apres = _positionSurPlan(b);
        if (avant == null || apres == null || (avant - apres).distance < 0.01) continue;
        f.points = debut
            ? suivreBroche(f.points, avant, apres)
            : suivreBroche(f.points.reversed.toList(), avant, apres).reversed.toList();
      }
    }
    _ancrages.clear();
  }

  /// Incrémenté à chaque modification du plan : sert à invalider les caches
  /// (matériel déduit du câblage, maillage 3D).
  int revision = 0;
  Materiel? _materiel;

  /// Matériel déduit du câblage, recalculé seulement après une modification.
  Materiel get materiel => _materiel ??= deduireMateriel(layout, def, topo);

  /// V4.6 : état d'exécution (non enregistré) des détecteurs, cantons et feux.
  final Occupation occupation = Occupation();
  final Map<String, CouleurFeu> couleursFeux = {};
  final Set<String> passagesFermes = {}; // V5.4, non enregistré

  /// V5 : suivi des trains (conservé quand on change d'onglet).
  final SuiviTrains suivi = SuiviTrains();

  /// Incrémenté quand un train bouge : seules les vues des trains se redessinent.
  final ValueNotifier<int> trainsChange = ValueNotifier(0);

  /// Train en attente d'un toucher sur le plan pour être placé.
  final ValueNotifier<String?> placement = ValueNotifier(null);

  PlanVoie? _voie;
  int _voieRevision = -1;

  /// Parcours de la voie, reconstruit après une modification du plan.
  PlanVoie get planVoie {
    if (_voie == null || _voieRevision != revision || !identical(_voie!.layout, layout)) {
      _voie = PlanVoie(layout, def, topo);
      _voieRevision = revision;
    }
    return _voie!;
  }

  /// Détecteur (posé ou rail détecteur) sous le doigt.
  String? detecteurSous(Offset monde) {
    String? best;
    var bestD = 20 / scale;
    for (final (id, _) in detecteursDisponibles()) {
      final p = planVoie.pointIls(id);
      final q = p == null ? null : planVoie.pose(p);
      if (q == null) continue;
      final d = (q.offset - monde).distance;
      if (d < bestD) {
        bestD = d;
        best = id;
      }
    }
    return best;
  }

  /// Point de voie sous le doigt (placement d'un train).
  PointVoie? pointVoieSous(Offset monde, {Set<String>? parmi}) {
    PointVoie? best;
    var bestD = kLargeurBallast / 2 + 12 / scale;
    for (final r in layout.rails) {
      if (parmi != null && !parmi.contains(r.id)) continue;
      final d = def(r.defId);
      final local = Pose.worldToLocal(monde, r.pose);
      if (local.distance > d.rayonEnglobant + bestD) continue;
      final actifs = cheminsActifs(r, d);
      for (var i = 0; i < d.chemins.length; i++) {
        var (dist, t) = d.chemins[i].geom.nearest(local);
        // Aiguillage : à égalité, le chemin actuellement ouvert.
        if (d.etats.isNotEmpty && !actifs.contains(i)) dist += 1;
        if (dist < bestD) {
          bestD = dist;
          best = PointVoie(r.id, i, t);
        }
      }
    }
    return best;
  }

  /// Redessine les vues sans modifier le plan.
  void rafraichir() => notifyListeners();

  /// Modification enregistrée mais hors de l'historique (cases à cocher).
  void noter(void Function() modification) {
    modification();
    layout.modifie = DateTime.now();
    notifyListeners();
    onModifie?.call();
  }

  /// V4 : ligne (section alimentée) mise en avant en simulation ; les autres
  /// sont estompées. Null : tout le réseau. Réglage d'affichage, non enregistré.
  String? ligneIsolee;

  /// Met une ligne en avant ; la même ligne à nouveau (ou null) = tout voir.
  void isolerLigne(String? sectionId) {
    final v = sectionId == null ||
            !selectionLignes.value ||
            sectionId == ligneIsolee ||
            !topo.sectionsAlimentees.contains(sectionId)
        ? null
        : sectionId;
    if (v == ligneIsolee) return;
    ligneIsolee = v;
    notifyListeners();
  }

  /// Vrai si le segment ne fait pas partie de la ligne mise en avant.
  bool segmentEstompe(String cle) => ligneIsolee != null && topo.sectionParSegment[cle] != ligneIsolee;

  /// Position d'un feu à l'écran du plan (à côté de la voie).
  Offset? positionFeu(Feu f) {
    final pose = poseEmplacement(f.pos);
    return pose == null ? null : pose.offset + pose.normaleGauche * (f.aGauche ? 34.0 : -34.0);
  }

  Feu? feuSous(Offset monde) {
    for (final f in layout.automatismes.feux) {
      final p = positionFeu(f);
      if (p != null && (p - monde).distance <= 18 + 10 / scale) return f;
    }
    return null;
  }

  PassageNiveau? passageSous(Offset monde) {
    for (final x in layout.automatismes.passages) {
      final p = positionMarqueur(x);
      if (p != null && (p - monde).distance <= 28 + 10 / scale) return x;
    }
    return null;
  }

  /// Ligne (section alimentée) la plus proche d'un point du monde.
  String? ligneSous(Offset monde, {Set<String>? parmi}) {
    final tol = kLargeurBallast / 2 + 12 / scale;
    String? best;
    var bestD = tol;
    for (final r in layout.rails.reversed) {
      if (!(parmi?.contains(r.id) ?? estActif(r))) continue;
      final d = def(r.defId);
      final local = Pose.worldToLocal(monde, r.pose);
      if (local.distance > d.rayonEnglobant + tol) continue;
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final (dist, t) = d.chemins[pi].geom.nearest(local);
        if (dist >= bestD) continue;
        final ts = topo.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
        final sid = topo.sectionParSegment[cleSegment(r.id, pi, ts.where((x) => x < t).length)];
        if (sid == null || !topo.sectionsAlimentees.contains(sid)) continue;
        bestD = dist;
        best = sid;
      }
    }
    return best;
  }

  void _apresModification({bool enregistrer = true}) {
    layout.modifie = DateTime.now();
    topo = calculerTopologie(layout, def);
    courant = calculerCourant(layout, def, topo);
    _suivreAncrages();
    revision++;
    _materiel = null;
    if (ligneIsolee != null && !topo.sectionsAlimentees.contains(ligneIsolee)) ligneIsolee = null;
    notifyListeners();
    if (enregistrer) onModifie?.call();
  }

  void _restaurer(String s) {
    // Annuler / rétablir ne fait pas oublier les vitesses apprises.
    final appris = {for (final t in layout.trains) t.id: t.mesures};
    layout = Layout.fromJson(jsonDecode(s) as Map<String, dynamic>);
    for (final t in layout.trains) {
      final m = appris[t.id];
      if (m != null) {
        t.mesures
          ..clear()
          ..addAll(m);
      }
    }
    _defs.clear();
    selection.removeWhere((id) => rail(id) == null);
    if (selection.isEmpty) multiSelection = false;
    if (marqueurSelectionne != null && _marqueur(marqueurSelectionne!) == null) {
      marqueurSelectionne = null;
    }
    _apresModification();
  }

  void annuler() {
    _cleFusion = null;
    final s = _hist.annuler(_encoder());
    if (s != null) _restaurer(s);
  }

  void retablir() {
    _cleFusion = null;
    final s = _hist.retablir(_encoder());
    if (s != null) _restaurer(s);
  }

  String _nouvelId(String type, String prefixe, bool Function(String) existe) {
    var n = layout.compteurs[type] ?? 0;
    String id;
    do {
      n++;
      id = '$prefixe$n';
    } while (existe(id));
    layout.compteurs[type] = n;
    return id;
  }

  // ------------------------------------------------------------ vue
  void definirTaille(Size s) {
    taille = s;
    if (_premiereVue && !s.isEmpty) {
      _premiereVue = false;
      WidgetsBindingCompat.postFrame(ajusterVue);
    }
  }

  void zoomAutour(Offset focal, double facteur, {bool notifier = true}) {
    final monde = versMonde(focal);
    scale = (scale * facteur).clamp(0.03, 10.0).toDouble();
    pan = focal - monde * scale;
    if (notifier) notifyListeners();
  }

  void deplacerVue(Offset deltaEcran) {
    pan += deltaEcran;
    notifyListeners();
  }

  // ------------------------------------------------------------ avertissements
  /// Avertissement à montrer (touché dans la liste) : la vue concernée le
  /// cadre et le met en évidence.
  Alerte? alerte;
  int serieAlerte = 0, serieAlerteTraitee = 0;
  void Function(Alerte)? onAlerte; // changement d'onglet

  void montrerAlerte(Alerte a) {
    alerte = a;
    serieAlerte++;
    if (!a.surCablage) {
      niveauActif = null;
      selection.clear();
    }
    onAlerte?.call(a);
    notifyListeners();
  }

  /// Zones (mm) des éléments du plan visés par une alerte.
  List<Rect> zonesAlerte(Alerte a) {
    final res = <Rect>[];
    final alim = layout.alimentations.where((x) => x.id == a.alimentation).firstOrNull;
    final pose = alim == null ? null : poseEmplacement(alim.pos);
    if (pose != null) res.add(Rect.fromCircle(center: pose.offset, radius: 40));
    for (final r in layout.rails.where((r) => a.rails.contains(r.id))) {
      Rect? b;
      final bb = def(r.defId).bornes;
      for (final c in [bb.topLeft, bb.topRight, bb.bottomLeft, bb.bottomRight]) {
        b = etendreRect(b, Pose(c.dx, c.dy, 0).toWorld(r.pose).offset);
      }
      if (b != null) res.add(b.inflate(10));
    }
    return res;
  }

  /// Centre et zoome le plan sur une zone, avec un peu de contexte autour.
  void cadrerZone(Rect z) {
    if (taille.isEmpty) return;
    scale = math.min(taille.width / math.max(z.width * 1.6, 700), taille.height / math.max(z.height * 1.6, 450))
        .clamp(0.03, 10.0)
        .toDouble();
    centrerVue(z.center);
  }

  /// Centre la vue sur un point du monde (mm).
  void centrerVue(Offset monde) {
    pan = Offset(taille.width / 2, taille.height / 2) - monde * scale;
    notifyListeners();
  }

  void ajusterVue() {
    if (taille.isEmpty) return;
    Rect? b;
    for (final r in layout.rails) {
      final d = def(r.defId);
      final bb = d.bornes;
      for (final c in [bb.topLeft, bb.topRight, bb.bottomLeft, bb.bottomRight]) {
        b = etendreRect(b, Pose(c.dx, c.dy, 0).toWorld(r.pose).offset);
      }
    }
    for (final el in ext.elementsPoses(layout.addons)) {
      final r = math.max(el.type.longueur, el.type.largeur) / 2;
      b = etendreRect(b, el.position - Offset(r, r));
      b = etendreRect(b, el.position + Offset(r, r));
    }
    for (final s in layout.support) {
      b = etendreRect(b, Offset(s.x, s.y));
      b = etendreRect(b, Offset(s.x + s.largeur, s.y + s.hauteur));
    }
    if (b == null || (b.width < 1 && b.height < 1)) {
      scale = 0.4;
      pan = const Offset(40, 40);
    } else {
      final sx = (taille.width - 80) / math.max(b.width, 1.0);
      final sy = (taille.height - 80) / math.max(b.height, 1.0);
      scale = math.min(sx, sy).clamp(0.03, 10.0).toDouble();
      pan = Offset(taille.width / 2, taille.height / 2) - b.center * scale;
    }
    notifyListeners();
  }

  void changerMode(ModeEdition m) {
    _abandonnerMesure();
    mesureChoisie = null;
    mode = m;
    marqueurSelectionne = null;
    _element = null;
    if (m != ModeEdition.selection && m != ModeEdition.vue) {
      selection.clear();
      multiSelection = false;
    }
    notifyListeners();
  }

  void basculerCourant() {
    afficherCourant = !afficherCourant;
    notifyListeners();
  }

  void basculerAimantation() {
    snapActif = !snapActif;
    notifyListeners();
  }

  void suspendreAimantation(bool v) {
    if (snapSuspendu == v) return;
    snapSuspendu = v;
    notifyListeners();
  }

  void basculerRepere() {
    repereOrigine = !repereOrigine;
    notifyListeners();
  }

  void changerNiveauActif(int? n) {
    niveauActif = n;
    selection.removeWhere((id) {
      final r = rail(id);
      return r == null || !estActif(r);
    });
    notifyListeners();
  }

  void toutDeselectionner() {
    selection.clear();
    multiSelection = false;
    marqueurSelectionne = null;
    _element = null;
    notifyListeners();
  }

  void selectionnerTout() {
    if (mode != ModeEdition.selection) mode = ModeEdition.selection;
    selection
      ..clear()
      ..addAll(layout.rails.where(estActif).map((r) => r.id));
    multiSelection = selection.length > 1;
    marqueurSelectionne = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ hit-test
  RailInstance? railSous(Offset monde) {
    final tol = kLargeurBallast / 2 + 10 / scale;
    RailInstance? best;
    var bestD = tol;
    for (final r in layout.rails.reversed) {
      if (!estActif(r)) continue;
      final d = def(r.defId);
      final local = Pose.worldToLocal(monde, r.pose);
      if (local.distance > d.rayonEnglobant + tol) continue;
      for (final ch in d.chemins) {
        final (dist, _) = ch.geom.nearest(local);
        if (dist < bestD) {
          bestD = dist;
          best = r;
        }
      }
    }
    return best;
  }

  /// Aiguillage ou plaque tournante le plus proche d'un point du monde (appui
  /// long en simulation) : on privilégie l'appareil sur les rails voisins.
  RailInstance? appareilSous(Offset monde, {Set<String>? parmi}) {
    final tol = kLargeurBallast / 2 + 14 / scale;
    RailInstance? best;
    var bestD = tol;
    for (final r in layout.rails.reversed) {
      if (!(parmi?.contains(r.id) ?? estActif(r))) continue;
      final d = def(r.defId);
      if (!d.estAiguillage && !d.estPlaque) continue;
      final local = Pose.worldToLocal(monde, r.pose);
      if (local.distance > d.rayonEnglobant + tol) continue;
      final pl = d.plaque;
      if (pl != null && (local - pl.centre).distance <= pl.rayonFosse) {
        // Toute la surface de la fosse compte pour une plaque tournante.
        if (bestD > 0.5) {
          bestD = 0.5;
          best = r;
        }
        continue;
      }
      for (final ch in d.chemins) {
        final (dist, _) = ch.geom.nearest(local);
        if (dist < bestD) {
          bestD = dist;
          best = r;
        }
      }
    }
    return best;
  }

  Pose? poseEmplacement(Emplacement e) {
    final r = rail(e.rail);
    if (r == null) return null;
    final d = def(r.defId);
    if (e.connecteur != null) {
      if (e.connecteur! >= d.connecteurs.length) return null;
      return d.connecteurs[e.connecteur!].pose.toWorld(r.pose);
    }
    if (e.chemin == null || e.chemin! >= d.chemins.length || e.t == null) {
      return null;
    }
    return d.chemins[e.chemin!].geom.poseAt(e.t!).toWorld(r.pose);
  }

  bool memeEmplacement(Emplacement a, Emplacement b) {
    if (a.surJonction && b.surJonction) {
      final ka = cleConn(a.rail, a.connecteur!);
      final kb = cleConn(b.rail, b.connecteur!);
      return ka == kb || topo.partenaire[ka]?.cle == kb;
    }
    if (!a.surJonction && !b.surJonction) {
      return a.rail == b.rail &&
          a.chemin == b.chemin &&
          ((a.t ?? 0) - (b.t ?? 0)).abs() < 2;
    }
    return false;
  }

  /// Emplacement le plus proche pour un marqueur.
  Emplacement? emplacementPres(Offset monde, {required bool pourCoupure}) {
    final tolConn = 16 / scale;
    final tolRail = kLargeurBallast / 2 + 12 / scale;
    Emplacement? best;
    var bestD = tolConn;
    for (final r in layout.rails) {
      if (!estActif(r)) continue;
      final d = def(r.defId);
      for (final c in d.connecteurs) {
        if (pourCoupure && topo.partenaire[cleConn(r.id, c.id)] == null) continue;
        final p = c.pose.toWorld(r.pose).offset;
        final dd = (p - monde).distance;
        if (dd < bestD) {
          bestD = dd;
          best = Emplacement.jonction(r.id, c.id);
        }
      }
    }
    if (best != null) return best;
    bestD = tolRail;
    RailInstance? br;
    int? bch;
    double bt = 0;
    for (final r in layout.rails) {
      if (!estActif(r)) continue;
      final d = def(r.defId);
      final local = Pose.worldToLocal(monde, r.pose);
      if (local.distance > d.rayonEnglobant + tolRail) continue;
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final (dist, t) = d.chemins[pi].geom.nearest(local);
        if (dist < bestD) {
          bestD = dist;
          br = r;
          bch = pi;
          bt = t;
        }
      }
    }
    if (br == null || bch == null) return null;
    final ch = def(br.defId).chemins[bch];
    final len = ch.geom.length;
    const marge = 3.0;
    if (bt < marge) {
      if (!pourCoupure || topo.partenaire[cleConn(br.id, ch.de)] != null) {
        return Emplacement.jonction(br.id, ch.de);
      }
      bt = marge;
    } else if (bt > len - marge) {
      if (ch.vers >= 0 &&
          (!pourCoupure || topo.partenaire[cleConn(br.id, ch.vers)] != null)) {
        return Emplacement.jonction(br.id, ch.vers);
      }
      bt = len - marge;
    }
    return Emplacement.surRail(br.id, bch, (bt * 10).round() / 10);
  }

  Object? _marqueur(String id) {
    for (final c in layout.coupures) {
      if (c.id == id) return c;
    }
    for (final a in layout.alimentations) {
      if (a.id == id) return a;
    }
    final au = layout.automatismes;
    for (final f in au.feux) {
      if (f.id == id) return f;
    }
    for (final g in au.gares) {
      if (g.id == id) return g;
    }
    return au.point(id) ?? au.passage(id);
  }

  Feu? get feuSelectionne {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is Feu ? m : null;
  }

  Gare? get gareSelectionnee {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is Gare ? m : null;
  }

  PointDetecteur? get pointSelectionne {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is PointDetecteur ? m : null;
  }

  PassageNiveau? get passageSelectionne {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is PassageNiveau ? m : null;
  }

  /// Détecteurs utilisables : rails de détection et détecteurs posés (id, nom).
  List<(String, String)> detecteursDisponibles() => [
        for (final r in layout.rails)
          if (def(r.defId).capteur != null) (r.id, 'Rail ${r.id}'),
        for (final d in layout.automatismes.points) (d.id, d.nom),
      ];

  /// Section alimentée qui porte cet emplacement (null : aucune).
  String? sectionDe(Emplacement e) {
    final r = rail(e.rail);
    if (r == null) return null;
    final d = def(r.defId);
    int? chemin;
    var t = e.t ?? 0;
    if (e.surJonction) {
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        if (ch.de == e.connecteur) {
          chemin = pi;
          t = 0;
          break;
        }
        if (ch.vers == e.connecteur) {
          chemin = pi;
          t = ch.geom.length;
          break;
        }
      }
    } else {
      chemin = e.chemin;
    }
    if (chemin == null) return null;
    final ts = topo.coupuresParChemin[cleChemin(r.id, chemin)] ?? const <double>[];
    final sid = topo.sectionParSegment[cleSegment(r.id, chemin, ts.where((x) => x < t).length)];
    return sid != null && topo.sectionsAlimentees.contains(sid) ? sid : null;
  }

  /// Position (monde) du symbole d'un marqueur d'automatisme.
  Offset? positionMarqueur(Object m) {
    if (m is Feu) return positionFeu(m);
    final e = m is Gare
        ? m.pos
        : (m is PointDetecteur ? m.pos : (m is PassageNiveau ? m.pos : null));
    return e == null ? null : poseEmplacement(e)?.offset;
  }

  /// Retire un feu, une gare ou un détecteur posé (et son composant de câblage).
  void retirerAutomatisme(String id) => _commit(() {
        _retirerAuto(id);
        if (marqueurSelectionne == id) marqueurSelectionne = null;
      });

  void _retirerAuto(String id) {
    final a = layout.automatismes;
    a.feux.removeWhere((x) => x.id == id);
    a.gares.removeWhere((x) => x.id == id);
    a.points.removeWhere((x) => x.id == id);
    a.passages.removeWhere((x) => x.id == id);
    final comps = {
      for (final k in layout.cablage.composants)
        if ((k.type == 'feu_tricolore' && k.params['feu'] == id) ||
            ((k.type == 'detecteur_point' || k.type == 'ky035') && k.params['detecteur'] == id) ||
            (k.type == 'passage_niveau' && k.params['passage'] == id))
          k.id
    };
    layout.cablage.composants.removeWhere((k) => comps.contains(k.id));
    layout.cablage.fils.removeWhere((w) => comps.contains(w.a.element) || comps.contains(w.b.element));
  }

  void modifierAutomatisme(void Function() f) => _commit(f);

  /// Change le type de capteur : l'ancien composant et ses fils sont retirés.
  void choisirCapteur(PointDetecteur d, bool hall) => _commit(() {
        d.hall = hall;
        final comps = {
          for (final k in layout.cablage.composants)
            if (k.type == (hall ? 'detecteur_point' : 'ky035') && k.params['detecteur'] == d.id) k.id
        };
        layout.cablage.composants.removeWhere((k) => comps.contains(k.id));
        layout.cablage.fils.removeWhere((w) => comps.contains(w.a.element) || comps.contains(w.b.element));
      });

  Coupure? get coupureSelectionnee {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is Coupure ? m : null;
  }

  Alimentation? get alimentationSelectionnee {
    final m = marqueurSelectionne == null ? null : _marqueur(marqueurSelectionne!);
    return m is Alimentation ? m : null;
  }

  String? marqueurSous(Offset monde) {
    final tol = 18 / scale;
    String? best;
    var bestD = tol;
    void tester(String id, Emplacement e) {
      final r = rail(e.rail);
      if (r == null || !estActif(r)) return;
      final p = poseEmplacement(e);
      if (p == null) return;
      final dd = (p.offset - monde).distance;
      if (dd < bestD) {
        bestD = dd;
        best = id;
      }
    }

    for (final c in layout.coupures) {
      tester(c.id, c.pos);
    }
    for (final a in layout.alimentations) {
      tester(a.id, a.pos);
    }
    final au = layout.automatismes;
    void testerPos(String id, Object m) {
      final p = positionMarqueur(m);
      if (p == null) return;
      final dd = (p - monde).distance;
      if (dd < bestD) {
        bestD = dd;
        best = id;
      }
    }

    for (final f in au.feux) {
      testerPos(f.id, f);
    }
    for (final g in au.gares) {
      testerPos(g.id, g);
    }
    for (final d in au.points) {
      testerPos(d.id, d);
    }
    for (final x in au.passages) {
      testerPos(x.id, x);
    }
    return best;
  }

  // ------------------------------------------------------------ sélection
  /// Points échantillonnés (monde) des chemins d'un rail, tous les [pas] mm.
  List<Offset> _points(RailInstance r, {double pas = 20}) {
    final d = def(r.defId);
    final pts = <Offset>[];
    for (final ch in d.chemins) {
      final g = ch.geom;
      final n = math.max(1, (g.length / pas).ceil());
      for (var i = 0; i <= n; i++) {
        pts.add(g.poseAt(g.length * i / n).toWorld(r.pose).offset);
      }
    }
    return pts;
  }

  /// Rectangle englobant (monde) de rails.
  Rect? bornesRails(Iterable<String> ids) {
    Rect? b;
    for (final id in ids) {
      final r = rail(id);
      if (r == null) continue;
      for (final p in _points(r)) {
        b = etendreRect(b, p);
      }
    }
    return b;
  }

  /// Centre du groupe = centre de son rectangle englobant.
  Offset centreSelection([Set<String>? ids]) =>
      bornesRails(ids ?? selection)?.center ?? Offset.zero;

  /// Point de référence des transformations : origine du rail seul (si
  /// repère « origine ») ou centre du groupe.
  Offset pivotSelection() {
    if (selection.length == 1 && repereOrigine) {
      final r = rail(selection.first);
      if (r != null) return Offset(r.x, r.y);
    }
    return centreSelection();
  }

  RailInstance? get railAncre => selection.isEmpty ? null : rail(selection.first);

  PositionSel? positionSelection() {
    final a = railAncre;
    if (a == null) return null;
    final seul = selection.length == 1 && repereOrigine;
    final p = pivotSelection();
    return PositionSel(p.dx, p.dy, a.cap, !seul);
  }

  /// Position écran de la poignée de rotation (ou null).
  Offset? positionPoignee() {
    if (mode != ModeEdition.selection || selection.isEmpty) return null;
    final b = bornesRails(selection);
    if (b == null) return null;
    final centre = b.center;
    final rayon = math.max(b.width, b.height) / 2;
    final ce = versEcran(centre);
    return ce + Offset(0, -(math.max(rayon * scale, 24.0) + 36));
  }

  void _selectionnerRectangle(Rect ecran, bool contenu, bool ajouter) {
    final a = versMonde(ecran.topLeft), b = versMonde(ecran.bottomRight);
    final rm = Rect.fromPoints(a, b);
    if (!ajouter) selection.clear();
    for (final r in layout.rails) {
      if (!estActif(r)) continue;
      final pts = _points(r, pas: 10);
      final dedans = contenu ? pts.every(rm.contains) : pts.any(rm.contains);
      if (dedans) selection.add(r.id);
    }
    marqueurSelectionne = null;
    if (selection.length > 1) multiSelection = true;
    if (selection.isEmpty) multiSelection = false;
  }

  // ------------------------------------------------------------ gestes
  _Geste _geste = _Geste.aucun;
  String? _snapshotGeste;
  bool _gesteModifie = false;
  double _echellePrec = 1.0;
  Map<String, Pose> _posesDepart = {};
  List<_ConnLibre> _libresMobiles = [];
  List<_ConnLibre> _libresFixes = [];
  Offset _departMonde = Offset.zero;
  Offset _centreRot = Offset.zero;
  double _angleDepart = 0;
  Offset _rectDepart = Offset.zero;
  Offset _rectFin = Offset.zero;
  bool _rectAjout = false;
  int _pointeurs = 0;
  bool _multiVu = false;

  void pointeurBas() {
    _pointeurs++;
    if (_pointeurs >= 2) _multiVu = true;
  }

  void pointeurHaut() {
    _pointeurs = math.max(0, _pointeurs - 1);
    if (_pointeurs == 0) _multiVu = false;
  }

  /// [ajout] : Maj ou Ctrl maintenu (souris / clavier).
  void debutGeste(Offset ecran, int nbPointeurs, {bool ajout = false}) {
    _gesteModifie = false;
    _echellePrec = 1.0;
    _snapshotGeste = null;
    _cleFusion = null;
    final monde = versMonde(ecran);
    if (nbPointeurs >= 2) {
      final r = railSous(monde);
      if (mode == ModeEdition.selection && r != null && selection.contains(r.id)) {
        _snapshotGeste = _encoder();
      _memoriserAncrages();
        _preparerTransformation(Set.of(selection), centreSelection());
        _geste = _Geste.rotationDoigts;
      } else {
        _geste = _Geste.zoom;
      }
      return;
    }
    if (_multiVu || mode == ModeEdition.vue) {
      _geste = _Geste.pan;
      return;
    }
    if (mode == ModeEdition.selection) {
      final h = positionPoignee();
      if (h != null && (h - ecran).distance < 28) {
        _snapshotGeste = _encoder();
      _memoriserAncrages();
        _preparerTransformation(Set.of(selection), centreSelection());
        _angleDepart = _angleEcran(ecran);
        _geste = _Geste.rotation;
        return;
      }
      final el = ajout || multiSelection ? null : elementSous(monde);
      if (el != null) {
        _choisirElement(el.cle);
        _snapshotGeste = _encoder();
        _memoriserAncrages();
        _decalageElement = el.position - monde;
        _geste = _Geste.element;
        notifyListeners();
        return;
      }
      _element = null;
      final r = railSous(monde);
      if (r != null) {
        if (!selection.contains(r.id)) {
          if (!(ajout || multiSelection)) selection.clear();
          selection.add(r.id);
        }
        marqueurSelectionne = null;
        _snapshotGeste = _encoder();
      _memoriserAncrages();
        _preparerTransformation(Set.of(selection), centreSelection());
        _departMonde = monde;
        _geste = _Geste.deplacement;
        notifyListeners();
        return;
      }
      // Zone vide : rectangle de sélection.
      _rectDepart = ecran;
      _rectFin = ecran;
      _rectAjout = ajout || multiSelection;
      rectSelection = Rect.fromPoints(ecran, ecran);
      _geste = _Geste.rectangle;
      notifyListeners();
      return;
    }
    if (mode == ModeEdition.mesure) {
      _debutMesure(posAppui ?? ecran);
      return;
    }
    final m = marqueurSous(monde);
    if (m != null) {
      marqueurSelectionne = m;
      _snapshotGeste = _encoder();
      _memoriserAncrages();
      _geste = _Geste.marqueur;
      notifyListeners();
      return;
    }
    _geste = _Geste.pan;
  }

  void majGeste(ScaleUpdateDetails d) {
    final ecran = d.localFocalPoint;
    if (d.pointerCount >= 2 && (_geste == _Geste.rectangle || _geste == _Geste.pan || _geste == _Geste.mesure)) {
      if (_geste == _Geste.mesure && _mesureNeuve) supprimerMesure();
      // Deuxième doigt posé en cours de geste : zoom / déplacement de la vue.
      rectSelection = null;
      _geste = _Geste.zoom;
      _echellePrec = d.scale <= 0 ? 1.0 : d.scale;
    }
    switch (_geste) {
      case _Geste.pan:
        pan += d.focalPointDelta;
      case _Geste.zoom:
        pan += d.focalPointDelta;
        if (d.scale > 0) {
          final f = d.scale / _echellePrec;
          _echellePrec = d.scale;
          zoomAutour(ecran, f, notifier: false);
        }
      case _Geste.deplacement:
        _appliquerTranslation(versMonde(ecran) - _departMonde);
        _gesteModifie = true;
      case _Geste.rotation:
        _appliquerRotation((_angleEcran(ecran) - _angleDepart) / kDegToRad);
        _gesteModifie = true;
      case _Geste.rotationDoigts:
        _appliquerRotation(d.rotation / kDegToRad);
        _gesteModifie = true;
      case _Geste.marqueur:
        _deplacerMarqueur(versMonde(ecran));
      case _Geste.element:
        final el = elementSelectionne;
        if (el == null) return;
        el.placer(versMonde(ecran) + _decalageElement);
        if (aimantation) {
          final a = ext.accroche(el, ext.elementsPoses(layout.addons), 24 / scale);
          if (a != null) el.placer(a.$1, a.$2);
        }
        _gesteModifie = true;
      case _Geste.rectangle:
        _rectFin = ecran;
        rectSelection = Rect.fromPoints(_rectDepart, ecran);
      case _Geste.mesure:
        final mes = mesureChoisie;
        if (mes == null) return;
        final p = accrocherMesure(versMonde(ecran));
        if (_boutA) {
          mes.a = p;
        } else {
          mes.b = p;
        }
      case _Geste.aucun:
        return;
    }
    notifyListeners();
  }

  void finGeste() {
    final g = _geste;
    _geste = _Geste.aucun;
    snapIndicateur = null;
    if (g == _Geste.mesure) {
      final mes = mesureChoisie;
      if (mes != null && _mesureNeuve && mes.longueur * scale < 6) supprimerMesure();
      _mesureNeuve = false;
      notifyListeners();
      return;
    }
    if (g == _Geste.rectangle) {
      final r = rectSelection;
      rectSelection = null;
      if (r != null && (r.width > 4 || r.height > 4)) {
        // Gauche -> droite : rails entièrement contenus ; droite -> gauche : touchés.
        final contenu = _rectFin.dx >= _rectDepart.dx;
        _selectionnerRectangle(r, contenu, _rectAjout);
      }
      notifyListeners();
      return;
    }
    final modifiant = g == _Geste.deplacement ||
        g == _Geste.rotation ||
        g == _Geste.rotationDoigts ||
        g == _Geste.marqueur ||
        g == _Geste.element;
    if (modifiant && _gesteModifie && _snapshotGeste != null) {
      _hist.push(_snapshotGeste!);
      _cleFusion = null;
      _apresModification();
    } else {
      notifyListeners();
    }
    _snapshotGeste = null;
  }

  double _angleEcran(Offset ecran) {
    final c = versEcran(_centreRot);
    return math.atan2(ecran.dy - c.dy, ecran.dx - c.dx);
  }

  void _preparerTransformation(Set<String> ids, Offset centre) {
    _posesDepart = {};
    for (final id in ids) {
      final r = rail(id);
      if (r != null) _posesDepart[id] = r.pose;
    }
    _centreRot = centre;
    _libresMobiles = [];
    _libresFixes = [];
    for (final r in layout.rails) {
      final d = def(r.defId);
      final mobile = ids.contains(r.id);
      for (final c in d.connecteurs) {
        final p = topo.partenaire[cleConn(r.id, c.id)];
        final lib = _ConnLibre(r.id, c.pose, c.pose.toWorld(r.pose), d.ecartement);
        if (mobile) {
          if (p == null || !ids.contains(p.rail)) _libresMobiles.add(lib);
        } else {
          if (p == null || ids.contains(p.rail)) _libresFixes.add(lib);
        }
      }
    }
  }

  void _appliquerTranslation(Offset delta) {
    _posesDepart.forEach((id, p0) {
      final r = rail(id);
      if (r == null) return;
      r.x = p0.x + delta.dx;
      r.y = p0.y + delta.dy;
      r.cap = p0.cap;
    });
    if (aimantation) {
      _tenterSnap();
    } else {
      snapIndicateur = null;
    }
  }

  void _appliquerRotation(double deltaDeg) {
    var delta = deltaDeg;
    if (aimantation && _posesDepart.isNotEmpty) {
      final ref = _posesDepart.values.first.cap + delta;
      final m = (ref / 15).round() * 15.0;
      if ((ref - m).abs() < 4) delta += m - ref;
    }
    _posesDepart.forEach((id, p0) {
      final r = rail(id);
      if (r == null) return;
      final rel = rotateOffset(Offset(p0.x, p0.y) - _centreRot, delta);
      r.x = _centreRot.dx + rel.dx;
      r.y = _centreRot.dy + rel.dy;
      r.cap = normDeg(p0.cap + delta);
    });
    snapIndicateur = null;
  }

  /// Aimantation : le connecteur libre mobile le plus proche d'un connecteur
  /// libre fixe (24 px à l'écran, 20° de tolérance) est aligné exactement.
  void _tenterSnap() {
    final seuil = 24 / scale;
    var bestD = seuil;
    Pose? bm;
    Pose? bf;
    for (final m in _libresMobiles) {
      final r = rail(m.rail);
      if (r == null) continue;
      final wm = m.local.toWorld(r.pose);
      for (final f in _libresFixes) {
        if (m.ecartement != f.ecartement) continue;
        final dd = (wm.offset - f.monde.offset).distance;
        if (dd >= bestD) continue;
        if (diffDeg(wm.cap, f.monde.cap + 180).abs() > 20) continue;
        bestD = dd;
        bm = wm;
        bf = f.monde;
      }
    }
    if (bm == null || bf == null) {
      snapIndicateur = null;
      return;
    }
    final delta = diffDeg(bf.cap + 180, bm.cap);
    final pivot = bm.offset;
    final cible = bf.offset;
    for (final id in _posesDepart.keys) {
      final r = rail(id);
      if (r == null) continue;
      final rel = rotateOffset(Offset(r.x, r.y) - pivot, delta);
      r.x = cible.dx + rel.dx;
      r.y = cible.dy + rel.dy;
      r.cap = normDeg(r.cap + delta);
    }
    snapIndicateur = cible;
  }

  /// Tap : sélection simple ; en multi-sélection (ou Maj/Ctrl) : ajout / retrait.
  void tap(Offset ecran, {bool ajout = false}) {
    final monde = versMonde(ecran);
    if (mode == ModeEdition.vue) return;
    if (mode == ModeEdition.mesure) {
      _toucherMesure(ecran);
      return;
    }
    final m = marqueurSous(monde);
    if (m != null && mode != ModeEdition.selection) {
      marqueurSelectionne = m;
      selection.clear();
      multiSelection = false;
      notifyListeners();
      return;
    }
    if (mode == ModeEdition.selection) {
      final el = ajout || multiSelection ? null : elementSous(monde);
      if (el != null) {
        _choisirElement(el.cle);
        notifyListeners();
        return;
      }
      _element = null;
      final r = railSous(monde);
      marqueurSelectionne = null;
      if (ajout || multiSelection) {
        if (r != null) {
          if (!selection.remove(r.id)) selection.add(r.id);
          multiSelection = selection.isNotEmpty;
        } else if (!ajout) {
          selection.clear();
          multiSelection = false;
        }
      } else {
        if (r == null && m != null) {
          marqueurSelectionne = m;
          selection.clear();
        } else {
          selection.clear();
          if (r != null) selection.add(r.id);
        }
      }
      notifyListeners();
    } else {
      _placerMarqueur(monde);
    }
  }

  /// Appui long sur un rail : démarre la multi-sélection et l'y ajoute.
  void appuiLong(Offset ecran) {
    if (mode != ModeEdition.selection) return;
    final r = railSous(versMonde(ecran));
    if (r == null) return;
    marqueurSelectionne = null;
    multiSelection = true;
    selection.add(r.id);
    notifyListeners();
  }

  void quitterMultiSelection() {
    multiSelection = false;
    if (selection.length > 1) {
      final a = selection.first;
      selection
        ..clear()
        ..add(a);
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ édition rails
  void ajouterPiece(TrackDef d, {Offset? monde}) {
    var cible = monde == null ? _connecteurLibreSelection() : null;
    // V5.3 : pas d'accrochage entre HO et HOe.
    if (cible != null && def(cible.$1.defId).ecartement != d.ecartement) cible = null;
    _commit(() {
      final r = RailInstance(
        id: _nouvelId('rail', 'R', (id) => rail(id) != null),
        defId: d.id,
        niveau: niveauActif ?? layout.niveaux.first.id,
        commande: d.estAiguillage ? Commande() : null,
      );
      layout.rails.add(r);
      if (cible != null) {
        final (fr, fc) = cible!;
        final f = def(fr.defId).connecteurs[fc].pose.toWorld(fr.pose);
        final c0 = d.connecteurs.first.pose;
        final cap = normDeg(f.cap + 180 - c0.cap);
        final rot = rotateOffset(c0.offset, cap);
        r
          ..x = f.x - rot.dx
          ..y = f.y - rot.dy
          ..cap = cap
          ..niveau = fr.niveau;
        final z = altitudeConnecteur(layout, fr, fc);
        if ((z - niveauDe(r.niveau).altitude).abs() > 0.01) {
          for (final c in d.connecteurs) {
            r.altitudes[c.id] = z;
          }
        }
      } else {
        final pos = monde ?? versMonde(Offset(taille.width / 2, taille.height / 2));
        final c = d.centreLocal;
        r
          ..x = pos.dx - c.dx
          ..y = pos.dy - c.dy;
        if (aimantation) {
          _preparerTransformation({r.id}, pos);
          _tenterSnap();
        }
        snapIndicateur = null;
      }
      selection
        ..clear()
        ..add(r.id);
      multiSelection = false;
      marqueurSelectionne = null;
    });
  }

  /// Si un seul rail est sélectionné : son connecteur libre d'indice le plus élevé.
  (RailInstance, int)? _connecteurLibreSelection() {
    if (selection.length != 1) return null;
    final r = rail(selection.first);
    if (r == null) return null;
    final d = def(r.defId);
    for (var i = d.connecteurs.length - 1; i >= 0; i--) {
      if (topo.partenaire[cleConn(r.id, d.connecteurs[i].id)] == null) {
        return (r, d.connecteurs[i].id);
      }
    }
    return null;
  }

  void supprimer() {
    if (mode == ModeEdition.mesure) {
      supprimerMesure();
      return;
    }
    final m = marqueurSelectionne;
    if (m != null) {
      _commit(() {
        layout.coupures.removeWhere((c) => c.id == m);
        layout.alimentations.removeWhere((a) => a.id == m);
        _retirerAuto(m);
        marqueurSelectionne = null;
      });
      return;
    }
    if (elementSelectionne != null) {
      _modifierElement((el) => ext.supprimerElement(layout.addons, el));
      _element = null;
      notifyListeners();
      return;
    }
    if (selection.isEmpty) return;
    final ids = Set.of(selection);
    _commit(() {
      layout.rails.removeWhere((r) => ids.contains(r.id));
      layout.coupures.removeWhere((c) => ids.contains(c.pos.rail));
      layout.alimentations.removeWhere((a) => ids.contains(a.pos.rail));
      final au = layout.automatismes;
      for (final id in [
        for (final f in au.feux) if (ids.contains(f.pos.rail)) f.id,
        for (final g in au.gares) if (ids.contains(g.pos.rail)) g.id,
        for (final d in au.points) if (ids.contains(d.pos.rail)) d.id,
        for (final x in au.passages) if (ids.contains(x.pos.rail)) x.id,
      ]) {
        _retirerAuto(id);
      }
      selection.clear();
      multiSelection = false;
    });
  }

  void _transformer(Offset pivot, double deg, Offset translation) {
    for (final id in selection) {
      final r = rail(id);
      if (r == null) continue;
      final rel = rotateOffset(Offset(r.x, r.y) - pivot, deg);
      r
        ..x = pivot.dx + rel.dx + translation.dx
        ..y = pivot.dy + rel.dy + translation.dy
        ..cap = normDeg(r.cap + deg);
    }
  }

  /// Rotation de la sélection autour de son point de référence
  /// (centre du groupe, ou origine d'un rail seul en repère « origine »).
  void tournerSelection(double deg) {
    if (elementSelectionne != null) {
      _modifierElement((el) => el.placer(el.position, el.cap + deg), fusion: 'rotation');
      return;
    }
    if (selection.isEmpty) return;
    _commit(() => _transformer(pivotSelection(), deg, Offset.zero),
        fusion: 'rotation');
  }

  /// Décalage fin de la sélection (mm), sans aimantation.
  void decalerSelection(double dx, double dy) {
    if (elementSelectionne != null) {
      _modifierElement((el) => el.placer(el.position + Offset(dx, dy)), fusion: 'decalage');
      return;
    }
    if (selection.isEmpty) return;
    _commit(() => _transformer(Offset.zero, 0, Offset(dx, dy)), fusion: 'decalage');
  }

  /// Place la sélection : point de référence en (x, y), angle du rail
  /// d'ancrage = [angle]. Les valeurs nulles sont conservées.
  void placerSelection({double? x, double? y, double? angle}) {
    final p = positionSelection();
    if (p == null) return;
    final pivot = pivotSelection();
    final dDeg = angle == null ? 0.0 : diffDeg(angle, p.angle);
    final t = Offset((x ?? p.x) - p.x, (y ?? p.y) - p.y);
    if (dDeg.abs() < 1e-9 && t.distance < 1e-9) return;
    _commit(() => _transformer(pivot, dDeg, t), fusion: 'placer');
  }

  /// Duplique la sélection (rails + coupures et alimentations qu'ils portent),
  /// décalée de 50 mm ; la copie devient la sélection.
  void dupliquerSelection() {
    final el = elementSelectionne;
    if (el != null) {
      final a = Registre.addon(el.addon)!;
      _commit(() {
        final n = ext.ajouterElement(layout.addons, a, el.type, el.position + const Offset(50, 50), cap: el.cap);
        _element = n.cle;
      });
      return;
    }
    if (selection.isEmpty) return;
    final ids = selection.toList();
    _commit(() {
      final correspondance = <String, String>{};
      for (final id in ids) {
        final r = rail(id);
        if (r == null) continue;
        final j = r.toJson();
        final nid = _nouvelId('rail', 'R', (x) => rail(x) != null);
        j['id'] = nid;
        j['x'] = r.x + 50;
        j['y'] = r.y + 50;
        layout.rails.add(RailInstance.fromJson(j));
        correspondance[id] = nid;
      }
      Emplacement copie(Emplacement e, String rid) => e.surJonction
          ? Emplacement.jonction(rid, e.connecteur!)
          : Emplacement.surRail(rid, e.chemin!, e.t!);
      for (final c in List<Coupure>.of(layout.coupures)) {
        final nr = correspondance[c.pos.rail];
        if (nr == null) continue;
        final id = _nouvelId('coupure', 'C', (x) => _marqueur(x) != null);
        layout.coupures.add(Coupure(id, copie(c.pos, nr), type: c.type, file: c.file));
      }
      for (final a in List<Alimentation>.of(layout.alimentations)) {
        final nr = correspondance[a.pos.rail];
        if (nr == null) continue;
        final id = _nouvelId('alimentation', 'A', (x) => _marqueur(x) != null);
        layout.alimentations.add(Alimentation(id, copie(a.pos, nr), polarite: a.polarite));
      }
      selection
        ..clear()
        ..addAll(correspondance.values);
      multiSelection = selection.length > 1;
      marqueurSelectionne = null;
    });
  }

  // --- Altitude / pente d'un rail posé (le modèle garde une altitude par
  // extrémité ; altitude et pente sont des aides de saisie). ---
  double altitudeRef(RailInstance r) => altitudeConnecteur(layout, r, 0);

  /// Pente du chemin principal (%), d'après les altitudes des extrémités.
  double penteRail(RailInstance r) {
    final d = def(r.defId);
    if (d.chemins.isEmpty) return 0;
    final ch = d.chemins.first;
    final len = ch.geom.length;
    if (len <= 0 || ch.vers < 0) return 0;
    return (altitudeConnecteur(layout, r, ch.vers) - altitudeConnecteur(layout, r, ch.de)) /
        len *
        100;
  }

  /// Altitude de c0 : null = altitude du niveau (supprime les surcharges) ;
  /// sinon toutes les extrémités sont décalées d'autant (la pente est gardée).
  void definirAltitudeRef(String id, double? v) {
    final r = rail(id);
    if (r == null) return;
    final d = def(r.defId);
    _commit(() {
      if (v == null) {
        r.altitudes.clear();
        return;
      }
      final delta = v - altitudeRef(r);
      for (final c in d.connecteurs) {
        r.altitudes[c.id] = altitudeConnecteur(layout, r, c.id) + delta;
      }
    });
  }

  /// Applique une pente (%) depuis c0 : chaque extrémité prend
  /// z0 + pente × distance (longueur du chemin depuis c0, sinon projection).
  void definirPente(String id, double pente) {
    final r = rail(id);
    if (r == null) return;
    final d = def(r.defId);
    if (d.connecteurs.length < 2) return;
    final z0 = altitudeRef(r);
    final c0 = d.connecteurs.first.pose;
    final dirEntrante = Offset(math.cos((c0.cap + 180) * kDegToRad),
        math.sin((c0.cap + 180) * kDegToRad));
    _commit(() {
      r.altitudes[0] = z0;
      for (final c in d.connecteurs.skip(1)) {
        double? dist;
        for (final ch in d.chemins) {
          if ((ch.de == 0 && ch.vers == c.id) || (ch.vers == 0 && ch.de == c.id)) {
            dist = ch.geom.length;
            break;
          }
        }
        final v = c.pose.offset - c0.offset;
        dist ??= v.dx * dirEntrante.dx + v.dy * dirEntrante.dy;
        r.altitudes[c.id] = z0 + pente / 100 * dist;
      }
    });
  }

  /// V2 : applique une modification annulable (éditeurs de câblage, blocs…).
  void appliquer(void Function() modification, {String? fusion}) =>
      _commit(modification, fusion: fusion);

  /// Position d'un aiguillage ou d'une plaque manœuvré en simulation :
  /// enregistrée avec le plan, sans étape d'annulation.
  void reglerEtatRail(String id, int etat) {
    final r = rail(id);
    if (r == null || r.etat == etat) return;
    r.etat = etat;
    _apresModification();
  }

  /// V2 : raccorde en altitude les rails sélectionnés à leurs voisins non
  /// sélectionnés. Une chaîne simple de rails (droits / courbes) entre deux
  /// voisins d'altitudes différentes devient une rampe régulière (altitude
  /// interpolée selon la longueur) ; sinon chaque extrémité raccordée prend
  /// l'altitude du voisin (le rail est décalé d'autant s'il n'a qu'un côté
  /// raccordé). Retourne le nombre de rails modifiés.
  int raccorderAltitudes() {
    final ids = selection.toList();
    if (ids.isEmpty) return 0;
    final sel = {for (final i in ids) i};
    var modifies = 0;

    double? zVoisin(RailInstance r, int conn) {
      final part = topo.partenaire[cleConn(r.id, conn)];
      if (part == null || sel.contains(part.rail)) return null;
      final v = rail(part.rail);
      return v == null ? null : altitudeConnecteur(layout, v, part.conn);
    }

    // Tentative « chaîne simple ».
    final simples = <RailInstance>[];
    for (final i in ids) {
      final r = rail(i);
      if (r == null) continue;
      final d = def(r.defId);
      if (d.connecteurs.length == 2 && d.chemins.length == 1 && d.chemins.first.vers >= 0) {
        simples.add(r);
      }
    }
    if (simples.length == ids.length && simples.length >= 1) {
      // Ordonner : extrémité de départ = rail dont un connecteur n'est pas
      // relié à un autre rail sélectionné.
      String? voisinSel(RailInstance r, int conn) {
        final part = topo.partenaire[cleConn(r.id, conn)];
        return part != null && sel.contains(part.rail) ? part.rail : null;
      }

      RailInstance? debut;
      for (final r in simples) {
        final ch = def(r.defId).chemins.first;
        if (voisinSel(r, ch.de) == null || voisinSel(r, ch.vers) == null) {
          debut = r;
          break;
        }
      }
      if (debut != null) {
        final ordre = <(RailInstance, int, int)>[]; // rail, connecteur d'entrée, de sortie
        var cur = debut;
        var entree = def(cur.defId).chemins.first.de;
        if (voisinSel(cur, entree) != null) entree = def(cur.defId).chemins.first.vers;
        final vus = <String>{};
        while (vus.add(cur.id)) {
          final ch = def(cur.defId).chemins.first;
          final sortie = entree == ch.de ? ch.vers : ch.de;
          ordre.add((cur, entree, sortie));
          final part = topo.partenaire[cleConn(cur.id, sortie)];
          if (part == null || !sel.contains(part.rail)) break;
          final suivant = rail(part.rail);
          if (suivant == null || vus.contains(suivant.id)) break;
          cur = suivant;
          entree = part.conn;
        }
        if (ordre.length == ids.length) {
          final z0 = zVoisin(ordre.first.$1, ordre.first.$2);
          final z1 = zVoisin(ordre.last.$1, ordre.last.$3);
          final za = z0 ?? z1, zb = z1 ?? z0;
          if (za == null || zb == null) return 0;
          var total = 0.0;
          for (final o in ordre) {
            total += def(o.$1.defId).chemins.first.geom.length;
          }
          _commit(() {
            var cum = 0.0;
            for (final o in ordre) {
              final l = def(o.$1.defId).chemins.first.geom.length;
              final f0 = total <= 0 ? 0.0 : cum / total;
              cum += l;
              final f1 = total <= 0 ? 1.0 : cum / total;
              o.$1.altitudes[o.$2] = za + (zb - za) * f0;
              o.$1.altitudes[o.$3] = za + (zb - za) * f1;
              modifies++;
            }
          });
          return modifies;
        }
      }
    }

    // Cas général : chaque extrémité raccordée prend l'altitude du voisin.
    _commit(() {
      for (final i in ids) {
        final r = rail(i);
        if (r == null) continue;
        final d = def(r.defId);
        final cibles = <int, double>{};
        for (final cn in d.connecteurs) {
          final z = zVoisin(r, cn.id);
          if (z != null) cibles[cn.id] = z;
        }
        if (cibles.isEmpty) continue;
        if (cibles.length == 1) {
          final e = cibles.entries.first;
          final delta = e.value - altitudeConnecteur(layout, r, e.key);
          for (final cn in d.connecteurs) {
            r.altitudes[cn.id] = altitudeConnecteur(layout, r, cn.id) + delta;
          }
        } else {
          cibles.forEach((k, z) => r.altitudes[k] = z);
        }
        modifies++;
      }
    });
    return modifies;
  }

  /// Plaque tournante : rotation indexée d'un cran (+1 / -1).
  void tournerPlaque(String id, int sens) {
    final r = rail(id);
    if (r == null) return;
    final d = def(r.defId);
    final n = d.etats.length;
    if (n < 2) return;
    final e = (etatEffectif(r, d) + sens) % n;
    modifierRails([id], (x) => x.etat = e < 0 ? e + n : e);
  }

  /// Retourne un rail : l'extrémité suivante prend la place de celle qui est
  /// accrochée (courbe gauche -> droite, aiguillage tourné, etc.).
  /// Sans connexion : rotation de 180°.
  void retournerRail(String id) {
    final r = rail(id);
    if (r == null) return;
    final d = def(r.defId);
    int? ci;
    Pose? f;
    for (final cn in d.connecteurs) {
      final p = topo.partenaire[cleConn(r.id, cn.id)];
      if (p == null) continue;
      final pr = rail(p.rail);
      if (pr == null) continue;
      ci = cn.id;
      f = def(pr.defId).connecteurs[p.conn].pose.toWorld(pr.pose);
      break;
    }
    final fixe = f;
    if (ci == null || fixe == null || d.connecteurs.length < 2) {
      _commit(() {
        final centre = Pose(d.centreLocal.dx, d.centreLocal.dy, 0).toWorld(r.pose).offset;
        final rel = rotateOffset(Offset(r.x, r.y) - centre, 180);
        r
          ..x = centre.dx + rel.dx
          ..y = centre.dy + rel.dy
          ..cap = normDeg(r.cap + 180);
      });
      return;
    }
    final cj = (ci + 1) % d.connecteurs.length;
    _commit(() {
      final c0 = d.connecteurs[cj].pose;
      final cap = normDeg(fixe.cap + 180 - c0.cap);
      final rot = rotateOffset(c0.offset, cap);
      r
        ..x = fixe.x - rot.dx
        ..y = fixe.y - rot.dy
        ..cap = cap;
    });
  }

  void modifierRails(Iterable<String> ids, void Function(RailInstance r) f) {
    _commit(() {
      for (final id in ids) {
        final r = rail(id);
        if (r != null) f(r);
      }
    });
  }

  // ------------------------------------------------------------ mètre ruban
  /// Point accroché (si l'aimantation est active) à moins de 18 px : extrémité
  /// de rail ou coin de table d'abord, sinon axe de voie ou bord de table.
  Offset accrocherMesure(Offset monde) {
    snapIndicateur = null;
    if (!aimantation) return monde;
    final seuil = 18 / scale;
    Offset? mieux;
    var distance = seuil;
    void essai(Offset p) {
      final d = (p - monde).distance;
      if (d < distance) {
        distance = d;
        mieux = p;
      }
    }

    final rails = layout.rails.where(estActif).toList();
    for (final r in rails) {
      for (final cn in def(r.defId).connecteurs) {
        essai(cn.pose.toWorld(r.pose).offset);
      }
    }
    for (final s in layout.support) {
      for (final x in [s.x, s.x + s.largeur]) {
        for (final y in [s.y, s.y + s.hauteur]) {
          essai(Offset(x, y));
        }
      }
    }
    if (mieux == null) {
      for (final r in rails) {
        final pts = _points(r, pas: 2);
        for (final p in pts) {
          essai(p);
        }
      }
      for (final s in layout.support) {
        final x = monde.dx.clamp(s.x, s.x + s.largeur).toDouble();
        final y = monde.dy.clamp(s.y, s.y + s.hauteur).toDouble();
        essai(Offset(s.x, y));
        essai(Offset(s.x + s.largeur, y));
        essai(Offset(x, s.y));
        essai(Offset(x, s.y + s.hauteur));
      }
    }
    snapIndicateur = mieux;
    return mieux ?? monde;
  }

  /// Extrémité de mesure sous le doigt : (mesure, vrai = point A).
  (Mesure, bool)? _boutSous(Offset ecran) {
    for (final m in mesures.reversed) {
      if ((versEcran(m.b) - ecran).distance < 24) return (m, false);
      if ((versEcran(m.a) - ecran).distance < 24) return (m, true);
    }
    return null;
  }

  void _debutMesure(Offset ecran) {
    _geste = _Geste.mesure;
    _mesureNeuve = false;
    final attente = _mesureEnCours;
    if (attente != null) {
      // Glisser après un premier toucher : on tire le second point.
      _mesureEnCours = null;
      mesureChoisie = attente;
      _boutA = false;
      attente.b = accrocherMesure(versMonde(ecran));
    } else {
      final bout = _boutSous(ecran);
      if (bout != null) {
        mesureChoisie = bout.$1;
        _boutA = bout.$2;
      } else {
        final p = accrocherMesure(versMonde(ecran));
        final m = Mesure(p, p);
        mesures.add(m);
        mesureChoisie = m;
        _boutA = false;
        _mesureNeuve = true;
      }
    }
    notifyListeners();
  }

  /// Toucher : point A, puis point B. Toucher une mesure la sélectionne.
  void _toucherMesure(Offset ecran) {
    final attente = _mesureEnCours;
    if (attente != null) {
      attente.b = accrocherMesure(versMonde(ecran));
      _mesureEnCours = null;
      if (attente.longueur * scale < 6) mesures.remove(attente);
    } else {
      final bout = _boutSous(ecran);
      if (bout != null) {
        mesureChoisie = bout.$1;
      } else {
        final p = accrocherMesure(versMonde(ecran));
        final m = Mesure(p, p);
        mesures.add(m);
        mesureChoisie = _mesureEnCours = m;
      }
    }
    snapIndicateur = null;
    notifyListeners();
  }

  void _abandonnerMesure() {
    final m = _mesureEnCours;
    if (m != null) mesures.remove(m);
    _mesureEnCours = null;
  }

  void supprimerMesure() {
    mesures.remove(mesureChoisie);
    mesureChoisie = null;
    _mesureEnCours = null;
    notifyListeners();
  }

  void effacerMesures() {
    mesures.clear();
    mesureChoisie = null;
    _mesureEnCours = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ marqueurs
  void _placerMarqueur(Offset monde) {
    final coupure = mode == ModeEdition.coupure;
    final e = emplacementPres(monde, pourCoupure: coupure);
    if (e == null) {
      marqueurSelectionne = null;
      notifyListeners();
      return;
    }
    if (coupure && layout.coupures.any((c) => memeEmplacement(c.pos, e))) return;
    _commit(() {
      final au = layout.automatismes;
      if (mode == ModeEdition.feu) {
        final id = _nouvelId('feu', 'F', (id) => _marqueur(id) != null);
        au.feux.add(Feu(id, 'Feu $id', e));
        marqueurSelectionne = id;
      } else if (mode == ModeEdition.gare) {
        final id = _nouvelId('gare', 'G', (id) => _marqueur(id) != null);
        au.gares.add(Gare(id, 'Gare $id', e));
        marqueurSelectionne = id;
      } else if (mode == ModeEdition.detecteur) {
        final id = _nouvelId('detecteur', 'D', (id) => _marqueur(id) != null);
        au.points.add(PointDetecteur(id, 'Détecteur $id', e));
        marqueurSelectionne = id;
      } else if (mode == ModeEdition.passage) {
        final id = _nouvelId('passage', 'P', (id) => _marqueur(id) != null);
        au.passages.add(PassageNiveau(id, 'Passage $id', e));
        marqueurSelectionne = id;
      } else if (coupure) {
        final id = _nouvelId('coupure', 'C', (id) => _marqueur(id) != null);
        layout.coupures.add(Coupure(id, e));
        marqueurSelectionne = id;
      } else {
        final id = _nouvelId('alimentation', 'A', (id) => _marqueur(id) != null);
        layout.alimentations.add(Alimentation(id, e));
        marqueurSelectionne = id;
      }
    });
  }

  void _deplacerMarqueur(Offset monde) {
    final id = marqueurSelectionne;
    if (id == null) return;
    final m = _marqueur(id);
    if (m == null) return;
    final e = emplacementPres(monde, pourCoupure: m is Coupure);
    if (e == null) return;
    if (m is Coupure) {
      if (layout.coupures.any((c) => c.id != id && memeEmplacement(c.pos, e))) {
        return;
      }
      m.pos = e;
    } else if (m is Alimentation) {
      m.pos = e;
    } else if (m is Feu) {
      m.pos = e;
    } else if (m is Gare) {
      m.pos = e;
    } else if (m is PointDetecteur) {
      m.pos = e;
    } else if (m is PassageNiveau) {
      m.pos = e;
    }
    _gesteModifie = true;
  }

  void modifierCoupure(Coupure c, void Function(Coupure c) f) =>
      _commit(() => f(c));

  void modifierAlimentation(Alimentation a, void Function(Alimentation a) f) =>
      _commit(() => f(a));

  // ------------------------------------------------------------ projet
  void renommerSection(String id, String nom) {
    final s = section(id);
    if (s == null || nom.trim().isEmpty) return;
    _commit(() => s.nom = nom.trim());
  }

  void couleurSuivante(String id) {
    final s = section(id);
    if (s == null) return;
    _commit(() => s.couleur = (s.couleur + 1) % kNbCouleursSections);
  }

  void remplacerSupport(List<RectSupport> rects, bool aVerifier) => _commit(() {
        layout.support
          ..clear()
          ..addAll(rects);
        layout.supportAVerifier = aVerifier;
      });

  void remplacerNiveaux(List<Niveau> niveaux) {
    if (niveaux.isEmpty) return;
    _commit(() {
      layout.niveaux
        ..clear()
        ..addAll(niveaux);
      final ids = niveaux.map((n) => n.id).toSet();
      for (final r in layout.rails) {
        if (!ids.contains(r.niveau)) r.niveau = niveaux.first.id;
      }
      if (niveauActif != null && !ids.contains(niveauActif)) niveauActif = null;
    });
  }

  void definirCarteCible(String? type) => _commit(() => layout.carteCible = type);

  void remplacerInterfaces(List<InterfaceArduino> l, double vMin, double vMax, [double? vRailMax, double? vDemarrage]) =>
      _commit(() {
        layout.interfaces
          ..clear()
          ..addAll(l);
        final ids = l.map((i) => i.id).toSet();
        for (final a in layout.alimentations) {
          if (a.interfaceId != null && !ids.contains(a.interfaceId)) {
            a.interfaceId = null;
          }
        }
        for (final r in layout.rails) {
          final c = r.commande;
          if (c != null && c.interfaceId != null && !ids.contains(c.interfaceId)) {
            c.interfaceId = null;
          }
        }
        layout.tensionMinV = vMin;
        layout.tensionMaxV = vMax;
        if (vRailMax != null) layout.tensionRailMaxV = vRailMax;
        if (vDemarrage != null) layout.tensionDemarrageV = vDemarrage;
      });

  String nouvelIdInterface() =>
      _nouvelId('interface', 'I', (id) => layout.interfaces.any((i) => i.id == id));

  int nouvelIdNiveau() =>
      layout.niveaux.map((n) => n.id).fold(0, (a, b) => math.max(a, b)) + 1;

  void renommerProjet(String nom) {
    if (nom.trim().isEmpty) return;
    _commit(() => layout.nom = nom.trim());
  }

  /// Remplace le contenu du plan courant par un fichier importé (annulable).
  void importerDocument(String contenu) {
    final nouveau = Layout.fromJson(jsonDecode(contenu) as Map<String, dynamic>);
    _commit(() {
      final id = layout.id;
      layout = nouveau..id = id;
      _defs.clear();
      selection.clear();
      multiSelection = false;
      marqueurSelectionne = null;
    });
    ajusterVue();
  }

  /// Document complet : plan + définitions utilisées + graphe dérivé.
  String documentComplet() {
    final j = layout.toJson();
    final defs = <String, dynamic>{...layout.definitionsSecours};
    for (final r in layout.rails) {
      final d = def(r.defId);
      if (!d.inconnu) defs[d.id] = d.json;
    }
    j['definitions'] = defs;
    j['graphe'] = exporterGraphe(layout, def, topo);
    j['avertissements'] = topo.avertissements;
    return const JsonEncoder.withIndent('  ').convert(j);
  }

  double longueurTotale() {
    var l = 0.0;
    for (final r in layout.rails) {
      final d = def(r.defId);
      if (d.chemins.isNotEmpty) l += d.chemins.first.geom.length;
    }
    return l;
  }
}

/// Petit utilitaire pour différer un appel après la frame courante.
class WidgetsBindingCompat {
  static void postFrame(VoidCallback f) {
    Future<void>.delayed(Duration.zero, f);
  }
}
