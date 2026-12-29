// Mode câblage : vue de dessus du plan atténué, avec les composants (Arduino,
// L298N, relais, lampes, boutons, alimentations) et les fils.
//
// Gestes (doigt ou souris) :
//  - toucher une broche puis une autre crée un fil ; les touchers dans le vide
//    entre les deux posent des coudes ;
//  - glisser un composant le déplace (ses fils suivent), « Pivoter » ou R le
//    tourne de 90° ;
//  - fil sélectionné : glisser un coude ou un segment ; appui long (ou double
//    toucher) sur le fil : ajouter un coude ; appui long (ou clic droit) sur un
//    coude : le retirer ;
//  - glisser dans le vide : déplacer la vue ; deux doigts / molette : zoom.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_controller.dart';
import '../editor/layout_painter.dart' show cheminsDe;
import '../logic/alertes.dart';
import '../logic/alertes_collecte.dart';
import '../logic/cablage_validation.dart';
import '../logic/extensions.dart';
import '../logic/rangement.dart';
import '../logic/sim_session.dart';
import '../screens/alertes_ui.dart';
import '../logic/reseau_electrique.dart';
import '../logic/routage.dart';
import '../logic/routeur.dart';
import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/electrique.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import '../widgets/num_field.dart';
import 'assistant_perso.dart';
import 'autocablage_ui.dart';
import 'montage_ui.dart';
import 'champ_nom.dart';
import 'rangement_ui.dart';
import 'zones_ui.dart';

part 'cablage_painter.dart';

/// Une extrémité d'un long fil : trait court puis nom de l'autre borne.
class _Etiquette {
  final String fil;
  final Offset broche, depart;
  final Rect rect;
  final String texte;
  final int couleur;
  const _Etiquette(this.fil, this.broche, this.depart, this.rect, this.texte, this.couleur);
}

class _BorneVue {
  final Borne borne;
  final Offset monde;
  final String type;
  final String libelle;
  const _BorneVue(this.borne, this.monde, this.type, this.libelle);
}

enum _Geste { aucun, attente, vue, composant, zone, coude, segment, pincement, fini }

/// Élément sous le doigt au début d'un geste.
class _Prise {
  final _Geste geste; // geste lancé si le doigt glisse
  final String? comp;
  final int index; // coude ou segment du fil sélectionné
  const _Prise(this.geste, {this.comp, this.index = -1});
}

class CablageView extends StatefulWidget {
  const CablageView({super.key, required this.c, this.session});
  final EditorController c;

  /// Session de simulation : permet de simuler l'appui sur un bouton physique.
  final SimSession? session;

  @override
  State<CablageView> createState() => _CablageViewState();
}

class _CablageViewState extends State<CablageView> {
  double _echelle = 0.35;
  Offset _pan = const Offset(30, 30);
  bool _vueInitialisee = false;
  String? _compSel;
  String? _filSel;
  int? _coudeSel;
  Borne? _debut;
  final List<Offset> _coudesEnCours = [];
  bool _afficherPlan = true;

  // V6.5 : tracés d'ensemble, étiquettes des longs fils, zones déplaçables.
  Map<String, List<Offset>> _routes = {};
  List<List<String>> _reseaux = const [];
  String _signature = '';
  List<_Etiquette> _etiquettes = const [];
  bool _etiqueter = true;
  String? _zoneMobile; // zone à déplacer au doigt (bouton des zones)
  String? _zoneGlissee;
  Offset _origineZone = Offset.zero;
  Map<String, Offset> _origineComps = {};
  List<Probleme> _problemes = const [];
  Size _taille = Size.zero;
  final FocusNode _focus = FocusNode(debugLabel: 'cablage');

  // Geste en cours.
  final Map<int, Offset> _doigts = {};
  _Geste _geste = _Geste.aucun;
  _Prise _prise = const _Prise(_Geste.vue);
  Offset _appui = Offset.zero; // écran
  bool _clicDroit = false;
  double _seuil = 8;
  Timer? _appuiLong;
  DateTime _dernierToucher = DateTime(0);
  Offset _dernierPoint = Offset.zero;
  double _ecartDoigts = 0;
  Offset _milieuDoigts = Offset.zero;
  double _zoomPave = 1;

  // État avant le glissement (annulation en un seul pas).
  Offset _origineComp = Offset.zero;
  Map<String, List<Offset>> _origineFils = {};
  List<Offset> _traceOrigine = const [];
  // V6.7 : fils à retracer pendant le glissement (réseaux touchés) et fils du
  // même tronc qui suivent le fil glissé.
  final Set<String> _mobiles = {};
  final Map<String, List<Offset>> _suiveurs = {};

  EditorController get c => widget.c;
  Cablage get cab => c.layout.cablage;

  @override
  void initState() {
    super.initState();
    c.addListener(_maj);
    _valider();
  }

  @override
  void dispose() {
    _appuiLong?.cancel();
    c.removeListener(_maj);
    _focus.dispose();
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(_valider);
  }

  void _valider() {
    _problemes = validerCablage(c.layout, c.def, c.topo);
  }

  Offset _versMonde(Offset e) => (e - _pan) / _echelle;

  // ------------------------------------------------------------ bornes et fils
  List<_BorneVue> _bornes() {
    final res = <_BorneVue>[];
    for (final k in cab.composants) {
      final d = k.def;
      if (d == null) continue;
      for (final b in d.broches) {
        final pos = k.positionBroche(b.id);
        if (pos == null) continue;
        res.add(_BorneVue(Borne.composant(k.id, b.id), pos, b.type, '${k.nom}.${b.nom}'));
      }
    }
    for (final r in c.layout.rails) {
      final d = c.def(r.defId);
      for (final pt in d.pointsElectriques) {
        res.add(_BorneVue(Borne.rail(r.id, pt.id), _pointRail(r, pt), natureRole(pt.role),
            '${r.id}.${pt.nom}'));
      }
    }
    for (final a in c.layout.alimentations) {
      final pose = c.poseEmplacement(a.pos);
      if (pose == null) continue;
      final n = pose.normaleGauche;
      res.add(_BorneVue(Borne.alimentation(a.id, 'g'), pose.offset + n * 9, 'rail', '${a.id} rail gauche'));
      res.add(_BorneVue(Borne.alimentation(a.id, 'd'), pose.offset - n * 9, 'rail', '${a.id} rail droit'));
    }
    return res;
  }

  Offset _pointRail(RailInstance r, PointElectrique pt) =>
      rotateOffset(Offset(pt.x, pt.y), r.cap) + Offset(r.x, r.y);

  BoutFil? _bout(Borne b) {
    switch (b.genre) {
      case GenreBorne.composant:
        final k = cab.composant(b.element);
        final p = k?.positionBroche(b.broche);
        return p == null ? null : BoutFil(p, k!.directionBroche(b.broche));
      case GenreBorne.rail:
        for (final r in c.layout.rails) {
          if (r.id != b.element) continue;
          final pt = c.def(r.defId).pointElectrique(b.broche);
          return pt == null ? null : BoutFil(_pointRail(r, pt));
        }
        return null;
      case GenreBorne.alimentation:
        for (final a in c.layout.alimentations) {
          if (a.id != b.element) continue;
          final pose = c.poseEmplacement(a.pos);
          if (pose == null) return null;
          return BoutFil(pose.offset + pose.normaleGauche * (b.broche == 'g' ? 9 : -9));
        }
        return null;
    }
  }

  Offset? _positionBorne(Borne b) => _bout(b)?.p;

  bool get _enGlisse =>
      _geste == _Geste.composant || _geste == _Geste.zone || _geste == _Geste.coude || _geste == _Geste.segment;

  List<Offset>? _trace(Fil f) {
    // Pendant un glissement, les fils concernés suivent en tracé simple ; le
    // routage d'ensemble reprend au relâchement.
    if (!(_enGlisse && _mobiles.contains(f.id))) {
      final t = _routes[f.id];
      if (t != null) return t;
    }
    final a = _bout(f.a), b = _bout(f.b);
    return a == null || b == null ? null : tracerFil(a, b, f.points);
  }

  void _actualiserRoutes() {
    if (_enGlisse) return;
    final fils = <FilARouter>[];
    for (final f in cab.fils) {
      final a = _bout(f.a), b = _bout(f.b);
      if (a != null && b != null) fils.add(FilARouter(f.id, a, b, f.a.cle, f.b.cle, f.points, f.couleur));
    }
    final obstacles = [for (final k in cab.composants) if (k.def != null) k.emprise];
    _passerParLaGaine(fils);
    final s = '${[for (final f in fils) '${f.id}${f.a.p}${f.a.dir}${f.b.p}${f.b.dir}${f.points}${f.couleur}${f.cleA}${f.cleB}']}$obstacles';
    if (s == _signature) return;
    _signature = s;
    _routes = routerTout(fils, obstacles);
    _reseaux = reseauxDeFils(fils);
  }

  /// V6.7 : un fil automatique entre un module posé à côté de la table et un
  /// point du plan passe autour de la table, avec les autres de son réseau.
  void _passerParLaGaine(List<FilARouter> fils) {
    final table = tableDe(c.layout, c.def);
    if (table == null) return;
    var voie = 0;
    final parId = {for (var i = 0; i < fils.length; i++) fils[i].id: i};
    for (final groupe in reseauxDeFils(fils)) {
      var prise = false;
      for (final id in groupe) {
        final i = parId[id]!;
        final r = fils[i];
        final f = _fil(id)!;
        if (r.points.isNotEmpty) continue;
        final aPlan = f.a.genre != GenreBorne.composant, bPlan = f.b.genre != GenreBorne.composant;
        if (aPlan == bPlan) continue;
        final k = cab.composant(aPlan ? f.b.element : f.a.element);
        if (k == null || k.centre.dx <= table.right) continue;
        final points = cheminGaine(aPlan ? r.b.p : r.a.p, aPlan ? r.a.p : r.b.p, table, voie);
        fils[i] = FilARouter(
            r.id, r.a, r.b, r.cleA, r.cleB, aPlan ? points.reversed.toList() : points, r.couleur);
        prise = true;
      }
      if (prise) voie++;
    }
  }

  /// Fil montré en deux étiquettes : long (ou traversant le plan), automatique
  /// et non sélectionné.
  bool _enEtiquettes(Fil f) {
    if (!_etiqueter || f.points.isNotEmpty || f.id == _filSel) return false;
    if (_enGlisse && _mobiles.contains(f.id)) return false;
    final a = _bout(f.a), b = _bout(f.b);
    if (a == null || b == null) return false;
    final versPlan = f.a.genre != GenreBorne.composant || f.b.genre != GenreBorne.composant;
    return distanceEquerre(a.p, b.p) > (versPlan ? kLongueurEtiquettePlan : kLongueurEtiquette);
  }

  void _actualiserEtiquettes() {
    final res = <_Etiquette>[];
    final noms = {for (final x in _bornes()) x.borne.cle: x.libelle};
    // V6.5.1 : une seule étiquette par borne et par couleur.
    final nombre = <String, int>{};
    for (final f in cab.fils) {
      if (!_enEtiquettes(f)) continue;
      for (final ici in [f.a, f.b]) {
        nombre.update('${f.couleur}|${ici.cle}', (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final faites = <String>{};
    for (final f in cab.fils) {
      if (!_enEtiquettes(f)) continue;
      for (final (ici, autre) in [(f.a, f.b), (f.b, f.a)]) {
        final cle = '${f.couleur}|${ici.cle}';
        if (!faites.add(cle)) continue;
        final bout = _bout(ici)!;
        final dir = bout.dir ?? const Offset(1, 0);
        final autres = nombre[cle]! - 1;
        final texte = '${noms[autre.cle] ?? autre.cle}${autres > 0 ? ' +$autres' : ''}';
        final largeur = math.min(110.0, texte.length * 3.8 + 8);
        final depart = bout.p + dir * kSortieBroche;
        final centre = dir.dx.abs() >= dir.dy.abs()
            ? depart + Offset(dir.dx.sign * largeur / 2, 0)
            : depart + Offset(0, dir.dy.sign * 5);
        var rect = Rect.fromCenter(center: centre, width: largeur, height: 10);
        for (var k = 1; k < 20 && res.any((e) => e.rect.overlaps(rect)); k++) {
          rect = Rect.fromCenter(
              center: centre + Offset(0, (k.isOdd ? 1 : -1) * ((k + 1) ~/ 2) * 11.0), width: largeur, height: 10);
        }
        res.add(_Etiquette(f.id, bout.p, depart, rect, texte, f.couleur));
      }
    }
    _etiquettes = res;
  }

  Fil? _fil(String? id) {
    for (final f in cab.fils) {
      if (f.id == id) return f;
    }
    return null;
  }

  // ------------------------------------------------------------ actions
  String _idLibre(String prefixe, bool Function(String) existe) {
    var n = 1;
    while (existe('$prefixe$n')) {
      n++;
    }
    return '$prefixe$n';
  }

  void _selectionner({String? comp, String? fil}) => setState(() {
        _compSel = comp;
        _filSel = fil;
        _coudeSel = null;
      });

  void _annulerFil() => setState(() {
        _debut = null;
        _coudesEnCours.clear();
      });

  void _ajouterComposant(String type, {Map<String, dynamic>? params, String? nom}) {
    final d = definitionComposant(type, params ?? {});
    if (d == null) return;
    final centre = _versMonde(Offset(_taille.width / 2, _taille.height / 2));
    final id = _idLibre('K', (i) => cab.composant(i) != null);
    c.appliquer(() {
      cab.composants.add(ComposantInstance(
        id: id,
        type: type,
        nom: nom ?? '${d.nom.split(' ').first} ${cab.composants.where((k) => k.type == type).length + 1}',
        x: aimanterValeur(centre.dx - d.largeur / 2),
        y: aimanterValeur(centre.dy - d.hauteur / 2),
        params: {...d.parametresDefaut, ...?params}..removeWhere((k, v) => v == null),
      ));
    });
    _selectionner(comp: id);
  }

  Future<void> _paletteComposants() async {
    final p = Pal.of(context);
    final choix = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Ajouter un composant'),
        children: [
          for (final d in kComposantsIntegres)
            if (d.type != 'feu_tricolore' && d.type != 'detecteur_point' && d.type != 'ky035' && d.type != 'passage_niveau') // posés dans Conception
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, d.type),
              child: Row(children: [
                SizedBox(
                  width: 20,
                  child: d.categorie == 'alimentation'
                      ? Text(d.type == 'alim_16vac' ? '~' : '=',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold, color: _couleurAlim(d.type)))
                      : IconeFine(d.estCarte ? Ic.puce : Ic.fil, couleur: p.texteDoux),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(d.nom)),
                Text('${d.broches.length} broches',
                    style: TextStyle(fontSize: 12, color: p.texteFaible)),
              ]),
            ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'perso'),
            child: const Row(children: [
              IconeFine(Ic.plus),
              SizedBox(width: 12),
              Text('Composant personnalisé…'),
            ]),
          ),
        ],
      ),
    );
    if (choix == null || !mounted) return;
    if (choix == 'perso') {
      final r = await _dialoguePerso();
      if (r != null) _ajouterComposant('perso', params: r, nom: r['nom'] as String?);
    } else {
      _ajouterComposant(choix);
    }
  }

  Future<Map<String, dynamic>?> _dialoguePerso([Map<String, dynamic>? existant]) =>
      assistantComposantPerso(context, existant);

  Future<void> _cablageAuto() async {
    _annulerFil();
    final applique = await dialogueAutocablage(context, c);
    if (!applique || !mounted) return;
    _selectionner();
    _ajusterVue();
  }

  Future<void> _ranger() async {
    if (cab.composants.isEmpty && cab.fils.isEmpty) {
      _message('Rien à ranger.');
      return;
    }
    _annulerFil();
    final choix = await dialogueRangement(context, cab.fils.where((f) => f.points.isNotEmpty).length);
    if (choix == null || !mounted) return;
    c.appliquer(() => rangerCablage(c.layout, c.def, _positionBorne,
        composants: choix.composants, zones: choix.zones));
    setState(() {
      _etiqueter = true;
      _coudeSel = null;
      _compSel = null;
      _filSel = null;
    });
    _ajusterVue();
  }

  void _supprimerComposant(String id) {
    c.appliquer(() {
      cab.composants.removeWhere((k) => k.id == id);
      cab.fils.removeWhere((f) =>
          (f.a.genre == GenreBorne.composant && f.a.element == id) ||
          (f.b.genre == GenreBorne.composant && f.b.element == id));
    });
    _selectionner();
  }

  void _pivoter(String id) {
    final k = cab.composant(id);
    final d = k?.def;
    if (k == null || d == null) return;
    // Les sorties de broche posées à la main ne suivent pas une rotation : on
    // les retire, le tracé les recrée du bon côté.
    final avant = {for (final b in d.broches) b.id: k.positionBroche(b.id)!};
    c.appliquer(() {
      for (final f in cab.fils) {
        bool proche(Offset p, Borne b) =>
            b.genre == GenreBorne.composant &&
            b.element == id &&
            avant[b.broche] != null &&
            (p - avant[b.broche]!).distance <= kSortieBroche * 1.5;
        while (f.points.isNotEmpty && proche(f.points.first, f.a)) {
          f.points = f.points.sublist(1);
        }
        while (f.points.isNotEmpty && proche(f.points.last, f.b)) {
          f.points = f.points.sublist(0, f.points.length - 1);
        }
      }
      k.rotation = (k.rotation + 90) % 360;
    });
  }

  int _couleurNouveauFil(Borne a, Borne b) {
    final res = Reseau(cab, existe: existeBorne(c.layout, c.def));
    for (final x in [a, b, ...res.membres(a), ...res.membres(b)]) {
      if (typeBorne(c.layout, c.def, x) == 'ac') return kCouleurFilAc;
    }
    return kCouleursFilsBase[cab.fils.length % kCouleursFilsBase.length];
  }

  void _creerFil(Borne a, Borne b, List<Offset> coudes) {
    if (a == b) return;
    if (cab.fils.any((f) => (f.a == a && f.b == b) || (f.a == b && f.b == a))) {
      _message('Ces deux bornes sont déjà reliées.');
      return;
    }
    final id = _idLibre('W', (i) => cab.fils.any((f) => f.id == i));
    final couleur = _couleurNouveauFil(a, b);
    c.appliquer(() => cab.fils.add(Fil(id, a, b, couleur: couleur, points: coudes)));
    final pb = verifierFil(c.layout, c.def, cab.fils.last);
    if (pb != null) _message(pb.texte);
    _selectionner(fil: id);
  }

  void _supprimerFil(String id) {
    c.appliquer(() => cab.fils.removeWhere((f) => f.id == id));
    _selectionner();
  }

  void _ajouterCoude(Fil f, Offset monde) {
    final a = _bout(f.a), b = _bout(f.b);
    final t = _trace(f);
    if (a == null || b == null || t == null) return;
    final (i, _) = segmentProche(t, monde);
    // Projection sur le segment, pour ne pas déformer le fil à l'ajout.
    final p = t[i], q = t[i + 1];
    final surSegment = (p.dy - q.dy).abs() < 0.01
        ? Offset(monde.dx.clamp(math.min(p.dx, q.dx), math.max(p.dx, q.dx)).toDouble(), p.dy)
        : Offset(p.dx, monde.dy.clamp(math.min(p.dy, q.dy), math.max(p.dy, q.dy)).toDouble());
    final (coudes, k) = insererCoude(a, b, f.points, surSegment, t);
    c.appliquer(() => f.points = coudes);
    setState(() {
      _filSel = f.id;
      _compSel = null;
      _coudeSel = k;
    });
  }

  void _retirerCoude(Fil f, int i) {
    if (i < 0 || i >= f.points.length) return;
    c.appliquer(() => f.points = [...f.points]..removeAt(i));
    setState(() => _coudeSel = null);
  }

  void _message(String t) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 4)));
  }

  void _toucherBorne(Borne b) {
    final d = _debut;
    if (d == null) {
      setState(() {
        _debut = b;
        _coudesEnCours.clear();
        _compSel = null;
        _filSel = null;
      });
    } else if (d == b) {
      _annulerFil();
    } else {
      final coudes = [..._coudesEnCours];
      _annulerFil();
      _creerFil(d, b, coudes);
    }
  }

  Future<void> _choisirPointRail(RailInstance r) async {
    final d = c.def(r.defId);
    final p = Pal.of(context);
    final pts = d.pointsElectriques;
    if (pts.isEmpty) return;
    final choix = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('${r.id} — ${d.nom}'),
        children: [
          for (final pt in pts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, pt.id),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(
                    shape: BoxShape.circle, color: _couleurType(natureRole(pt.role), p))),
                const SizedBox(width: 10),
                Expanded(child: Text('${pt.nom}  (${kRolesElectriques[pt.role] ?? pt.role})')),
                if (c.layout.cablage.filsDe(Borne.rail(r.id, pt.id)).isNotEmpty)
                  Text('câblé', style: TextStyle(fontSize: 11, color: p.texteFaible)),
              ]),
            ),
        ],
      ),
    );
    if (choix != null) _toucherBorne(Borne.rail(r.id, choix));
  }

  Future<void> _choisirAlim(Alimentation a) async {
    final choix = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Alimentation ${a.id}'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'g'),
              child: Text('Rail gauche ${a.polarite == 'g' ? '(+)' : '(−)'}')),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'd'),
              child: Text('Rail droit ${a.polarite == 'd' ? '(+)' : '(−)'}')),
        ],
      ),
    );
    if (choix != null) _toucherBorne(Borne.alimentation(a.id, choix));
  }

  // ------------------------------------------------------------ tests de position
  ComposantInstance? _composantEn(Offset monde, [double marge = 0]) {
    for (final k in cab.composants.reversed) {
      if (k.def != null && k.emprise.inflate(marge).contains(monde)) return k;
    }
    return null;
  }

  _BorneVue? _borneEn(Offset monde) {
    var tol = math.max(7.0, 16 / _echelle);
    // Sur un composant, on laisse une zone centrale pour le sélectionner.
    if (_composantEn(monde) != null) tol = math.min(tol, 18);
    _BorneVue? best;
    for (final b in _bornes()) {
      final d = (b.monde - monde).distance;
      if (d < tol) {
        tol = d;
        best = b;
      }
    }
    return best;
  }

  int _coudeEn(Offset monde) {
    final f = _fil(_filSel);
    if (f == null) return -1;
    var tol = math.max(6.0, 18 / _echelle);
    var best = -1;
    for (var i = 0; i < f.points.length; i++) {
      final d = (f.points[i] - monde).distance;
      if (d < tol) {
        tol = d;
        best = i;
      }
    }
    return best;
  }

  int _segmentEn(Offset monde) {
    final f = _fil(_filSel);
    final t = f == null ? null : _trace(f);
    if (t == null) return -1;
    final (i, d) = segmentProche(t, monde);
    return d < math.max(5.0, 14 / _echelle) ? i : -1;
  }

  Fil? _filEn(Offset monde) {
    for (final e in _etiquettes) {
      if (e.rect.inflate(2).contains(monde)) return _fil(e.fil);
    }
    var tol = math.max(5.0, 12 / _echelle);
    Fil? best;
    for (final f in cab.fils.reversed) {
      if (_enEtiquettes(f)) continue;
      final t = _trace(f);
      if (t == null) continue;
      final (_, d) = segmentProche(t, monde);
      if (d < tol) {
        tol = d;
        best = f;
      }
    }
    return best;
  }

  _Prise _saisir(Offset monde) {
    if (_clicDroit || _debut != null) return const _Prise(_Geste.vue);
    if (_zoneMobile != null) return _Prise(_Geste.zone, comp: _zoneMobile);
    if (HardwareKeyboard.instance.isControlPressed) {
      ZoneCablage? z;
      for (final x in cab.zones) {
        if (x.contient(monde) && (z == null || x.largeur * x.hauteur < z.largeur * z.hauteur)) z = x;
      }
      if (z != null) return _Prise(_Geste.zone, comp: z.id);
    }
    final coude = _coudeEn(monde);
    if (coude >= 0) return _Prise(_Geste.coude, index: coude);
    final dessus = _composantEn(monde);
    if (dessus != null) return _Prise(_Geste.composant, comp: dessus.id);
    final seg = _segmentEn(monde);
    if (seg >= 0) return _Prise(_Geste.segment, index: seg);
    final proche = _composantEn(monde, 8 / _echelle);
    if (proche != null) return _Prise(_Geste.composant, comp: proche.id);
    return const _Prise(_Geste.vue);
  }

  // ------------------------------------------------------------ gestes
  void _descend(PointerDownEvent e) {
    _focus.requestFocus();
    _doigts[e.pointer] = e.localPosition;
    if (_doigts.length >= 2) {
      _appuiLong?.cancel();
      _abandonner();
      _geste = _Geste.pincement;
      _memoriserPince();
      return;
    }
    _appui = e.localPosition;
    _clicDroit = e.kind == PointerDeviceKind.mouse &&
        (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0;
    _seuil = e.kind == PointerDeviceKind.mouse ? 3 : 8;
    _prise = _saisir(_versMonde(e.localPosition));
    _geste = _Geste.attente;
    _appuiLong?.cancel();
    if (!_clicDroit) _appuiLong = Timer(const Duration(milliseconds: 450), _longAppui);
  }

  void _bouge(PointerMoveEvent e) {
    if (!_doigts.containsKey(e.pointer)) return;
    _doigts[e.pointer] = e.localPosition;
    if (_geste == _Geste.pincement) {
      _pincer();
      return;
    }
    if (_geste == _Geste.attente) {
      if ((e.localPosition - _appui).distance < _seuil) return;
      _appuiLong?.cancel();
      _commencerGlisse();
    }
    final monde = _versMonde(e.localPosition);
    final delta = monde - _versMonde(_appui);
    switch (_geste) {
      case _Geste.vue:
        setState(() => _pan += e.localDelta);
      case _Geste.composant:
        setState(() => _glisserComposant(delta));
      case _Geste.zone:
        setState(() => _glisserZone(delta));
      case _Geste.coude:
        final f = _fil(_filSel);
        if (f == null || _prise.index >= f.points.length) return;
        final reperes = [
          _traceOrigine.first,
          _traceOrigine.last,
          for (var i = 0; i < f.points.length; i++)
            if (i != _prise.index) f.points[i]
        ];
        final depart = _origineFils[f.id]![_prise.index];
        final cible = aimanter(depart + delta, reperes);
        setState(() {
          f.points = [...f.points]..[_prise.index] = cible;
          for (final e in _suiveurs.entries) {
            _fil(e.key)?.points = [
              for (final p in e.value.sublist(1, e.value.length - 1)) (p - depart).distance < 0.5 ? cible : p
            ];
          }
        });
      case _Geste.segment:
        final f = _fil(_filSel);
        if (f == null) return;
        final a = _traceOrigine[_prise.index], b = _traceOrigine[_prise.index + 1];
        final v = cibleSegment(_traceOrigine, _prise.index, delta);
        setState(() {
          f.points = deplacerSegment(_traceOrigine, _prise.index, delta);
          for (final e in _suiveurs.entries) {
            _fil(e.key)?.points = suivreTronc(e.value, a, b, v);
          }
        });
      case _Geste.aucun || _Geste.attente || _Geste.pincement || _Geste.fini:
        break;
    }
  }

  ZoneCablage? _zoneParId(String? id) {
    for (final z in cab.zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  void _commencerGlisse() {
    _origineFils = {};
    _origineComps = {};
    _zoneGlissee = null;
    _mobiles.clear();
    _suiveurs.clear();
    final geste = _prise.geste;
    if (geste == _Geste.composant || geste == _Geste.zone) {
      final ids = <String>{};
      if (geste == _Geste.composant) {
        ids.add(_prise.comp!);
        _selectionner(comp: _prise.comp);
      } else {
        final z = _zoneParId(_prise.comp);
        if (z == null) {
          _geste = _Geste.fini;
          return;
        }
        _zoneGlissee = z.id;
        _origineZone = Offset(z.x, z.y);
        ids.addAll([for (final k in cab.composants) if (cab.zoneDe(k)?.id == z.id) k.id]);
        _selectionner();
      }
      for (final id in ids) {
        final k = cab.composant(id)!;
        _origineComps[id] = Offset(k.x, k.y);
      }
      for (final f in cab.fils) {
        if (ids.any((id) => _touche(f.a, id) || _touche(f.b, id))) _origineFils[f.id] = [...f.points];
      }
      // Tout le réseau d'un fil déplacé est retracé, sinon le tronc resterait en l'air.
      _mobiles.addAll(_origineFils.keys);
      for (final g in _reseaux) {
        if (g.any(_origineFils.containsKey)) _mobiles.addAll(g);
      }
    } else if (geste == _Geste.coude || geste == _Geste.segment) {
      final f = _fil(_filSel)!;
      _traceOrigine = _trace(f)!; // avant de quitter le tracé d'ensemble
      _origineFils[f.id] = [...f.points];
      _figerTronc(f, geste);
      setState(() => _coudeSel = geste == _Geste.coude ? _prise.index : null);
    }
    _geste = geste;
  }

  /// V6.7 : les fils du même réseau superposés à la partie saisie suivent, pour
  /// que le tronc se déplace d'un bloc.
  void _figerTronc(Fil f, _Geste geste) {
    for (final g in _reseaux) {
      if (!g.contains(f.id)) continue;
      for (final id in g) {
        final o = _fil(id);
        if (id == f.id || o == null) continue;
        final t = _trace(o);
        if (t == null) continue;
        final suit = geste == _Geste.segment
            ? segmentConfondu(t, _traceOrigine[_prise.index], _traceOrigine[_prise.index + 1]) >= 0
            : _prise.index < f.points.length && t.any((p) => (p - f.points[_prise.index]).distance < 0.5);
        if (!suit) continue;
        _suiveurs[id] = t;
        _origineFils[id] = [...o.points];
      }
    }
    _mobiles
      ..add(f.id)
      ..addAll(_suiveurs.keys);
    for (final e in _suiveurs.entries) {
      _fil(e.key)!.points = e.value.sublist(1, e.value.length - 1);
    }
  }

  bool _touche(Borne b, String comp) => b.genre == GenreBorne.composant && b.element == comp;

  void _glisserComposant(Offset delta) {
    final o = _origineComps[_prise.comp];
    if (o == null) return;
    _deplacerComposants(Offset(aimanterValeur(o.dx + delta.dx), aimanterValeur(o.dy + delta.dy)) - o);
  }

  void _glisserZone(Offset delta) {
    final z = _zoneParId(_zoneGlissee);
    if (z == null) return;
    final d = Offset(aimanterValeur(delta.dx), aimanterValeur(delta.dy));
    z.x = _origineZone.dx + d.dx;
    z.y = _origineZone.dy + d.dy;
    _deplacerComposants(d);
  }

  /// Décale les composants saisis de [d] depuis leur origine ; fils posés à la
  /// main : les coudes suivent.
  void _deplacerComposants(Offset d) {
    Offset? avant(Borne b) {
      final o = _origineComps[b.element];
      final k = cab.composant(b.element);
      final p = b.genre == GenreBorne.composant && o != null ? k?.positionBroche(b.broche) : null;
      return p == null ? null : p - (Offset(k!.x, k.y) - o!);
    }

    for (final e in _origineComps.entries) {
      final k = cab.composant(e.key)!;
      k.x = e.value.dx + d.dx;
      k.y = e.value.dy + d.dy;
    }
    for (final f in cab.fils) {
      final o = _origineFils[f.id];
      if (o == null) continue;
      final a = avant(f.a), b = avant(f.b);
      if (a != null && b != null) {
        f.points = [for (final p in o) p + d];
      } else if (a != null) {
        f.points = suivreBroche(o, a, a + d);
      } else if (b != null) {
        f.points = suivreBroche(o.reversed.toList(), b, b + d).reversed.toList();
      }
    }
  }

  /// Remet l'état d'avant le glissement en cours.
  void _abandonner() {
    if (!_enGlisse) return;
    for (final e in _origineComps.entries) {
      final k = cab.composant(e.key);
      if (k != null) {
        k.x = e.value.dx;
        k.y = e.value.dy;
      }
    }
    final z = _zoneParId(_zoneGlissee);
    if (z != null) {
      z.x = _origineZone.dx;
      z.y = _origineZone.dy;
    }
    for (final e in _origineFils.entries) {
      _fil(e.key)?.points = [...e.value];
    }
    setState(() {});
  }

  /// Enregistre le résultat d'un glissement en un seul pas annulable.
  void _enregistrerGlisse() {
    final fils = <String, List<Offset>>{};
    for (final id in _origineFils.keys) {
      final f = _fil(id);
      if (f == null) continue;
      var pts = f.points;
      if (_geste == _Geste.segment) {
        final a = _bout(f.a), b = _bout(f.b);
        if (a != null && b != null) pts = nettoyerCoudes(a, b, pts);
      }
      fils[id] = [...pts];
    }
    final comps = {
      for (final id in _origineComps.keys)
        if (cab.composant(id) case final k?) id: Offset(k.x, k.y)
    };
    final z = _zoneParId(_zoneGlissee);
    final posZone = z == null ? null : Offset(z.x, z.y);
    final inchange = (posZone == null || posZone == _origineZone) &&
        comps.entries.every((e) => e.value == _origineComps[e.key]) &&
        fils.entries
            .every((e) => _suiveurs.containsKey(e.key) || _memes(e.value, _origineFils[e.key]!));
    _abandonner();
    if (inchange) return;
    c.appliquer(() {
      for (final e in comps.entries) {
        final k = cab.composant(e.key)!;
        k.x = e.value.dx;
        k.y = e.value.dy;
      }
      if (z != null) {
        z.x = posZone!.dx;
        z.y = posZone.dy;
        z.auto = false; // placée à la main : « Ranger » la garde
      }
      for (final e in fils.entries) {
        _fil(e.key)?.points = e.value;
      }
    });
  }

  bool _memes(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _leve(PointerEvent e) {
    if (_doigts.remove(e.pointer) == null) return;
    _appuiLong?.cancel();
    if (_geste == _Geste.pincement) {
      if (_doigts.isEmpty) {
        _geste = _Geste.aucun;
      } else if (_doigts.length >= 2) {
        _memoriserPince();
      } else {
        _geste = _Geste.fini;
      }
      return;
    }
    if (e is PointerCancelEvent) {
      _abandonner();
    } else if (_geste == _Geste.attente) {
      if (_clicDroit) {
        final f = _fil(_filSel);
        final i = _coudeEn(_versMonde(_appui));
        if (f != null && i >= 0) _retirerCoude(f, i);
      } else {
        _toucher(_appui);
      }
    } else {
      if (_enGlisse) {
        if (_geste == _Geste.segment) setState(() => _coudeSel = null);
        _enregistrerGlisse();
      }
    }
    final routage = _enGlisse;
    _geste = _Geste.aucun;
    if (routage) setState(() {});
  }

  void _longAppui() {
    if (!mounted || _geste != _Geste.attente || _debut != null) return;
    final monde = _versMonde(_appui);
    final sel = _fil(_filSel);
    final coude = _coudeEn(monde);
    if (sel != null && coude >= 0) {
      _geste = _Geste.fini;
      HapticFeedback.mediumImpact();
      _retirerCoude(sel, coude);
      return;
    }
    final f = _borneEn(monde) != null || _composantEn(monde) != null ? null : _filEn(monde);
    if (f != null) {
      _geste = _Geste.fini;
      HapticFeedback.mediumImpact();
      _ajouterCoude(f, monde);
    }
  }

  void _memoriserPince() {
    final p = _doigts.values.take(2).toList();
    _ecartDoigts = (p[0] - p[1]).distance;
    _milieuDoigts = (p[0] + p[1]) / 2;
  }

  void _pincer() {
    if (_doigts.length < 2) return;
    final p = _doigts.values.take(2).toList();
    final ecart = (p[0] - p[1]).distance;
    final milieu = (p[0] + p[1]) / 2;
    setState(() {
      _pan += milieu - _milieuDoigts;
      if (_ecartDoigts > 10) _zoomer(ecart / _ecartDoigts, milieu);
    });
    _ecartDoigts = ecart;
    _milieuDoigts = milieu;
  }

  void _zoomer(double f, Offset centre) {
    final avant = _versMonde(centre);
    _echelle = (_echelle * f).clamp(0.05, 8).toDouble();
    _pan = centre - avant * _echelle;
  }

  void _toucher(Offset ecran) {
    final monde = _versMonde(ecran);
    final maintenant = DateTime.now();
    final doubleToucher = maintenant.difference(_dernierToucher) < const Duration(milliseconds: 320) &&
        (ecran - _dernierPoint).distance < 24;
    _dernierToucher = maintenant;
    _dernierPoint = ecran;

    if (_debut == null) {
      final coude = _coudeEn(monde);
      if (coude >= 0) {
        setState(() => _coudeSel = coude);
        return;
      }
    }
    final b = _borneEn(monde);
    if (b != null) {
      _toucherBorne(b.borne);
      return;
    }
    if (_debut == null) {
      final k = _composantEn(monde);
      if (k != null) {
        _selectionner(comp: k.id);
        return;
      }
      final f = _filEn(monde);
      if (f != null) {
        if (doubleToucher && f.id == _filSel) {
          _ajouterCoude(f, monde);
        } else {
          _selectionner(fil: f.id);
        }
        return;
      }
    }
    // Point d'alimentation puis rail à points électriques.
    for (final a in c.layout.alimentations) {
      final pose = c.poseEmplacement(a.pos);
      if (pose != null && (pose.offset - monde).distance < math.max(14, 18 / _echelle)) {
        _choisirAlim(a);
        return;
      }
    }
    final r = c.railSous(monde);
    if (r != null && _afficherPlan && c.def(r.defId).pointsElectriques.isNotEmpty) {
      _choisirPointRail(r);
      return;
    }
    final d = _debut;
    if (d != null) {
      // Coude posé pendant le tirage d'un fil.
      final reperes = [if (_positionBorne(d) != null) _positionBorne(d)!, ..._coudesEnCours];
      setState(() => _coudesEnCours.add(aimanter(monde, reperes)));
      return;
    }
    _selectionner();
  }

  KeyEventResult _clavier(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent || !n.hasPrimaryFocus) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.keyR && _compSel != null) {
      _pivoter(_compSel!);
    } else if (e.logicalKey == LogicalKeyboardKey.delete && (_filSel != null || _compSel != null)) {
      final f = _fil(_filSel);
      if (f != null && _coudeSel != null) {
        _retirerCoude(f, _coudeSel!);
      } else if (f != null) {
        _supprimerFil(f.id);
      } else {
        _supprimerComposant(_compSel!);
      }
    } else if (e.logicalKey == LogicalKeyboardKey.escape && _debut != null) {
      _annulerFil();
    } else if (e.logicalKey == LogicalKeyboardKey.escape && (_filSel != null || _compSel != null)) {
      _selectionner();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _ajusterVue() {
    Rect? b;
    void inclure(Rect r) => b = b == null ? r : b!.expandToInclude(r);
    for (final k in cab.composants) {
      if (k.def != null) inclure(k.emprise);
    }
    for (final f in cab.fils) {
      for (final p in f.points) {
        inclure(Rect.fromCircle(center: p, radius: 4));
      }
    }
    for (final s in c.layout.support) {
      inclure(Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur));
    }
    final r = b ?? const Rect.fromLTWH(0, 0, 1000, 600);
    final e = math.min(_taille.width / (r.width + 60), _taille.height / (r.height + 60));
    setState(() {
      _echelle = e.clamp(0.05, 6).toDouble();
      _pan = Offset(_taille.width / 2, _taille.height / 2) - r.center * _echelle;
    });
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return LayoutBuilder(builder: (context, box) {
      _taille = box.biggest;
      if (!_vueInitialisee && _taille.width > 0) {
        _vueInitialisee = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ajusterVue();
        });
      }
      _actualiserRoutes();
      _actualiserEtiquettes();
      return Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _clavier,
        child: Stack(children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _descend,
              onPointerMove: _bouge,
              onPointerUp: _leve,
              onPointerCancel: _leve,
              onPointerPanZoomStart: (_) => _zoomPave = 1,
              onPointerPanZoomUpdate: (e) => setState(() {
                _pan += e.localPanDelta;
                _zoomer(e.scale / _zoomPave, e.localPosition);
                _zoomPave = e.scale;
              }),
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  setState(() => _zoomer(e.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12, e.localPosition));
                }
              },
              child: CustomPaint(size: Size.infinite, painter: _PeintreCablage(this, p)),
            ),
          ),
          Positioned.fill(
              child: SurbrillanceAlerte(
                  c: c,
                  cablage: true,
                  zones: _zonesAlerte,
                  cadrer: _cadrerZone,
                  versEcran: (m) => m * _echelle + _pan)),
          // Barre d'outils.
          Positioned(
            left: 10,
            top: 10,
            child: Container(
              decoration: BoxDecoration(
                color: p.surface.withAlpha(0xE0),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.bordure),
              ),
              padding: const EdgeInsets.all(4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                AncreTuto('cablage-ajouter', child: _outil(p, Ic.plus, 'Ajouter un composant', _paletteComposants)),
                AncreTuto(
                  'cablage-auto',
                  child: Tooltip(
                    message: 'Câblage automatique',
                    child: TextButton.icon(
                      key: const ValueKey('cablage-auto'),
                      onPressed: _cablageAuto,
                      icon: IconeFine(Ic.baguette, taille: 20, couleur: p.accent),
                      label: const Text('Auto'),
                    ),
                  ),
                ),
                AncreTuto(
                  'cablage-montage',
                  child: PopupMenuButton<int>(
                    key: const ValueKey('cablage-montage'),
                    tooltip: 'Montage et matériel',
                    icon: const IconeFine(Ic.livre, taille: 20),
                    onSelected: (v) => v == 0 ? dialogueMontage(context, c) : dialogueListeMateriel(context, c),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 0, child: Text('Assistant de montage')),
                      PopupMenuItem(value: 1, child: Text('Liste de matériel')),
                    ],
                  ),
                ),
                KeyedSubtree(
                  key: const ValueKey('cablage-zones'),
                  child: _outil(p, Ic.rectangle, 'Zones du câblage', () async {
                    final id = await dialogueZones(context, c);
                    if (mounted) setState(() => _zoneMobile = id);
                  }, actif: cab.zones.isNotEmpty),
                ),
                _outil(p, Ic.annuler, 'Annuler', c.peutAnnuler ? c.annuler : () {},
                    couleur: c.peutAnnuler ? null : p.texteFaible),
                _outil(p, Ic.retablir, 'Rétablir', c.peutRetablir ? c.retablir : () {},
                    couleur: c.peutRetablir ? null : p.texteFaible),
                _outil(p, Ic.ajuster, 'Ajuster la vue', _ajusterVue),
                Tooltip(
                  message: 'Ranger le câblage',
                  child: IconButton(
                      key: const ValueKey('cablage-ranger'),
                      onPressed: _ranger,
                      icon: Icon(Icons.auto_fix_high, size: 20, color: p.texteDoux)),
                ),
                Tooltip(
                  message: _etiqueter ? 'Dessiner les longs fils en entier' : 'Étiquettes pour les longs fils',
                  child: IconButton(
                      key: const ValueKey('cablage-etiquettes'),
                      onPressed: () => setState(() => _etiqueter = !_etiqueter),
                      icon: Icon(Icons.label_outline, size: 20, color: _etiqueter ? p.accent : p.texteDoux)),
                ),
                _outil(p, Ic.calques, _afficherPlan ? 'Masquer le plan des voies' : 'Afficher le plan des voies',
                    () => setState(() => _afficherPlan = !_afficherPlan),
                    actif: _afficherPlan),
                Tooltip(
                  message: 'Vérifier le câblage',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => dialogueAlertes(context, c),
                    child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(child: IconeAlertes([for (final x in _problemes) alerteCablage(c.layout, x)]))),
                  ),
                ),
              ]),
            ),
          ),
          if (_zoneMobile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: Center(
                child: FilledButton.icon(
                  key: const ValueKey('zone-deplacer-fin'),
                  onPressed: () => setState(() => _zoneMobile = null),
                  icon: const Icon(Icons.check),
                  label: Text('Glisser pour déplacer « ${_zoneParId(_zoneMobile)?.nom ?? ''} » — Terminer'),
                ),
              ),
            ),
          if (_debut != null) Positioned(left: 0, right: 0, bottom: 12, child: Center(child: _bandeauFil(p))),
          if (cab.composant(_compSel ?? '') != null || _fil(_filSel) != null)
            Positioned(
              right: 10,
              top: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: math.max(100, box.maxHeight - 20)),
                child: _panneau(p),
              ),
            ),
        ]),
      );
    });
  }

  Widget _bandeauFil(Pal p) => Material(
        color: p.accent,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text('Fil depuis ${_libelleBorne(_debut!)} — toucher l\'autre borne (le vide pose un coude)',
                  style: TextStyle(color: p.surAccent, fontSize: 13)),
            ),
            if (_coudesEnCours.isNotEmpty) ...[
              const SizedBox(width: 10),
              InkWell(
                  onTap: () => setState(() => _coudesEnCours.removeLast()),
                  child: Icon(Icons.undo, size: 20, color: p.surAccent)),
            ],
            const SizedBox(width: 10),
            InkWell(onTap: _annulerFil, child: Icon(Icons.close, size: 20, color: p.surAccent)),
          ]),
        ),
      );

  String _libelleBorne(Borne b) {
    for (final x in _bornes()) {
      if (x.borne == b) return x.libelle;
    }
    return b.cle;
  }

  Widget _outil(Pal p, Ic i, String aide, VoidCallback onTap,
      {bool actif = false, Color? couleur}) {
    return Tooltip(
      message: aide,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: IconeFine(i, taille: 20, couleur: couleur ?? (actif ? p.accent : p.texteDoux)),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ avertissements
  List<Rect> _zonesAlerte(Alerte a) {
    final res = <Rect>[
      for (final b in a.bornes)
        if (_positionBorne(b) != null) Rect.fromCircle(center: _positionBorne(b)!, radius: 12)
    ];
    final k = cab.composant(a.composant ?? '');
    if (k != null) res.add(k.emprise);
    for (final x in _bornes()) {
      final vise = (x.borne.genre == GenreBorne.rail && a.rails.contains(x.borne.element)) ||
          (x.borne.genre == GenreBorne.alimentation && x.borne.element == a.alimentation);
      if (vise) res.add(Rect.fromCircle(center: _positionBorne(x.borne)!, radius: 14));
    }
    if (res.isEmpty) return c.zonesAlerte(a); // élément sans borne : le rail
    return res;
  }

  void _cadrerZone(Rect z, Size _) => setState(() {
        if (_taille.isEmpty) return;
        _echelle = math
            .min(_taille.width / math.max(z.width * 1.6, 420), _taille.height / math.max(z.height * 1.6, 280))
            .clamp(0.05, 6)
            .toDouble();
        _pan = Offset(_taille.width / 2, _taille.height / 2) - z.center * _echelle;
      });

  Widget _panneau(Pal p) {
    final k = _compSel == null ? null : cab.composant(_compSel!);
    final fil = _fil(_filSel);
    return Container(
      width: 260,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface.withAlpha(0xF4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.bordure),
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (k != null) ..._panneauComposant(p, k),
          if (fil != null) ..._panneauFil(p, fil),
        ]),
      ),
    );
  }

  List<Widget> _panneauComposant(Pal p, ComposantInstance k) => [
        Text(k.def?.nom ?? k.type, style: TextStyle(fontSize: 12, color: p.texteFaible)),
        const SizedBox(height: 6),
        ChampNom(
          key: ValueKey('nom|${k.id}'),
          valeur: k.nom,
          label: 'Nom',
          valider: (v) {
            if (v != k.nom && identical(cab.composant(k.id), k)) c.appliquer(() => k.nom = v);
          },
        ),
        if (k.def?.categorie == 'relais')
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Module actif à l\'état bas', style: TextStyle(fontSize: 13)),
            value: k.params['actif_bas'] != false,
            onChanged: (v) => c.appliquer(() => k.params['actif_bas'] = v),
          ),
        if (k.type == 'bouton') ..._reglagesBouton(p, k),
        if (k.type == 'boitier_jouef') ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NumField(
              key: ValueKey('boitier-n|${k.id}'),
              label: 'Nombre d\'inverseurs',
              entier: true,
              immediat: true,
              largeur: 160,
              value: ((k.params['n'] as num?)?.toInt() ?? kBoitierDefaut).toDouble(),
              onChanged: (v) {
                if (v == null) return;
                final n = v.round().clamp(kBoitierMin, kBoitierMax);
                if (n == (k.params['n'] as num?)?.toInt()) return;
                c.appliquer(() {
                  k.params['n'] = n;
                  final d = boitierJouef(n);
                  // Les fils reliés aux cosses supprimées sont retirés.
                  cab.fils.removeWhere((f) => [f.a, f.b].any((b) =>
                      b.genre == GenreBorne.composant && b.element == k.id && d.broche(b.broche) == null));
                });
              },
            ),
          ),
          _note(p, 'Modèle : un commun (fil latéral) + 2 cosses A / B par inverseur. À vérifier au multimètre sur votre boîtier : relier le commun au 16 V ~, chaque cosse à une bobine d\'aiguillage.'),
        ],
        if (k.type == 'alim_12v' || k.type == 'alim_16vac')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NumField(
              key: ValueKey('tension|${k.id}'),
              label: k.type == 'alim_16vac' ? 'Tension alternative' : 'Tension continue',
              suffixe: 'V',
              immediat: true,
              largeur: 160,
              value: (k.params['tension'] as num?)?.toDouble() ?? (k.type == 'alim_16vac' ? 16 : 12),
              onChanged: (v) {
                if (v != null && v > 0 && v <= 48) c.appliquer(() => k.params['tension'] = v);
              },
            ),
          ),
        if (k.type == 'alim_12v')
          _note(p, 'Plage conseillée pour le L298N : ${c.layout.tensionMinV.toStringAsFixed(0)} à ${c.layout.tensionMaxV.toStringAsFixed(0)} V. Tension de rail plafonnée à ${c.layout.tensionRailMaxV.toStringAsFixed(0)} V.'),
        if (k.type == 'alim_16vac')
          _note(p, '16 V alternatif : uniquement vers les contacts de relais et les moteurs d\'aiguillage.'),
        if (k.def?.estCarte ?? false) ..._reglagesCarte(p, k),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _pivoter(k.id),
                icon: const IconeFine(Ic.tournerD, taille: 18),
                label: const Text('Pivoter 90°', overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          IconButton(
              tooltip: 'Supprimer le composant et ses fils',
              onPressed: () => _supprimerComposant(k.id),
              icon: IconeFine(Ic.poubelle, couleur: p.danger)),
        ]),
        if (k.type == 'perso')
          TextButton(
              onPressed: () async {
                final r = await _dialoguePerso(k.params);
                if (r != null) {
                  c.appliquer(() {
                    k.params
                      ..['nom'] = r['nom']
                      ..['broches'] = r['broches'];
                  });
                }
              },
              child: const Text('Broches…')),
      ];

  /// V5.9 : carte principale ou carte d'extension (Uno relié au Mega).
  List<Widget> _reglagesCarte(Pal p, ComposantInstance k) {
    final lay = c.layout;
    final ext = estExtension(k);
    final seule = !ext && [for (final x in cab.composants) if ((x.def?.estCarte ?? false) && !estExtension(x)) x].length < 2;
    final maitre = carteMaitre(lay);
    final zone = cab.zoneDe(k);
    return [
      if (!ext) _note(p, seule ? 'Carte principale (cible des programmes, export Arduino).' : 'Carte principale.'),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Carte d\'extension', style: TextStyle(fontSize: 13)),
            Text('Reliée à la carte principale, elle ajoute des broches.', style: TextStyle(fontSize: 11, color: p.texteDoux)),
          ]),
        ),
        Switch(
          key: ValueKey('carte-extension|${k.id}'),
          value: ext,
          onChanged: seule
              ? null
              : (v) => c.appliquer(() {
                    if (v) {
                      k.params['extension'] = true;
                      k.params['liaison'] = maitre?.type == 'arduino_mega' ? 'uart' : 'i2c';
                      k.params['serie'] = prochaineSerie(lay) ?? 2;
                      k.params['adresse'] = prochaineAdresse(lay);
                    } else {
                      for (final cle in const ['extension', 'liaison', 'serie', 'adresse']) {
                        k.params.remove(cle);
                      }
                    }
                  }),
        ),
      ]),
      if (ext) ...[
        const SizedBox(height: 4),
        SegmentedButton<LiaisonExt>(
          key: ValueKey('carte-liaison|${k.id}'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: LiaisonExt.uart, label: Text('Série')),
            ButtonSegment(value: LiaisonExt.i2c, label: Text('I2C')),
          ],
          selected: {liaisonDe(k)},
          onSelectionChanged: (s) => c.appliquer(() => k.params['liaison'] = s.first == LiaisonExt.i2c ? 'i2c' : 'uart'),
        ),
        if (liaisonDe(k) == LiaisonExt.uart)
          Row(children: [
            const Text('Port du Mega : ', style: TextStyle(fontSize: 13)),
            DropdownButton<int>(
              key: ValueKey('carte-serie|${k.id}'),
              value: kSerieMega.containsKey(serieDe(k)) ? serieDe(k) : 2,
              items: [
                for (final e in kSerieMega.entries)
                  DropdownMenuItem(value: e.key, child: Text('Serial${e.key} (TX ${e.value.$1} / RX ${e.value.$2})')),
              ],
              onChanged: (v) => c.appliquer(() => k.params['serie'] = v ?? 2),
            ),
          ])
        else
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: NumField(
              key: ValueKey('carte-adresse|${k.id}'),
              label: 'Adresse I2C',
              entier: true,
              immediat: true,
              largeur: 160,
              value: adresseDe(k).toDouble(),
              onChanged: (v) {
                if (v != null && v.round() != adresseDe(k)) c.appliquer(() => k.params['adresse'] = v.round());
              },
            ),
          ),
        _note(
            p,
            liaisonDe(k) == LiaisonExt.uart
                ? 'Croiser TX / RX avec le port choisi du Mega et relier les masses. Débrancher RX (broche 0) pour téléverser.'
                : 'Relier SDA / SCL aux broches 20 / 21 du Mega (A4 / A5 sur un Uno) et les masses.'),
        _note(p, zone == null ? 'Hors de toute zone : cette carte ne recevra aucun composant en câblage automatique.' : 'Zone : ${zone.nom}.'),
      ] else if (zone != null && cab.zones.isNotEmpty)
        _note(p, 'Zone : ${zone.nom}.'),
      _note(p, 'Environ ${capaciteBroches(k, lay)} entrées / sorties utilisables.'),
    ];
  }

  Widget _note(Pal p, String t) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(t, style: TextStyle(fontSize: 12, color: p.texteDoux)),
      );

  List<Widget> _reglagesBouton(Pal p, ComposantInstance k) {
    final cibles = ciblesBouton(c.layout, c.def);
    final cible = cibles.any((x) => x.$1 == k.params['cible']) ? k.params['cible'] as String : null;
    var etats = const <String>[];
    if (cible != null && cible.startsWith('aig:')) {
      final r = c.rail(cible.substring(4));
      if (r != null) {
        final d = c.def(r.defId);
        etats = [
          for (var e = 0; e < d.etats.length; e++)
            e < d.nomsEtats.length ? d.nomsEtats[e] : 'position ${e + 1}'
        ];
      }
    }
    final etat = (k.params['etat'] as num?)?.toInt() ?? 0;
    return [
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        key: ValueKey('cible|${k.id}|$cible'),
        initialValue: cible,
        isExpanded: true,
        decoration: decoChamp(context, label: 'Action du bouton'),
        items: [for (final x in cibles) DropdownMenuItem(value: x.$1, child: Text(x.$2))],
        onChanged: (v) => c.appliquer(() {
          k.params['cible'] = v;
          k.params['etat'] = 0;
        }),
      ),
      if (etats.isNotEmpty) ...[
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: ValueKey('etat|${k.id}|$cible|$etat'),
          initialValue: etat < etats.length ? etat : 0,
          isExpanded: true,
          decoration: decoChamp(context, label: 'Position demandée'),
          items: [for (var e = 0; e < etats.length; e++) DropdownMenuItem(value: e, child: Text(etats[e]))],
          onChanged: (v) => c.appliquer(() => k.params['etat'] = v ?? 0),
        ),
      ],
      _note(p, 'Câbler une borne sur une E/S de la carte et l\'autre sur GND.'),
      if (widget.session != null) ...[
        const SizedBox(height: 8),
        OutlinedButton(
          key: ValueKey('appui-${k.id}'),
          onPressed: () => _simulerAppui(k),
          child: const Text('Simuler l\'appui'),
        ),
      ],
    ];
  }

  /// Exécute l'action du bouton dans la simulation ; une action impossible
  /// affiche une erreur explicite et ne change rien.
  void _simulerAppui(ComposantInstance k) {
    final err = widget.session!.appuyerBouton(k.id);
    final m = ScaffoldMessenger.of(context);
    m.clearSnackBars();
    m.showSnackBar(SnackBar(
      content: Text(err ?? '${k.nom} : action exécutée.'),
      backgroundColor: err == null ? null : Colors.red.shade800,
      duration: Duration(seconds: err == null ? 2 : 6),
    ));
  }

  List<Widget> _panneauFil(Pal p, Fil fil) => [
        Text('Fil ${fil.id}', style: TextStyle(fontSize: 12, color: p.texteFaible)),
        const SizedBox(height: 4),
        Text('${_libelleBorne(fil.a)}  →  ${_libelleBorne(fil.b)}', style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in couleursProposees(fil, cab.fils))
            GestureDetector(
              key: ValueKey('couleur-${col.toRadixString(16)}'),
              onTap: () => c.appliquer(() => fil.couleur = col),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Color(col),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: fil.couleur == col ? p.texte : p.bordure, width: fil.couleur == col ? 3 : 1),
                ),
              ),
            ),
          Tooltip(
            message: 'Couleur personnalisée…',
            child: GestureDetector(
              key: const ValueKey('couleur-perso'),
              onTap: () async {
                final r = await dialogueCouleur(context, fil.couleur);
                if (r != null) c.appliquer(() => fil.couleur = r);
              },
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: p.bordureForte, width: 1.5),
                  gradient: const SweepGradient(colors: [
                    Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red
                  ]),
                ),
                child: const Icon(Icons.add, size: 16, color: Colors.white),
              ),
            ),
          ),
        ]),
        _note(p, 'Glisser un coude ou un segment. Appui long : ajouter / retirer un coude.'),
        Wrap(spacing: 4, children: [
          TextButton(
              onPressed: () {
                final t = _trace(fil);
                if (t == null) return;
                var best = 0;
                for (var i = 1; i + 1 < t.length; i++) {
                  if ((t[i + 1] - t[i]).distance > (t[best + 1] - t[best]).distance) best = i;
                }
                _ajouterCoude(fil, (t[best] + t[best + 1]) / 2);
              },
              child: const Text('Ajouter un coude')),
          if (_coudeSel != null && _coudeSel! < fil.points.length)
            TextButton(onPressed: () => _retirerCoude(fil, _coudeSel!), child: const Text('Retirer le coude')),
          if (fil.points.isNotEmpty)
            TextButton(
                onPressed: () {
                  c.appliquer(() => fil.points = []);
                  setState(() => _coudeSel = null);
                },
                child: const Text('Tracé automatique')),
        ]),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
              tooltip: 'Supprimer le fil',
              onPressed: () => _supprimerFil(fil.id),
              icon: IconeFine(Ic.poubelle, couleur: p.danger)),
        ),
      ];
}


/// Palette étendue + couleurs personnalisées déjà utilisées sur le plan +
/// la couleur du fil s'il en a une autre.
List<int> couleursProposees(Fil fil, [Iterable<Fil> autres = const []]) {
  final res = [...kCouleursFils];
  for (final x in [...autres, fil]) {
    if (!res.contains(x.couleur)) res.add(x.couleur);
  }
  return res;
}

/// Couleur personnalisée : code hexadécimal ou curseurs rouge / vert / bleu.
Future<int?> dialogueCouleur(BuildContext context, int initiale) {
  var r = (initiale >> 16) & 0xFF, g = (initiale >> 8) & 0xFF, b = initiale & 0xFF;
  final hexCtl = TextEditingController();
  String hex() => '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}'.toUpperCase();
  hexCtl.text = hex();
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        Widget curseur(String nom, int v, Color c, ValueChanged<int> f) => Row(children: [
              SizedBox(width: 18, child: Text(nom)),
              Expanded(
                child: Slider(
                  value: v.toDouble(),
                  max: 255,
                  activeColor: c,
                  onChanged: (x) => setS(() {
                    f(x.round());
                    hexCtl.text = hex();
                  }),
                ),
              ),
              SizedBox(width: 30, child: Text('$v')),
            ]);
        return AlertDialog(
          title: const Text('Couleur du fil'),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 40,
                decoration: BoxDecoration(
                    color: Color.fromARGB(255, r, g, b), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.grey)),
              ),
              const SizedBox(height: 8),
              curseur('R', r, Colors.red, (x) => r = x),
              curseur('V', g, Colors.green, (x) => g = x),
              curseur('B', b, Colors.blue, (x) => b = x),
              TextField(
                key: const ValueKey('couleur-hex'),
                controller: hexCtl,
                decoration: const InputDecoration(labelText: 'Code hexadécimal (#RRGGBB)'),
                onChanged: (t) {
                  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(t.trim());
                  if (m == null) return;
                  final v = int.parse(m.group(1)!, radix: 16);
                  setS(() {
                    r = (v >> 16) & 0xFF;
                    g = (v >> 8) & 0xFF;
                    b = v & 0xFF;
                  });
                },
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, 0xFF000000 | (r << 16) | (g << 8) | b),
                child: const Text('Valider')),
          ],
        );
      },
    ),
  );
}
