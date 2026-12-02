// V2 — Mode câblage : vue de dessus (2D) du plan atténué, avec les composants
// (Arduino, L298N, relais, lampes…) et les fils. Toucher une broche, puis une
// autre, crée un fil. Toucher un rail ouvre la liste de ses points électriques
// (bobines d'aiguillage, signal de détecteur, entrées de plaque…) ; toucher
// un point d'alimentation permet de choisir son rail gauche ou droit.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/layout_painter.dart' show cheminsDe;
import '../logic/cablage_validation.dart';
import '../logic/reseau_electrique.dart';
import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/electrique.dart';
import '../model/geometry.dart';
import '../model/layout.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';

class _BorneVue {
  final Borne borne;
  final Offset monde;
  final String type;
  final String libelle;
  const _BorneVue(this.borne, this.monde, this.type, this.libelle);
}

Color _couleurType(String t, Pal p) => switch (t) {
      'gpio' => const Color(0xFF2E86C1),
      'v5' || 'v3' || 'v12' || 'vin' || 'puissance' => const Color(0xFFC0392B),
      'gnd' => const Color(0xFF444444),
      'logique' || 'vcc' => const Color(0xFF8E44AD),
      'sortie' || 'rail' => const Color(0xFFE67E22),
      'contact' => const Color(0xFF16A085),
      'charge' => const Color(0xFFF1C40F),
      'bobine' || 'moteur' => const Color(0xFFE67E22),
      'signal' => const Color(0xFF27AE60),
      'commun' => const Color(0xFF444444),
      _ => p.texteFaible,
    };

class CablageView extends StatefulWidget {
  const CablageView({super.key, required this.c});
  final EditorController c;

  @override
  State<CablageView> createState() => _CablageViewState();
}

class _CablageViewState extends State<CablageView> {
  double _echelle = 0.35;
  Offset _pan = const Offset(30, 30);
  bool _vueInitialisee = false;
  String? _compSel;
  String? _filSel;
  Borne? _debut;
  bool _afficherPlan = true;
  // Geste en cours.
  String? _compDrag;
  Offset? _dragOffset;
  Offset? _origine;
  double _echellePrec = 1;
  List<Probleme> _problemes = const [];

  EditorController get c => widget.c;

  @override
  void initState() {
    super.initState();
    c.addListener(_maj);
    _valider();
  }

  @override
  void dispose() {
    c.removeListener(_maj);
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(_valider);
  }

  void _valider() {
    _problemes = validerCablage(c.layout, c.def, c.topo);
  }

  Offset _versMonde(Offset e) => (e - _pan) / _echelle;
  Offset _versEcran(Offset m) => m * _echelle + _pan;

  // ------------------------------------------------------------ bornes
  List<_BorneVue> _bornes() {
    final p = Pal.of(context);
    final res = <_BorneVue>[];
    for (final k in c.layout.cablage.composants) {
      final d = k.def;
      if (d == null) continue;
      for (final b in d.broches) {
        final pos = d.positionBroche(b.id);
        if (pos == null) continue;
        res.add(_BorneVue(Borne.composant(k.id, b.id), Offset(k.x + pos.$1, k.y + pos.$2), b.type,
            '${k.nom}.${b.nom}'));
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

  Offset? _positionBorne(Borne b) {
    switch (b.genre) {
      case GenreBorne.composant:
        final k = c.layout.cablage.composant(b.element);
        final pos = k?.def?.positionBroche(b.broche);
        return k == null || pos == null ? null : Offset(k.x + pos.$1, k.y + pos.$2);
      case GenreBorne.rail:
        for (final r in c.layout.rails) {
          if (r.id != b.element) continue;
          final pt = c.def(r.defId).pointElectrique(b.broche);
          return pt == null ? null : _pointRail(r, pt);
        }
        return null;
      case GenreBorne.alimentation:
        for (final a in c.layout.alimentations) {
          if (a.id != b.element) continue;
          final pose = c.poseEmplacement(a.pos);
          if (pose == null) return null;
          return pose.offset + pose.normaleGauche * (b.broche == 'g' ? 9 : -9);
        }
        return null;
    }
  }

  // ------------------------------------------------------------ actions
  String _idLibre(String prefixe, bool Function(String) existe) {
    var n = 1;
    while (existe('$prefixe$n')) {
      n++;
    }
    return '$prefixe$n';
  }

  void _ajouterComposant(String type, {Map<String, dynamic>? params, String? nom}) {
    final d = definitionComposant(type, params ?? {});
    if (d == null) return;
    final centre = _versMonde(Offset(_taille.width / 2, _taille.height / 2));
    final cab = c.layout.cablage;
    final id = _idLibre('K', (i) => cab.composant(i) != null);
    c.appliquer(() {
      cab.composants.add(ComposantInstance(
        id: id,
        type: type,
        nom: nom ?? '${d.nom.split(' ').first} ${cab.composants.where((k) => k.type == type).length + 1}',
        x: (centre.dx - d.largeur / 2).roundToDouble(),
        y: (centre.dy - d.hauteur / 2).roundToDouble(),
        params: {...d.parametresDefaut, ...?params}..removeWhere((k, v) => v == null),
      ));
    });
    setState(() {
      _compSel = id;
      _filSel = null;
    });
  }

  Future<void> _paletteComposants() async {
    final p = Pal.of(context);
    final choix = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Ajouter un composant'),
        children: [
          for (final d in kComposantsIntegres)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, d.type),
              child: Row(children: [
                IconeFine(d.estCarte ? Ic.puce : Ic.fil, couleur: p.texteDoux),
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

  Future<Map<String, dynamic>?> _dialoguePerso([Map<String, dynamic>? existant]) {
    final nom = TextEditingController(text: '${existant?['nom'] ?? 'Mon composant'}');
    final brochesInit = existant == null
        ? 'VCC : vcc\nGND : gnd\nIN : logique\nOUT : sortie'
        : ecrireBrochesTexte(composantPerso(existant).broches);
    final br = TextEditingController(text: brochesInit);
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Composant personnalisé'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: nom, decoration: decoChamp(context, label: 'Nom')),
            const SizedBox(height: 12),
            const Text('Une broche par ligne : « id : type ». Préfixer par < ou > pour le côté.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text('Types : ${kTypesBroches.join(', ')}', style: const TextStyle(fontSize: 11)),
            const SizedBox(height: 8),
            TextField(controller: br, maxLines: 9, decoration: decoChamp(context)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                    'nom': nom.text.trim().isEmpty ? 'Composant' : nom.text.trim(),
                    'broches': lireBrochesTexte(br.text),
                  }),
              child: const Text('OK')),
        ],
      ),
    );
  }

  void _supprimerComposant(String id) {
    c.appliquer(() {
      final cab = c.layout.cablage;
      cab.composants.removeWhere((k) => k.id == id);
      cab.fils.removeWhere((f) =>
          (f.a.genre == GenreBorne.composant && f.a.element == id) ||
          (f.b.genre == GenreBorne.composant && f.b.element == id));
    });
    setState(() => _compSel = null);
  }

  void _creerFil(Borne a, Borne b) {
    final cab = c.layout.cablage;
    if (a == b) return;
    if (cab.fils.any((f) => (f.a == a && f.b == b) || (f.a == b && f.b == a))) {
      _message('Ces deux bornes sont déjà reliées.');
      return;
    }
    final id = _idLibre('W', (i) => cab.fils.any((f) => f.id == i));
    final couleur = kCouleursFils[cab.fils.length % kCouleursFils.length];
    c.appliquer(() => cab.fils.add(Fil(id, a, b, couleur: couleur)));
    final pb = verifierFil(c.layout, c.def, cab.fils.last);
    if (pb != null) _message(pb.texte);
    setState(() => _filSel = id);
  }

  void _message(String t) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 4)));
  }

  void _toucherBorne(Borne b) {
    final d = _debut;
    if (d == null) {
      setState(() {
        _debut = b;
        _compSel = null;
        _filSel = null;
      });
    } else if (d == b) {
      setState(() => _debut = null);
    } else {
      setState(() => _debut = null);
      _creerFil(d, b);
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
  Size _taille = Size.zero;

  ComposantInstance? _composantEn(Offset monde, {bool entete = false}) {
    final liste = c.layout.cablage.composants.reversed;
    for (final k in liste) {
      final d = k.def;
      if (d == null) continue;
      final r = Rect.fromLTWH(k.x, k.y, d.largeur, entete ? kEnteteComposant : d.hauteur);
      if (r.contains(monde)) return k;
    }
    return null;
  }

  _BorneVue? _borneEn(Offset monde, List<_BorneVue> bornes) {
    final tol = math.max(7.0, 14 / _echelle);
    _BorneVue? best;
    var bd = tol;
    for (final b in bornes) {
      final d = (b.monde - monde).distance;
      if (d < bd) {
        bd = d;
        best = b;
      }
    }
    return best;
  }

  Path _cheminFil(Offset a, Offset b) {
    final dx = math.max(30.0, (b.dx - a.dx).abs() * 0.5);
    return Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
  }

  Fil? _filEn(Offset monde) {
    final tol = math.max(5.0, 10 / _echelle);
    for (final f in c.layout.cablage.fils.reversed) {
      final a = _positionBorne(f.a), b = _positionBorne(f.b);
      if (a == null || b == null) continue;
      final dx = math.max(30.0, (b.dx - a.dx).abs() * 0.5);
      for (var i = 0; i <= 24; i++) {
        final t = i / 24, u = 1 - t;
        final p0 = a, p1 = a + Offset(dx, 0), p2 = b - Offset(dx, 0), p3 = b;
        final pt = p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t);
        if ((pt - monde).distance < tol) return f;
      }
    }
    return null;
  }

  void _tap(Offset ecran) {
    final monde = _versMonde(ecran);
    final bornes = _bornes();
    final b = _borneEn(monde, bornes);
    if (b != null) {
      _toucherBorne(b.borne);
      return;
    }
    final k = _composantEn(monde);
    if (k != null) {
      setState(() {
        _compSel = k.id;
        _filSel = null;
        _debut = null;
      });
      return;
    }
    final f = _filEn(monde);
    if (f != null) {
      setState(() {
        _filSel = f.id;
        _compSel = null;
        _debut = null;
      });
      return;
    }
    // Point d'alimentation puis rail.
    for (final a in c.layout.alimentations) {
      final pose = c.poseEmplacement(a.pos);
      if (pose != null && (pose.offset - monde).distance < math.max(14, 18 / _echelle)) {
        _choisirAlim(a);
        return;
      }
    }
    final r = c.railSous(monde);
    if (r != null && _afficherPlan) {
      _choisirPointRail(r);
      return;
    }
    setState(() {
      _compSel = null;
      _filSel = null;
      _debut = null;
    });
  }

  void _ajusterVue() {
    final cab = c.layout.cablage;
    Rect? b;
    for (final k in cab.composants) {
      final d = k.def;
      if (d == null) continue;
      final r = Rect.fromLTWH(k.x, k.y, d.largeur, d.hauteur);
      b = b == null ? r : b.expandToInclude(r);
    }
    for (final s in c.layout.support) {
      final r = Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur);
      b = b == null ? r : b.expandToInclude(r);
    }
    b ??= const Rect.fromLTWH(0, 0, 1000, 600);
    final e = math.min(_taille.width / (b.width + 60), _taille.height / (b.height + 60));
    setState(() {
      _echelle = e.clamp(0.05, 6).toDouble();
      _pan = Offset(_taille.width / 2, _taille.height / 2) - b!.center * _echelle;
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
      final erreurs = _problemes.where((x) => x.niveau == Gravite.erreur).length;
      final avert = _problemes.where((x) => x.niveau == Gravite.avertissement).length;
      return Stack(children: [
        Positioned.fill(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                final avant = _versMonde(e.localPosition);
                setState(() {
                  _echelle = (_echelle * (e.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12)).clamp(0.05, 8).toDouble();
                  _pan = e.localPosition - avant * _echelle;
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _tap(d.localPosition),
              onScaleStart: (d) {
                _echellePrec = 1;
                final m = _versMonde(d.localFocalPoint);
                final k = d.pointerCount == 1 ? _composantEn(m, entete: true) : null;
                _compDrag = k?.id;
                _dragOffset = k == null ? null : m - Offset(k.x, k.y);
                _origine = k == null ? null : Offset(k.x, k.y);
                if (k != null) setState(() => _compSel = k.id);
              },
              onScaleUpdate: (d) {
                setState(() {
                  final cd = _compDrag;
                  if (cd != null && d.pointerCount == 1) {
                    final k = c.layout.cablage.composant(cd);
                    if (k != null) {
                      final m = _versMonde(d.localFocalPoint) - _dragOffset!;
                      k.x = (m.dx / 5).round() * 5.0;
                      k.y = (m.dy / 5).round() * 5.0;
                    }
                    return;
                  }
                  _pan += d.focalPointDelta;
                  if (d.pointerCount >= 2 && _echellePrec > 0) {
                    final f = d.scale / _echellePrec;
                    final nouv = (_echelle * f).clamp(0.05, 8).toDouble();
                    final avant = _versMonde(d.localFocalPoint);
                    _echelle = nouv;
                    _pan = d.localFocalPoint - avant * _echelle;
                    _echellePrec = d.scale;
                  }
                });
              },
              onScaleEnd: (_) {
                final cd = _compDrag;
                final k = cd == null ? null : c.layout.cablage.composant(cd);
                final o = _origine;
                if (k != null && o != null && (k.x != o.dx || k.y != o.dy)) {
                  // Position finale annulable : on rétablit l'origine puis on valide.
                  final fx = k.x, fy = k.y;
                  k.x = o.dx;
                  k.y = o.dy;
                  c.appliquer(() {
                    k.x = fx;
                    k.y = fy;
                  });
                }
                _compDrag = null;
              },
              child: CustomPaint(
                size: Size.infinite,
                painter: _PeintreCablage(this, p),
              ),
            ),
          ),
        ),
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
              _outil(p, Ic.plus, 'Ajouter un composant', _paletteComposants),
              _outil(p, Ic.ajuster, 'Ajuster la vue', _ajusterVue),
              _outil(p, Ic.calques, _afficherPlan ? 'Masquer le plan des voies' : 'Afficher le plan des voies',
                  () => setState(() => _afficherPlan = !_afficherPlan),
                  actif: _afficherPlan),
              _outil(p, Ic.attention, 'Vérifier le câblage', _afficherProblemes,
                  couleur: erreurs > 0 ? p.danger : (avert > 0 ? p.attention : null),
                  badge: erreurs + avert),
            ]),
          ),
        ),
        if (_debut != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Center(
              child: Material(
                color: p.accent,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Fil depuis ${_libelleBorne(_debut!)} — toucher l\'autre borne',
                        style: TextStyle(color: p.surAccent, fontSize: 13)),
                    const SizedBox(width: 8),
                    InkWell(
                        onTap: () => setState(() => _debut = null),
                        child: Icon(Icons.close, size: 18, color: p.surAccent)),
                  ]),
                ),
              ),
            ),
          ),
        if (_compSel != null || _filSel != null) Positioned(right: 10, top: 10, child: _panneau(p)),
      ]);
    });
  }

  String _libelleBorne(Borne b) {
    for (final x in _bornes()) {
      if (x.borne == b) return x.libelle;
    }
    return b.cle;
  }

  Widget _outil(Pal p, Ic i, String aide, VoidCallback onTap,
      {bool actif = false, Color? couleur, int badge = 0}) {
    return Tooltip(
      message: aide,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              child: IconeFine(i, taille: 20, couleur: couleur ?? (actif ? p.accent : p.texteDoux)),
            ),
          ),
        ),
      ),
    );
  }

  void _afficherProblemes() {
    final lignes = [
      for (final x in _problemes)
        '${x.niveau == Gravite.erreur ? '⛔' : (x.niveau == Gravite.avertissement ? '⚠' : 'ℹ')} ${x.texte}'
    ];
    afficherListe(context, 'Vérification du câblage', lignes.isEmpty ? ['Aucun problème détecté.'] : lignes);
  }

  Widget _panneau(Pal p) {
    final cab = c.layout.cablage;
    final k = _compSel == null ? null : cab.composant(_compSel!);
    Fil? fil;
    for (final f in cab.fils) {
      if (f.id == _filSel) fil = f;
    }
    return Container(
      width: 250,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface.withAlpha(0xF0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.bordure),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (k != null) ...[
          Text(k.def?.nom ?? k.type, style: TextStyle(fontSize: 12, color: p.texteFaible)),
          const SizedBox(height: 6),
          TextFormField(
            key: ValueKey('nom|${k.id}'),
            initialValue: k.nom,
            decoration: decoChamp(context, label: 'Nom'),
            onFieldSubmitted: (v) {
              if (v.trim().isNotEmpty && v != k.nom) c.appliquer(() => k.nom = v.trim());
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
          if (k.def?.estCarte ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Carte cible des programmes (export Arduino).',
                  style: TextStyle(fontSize: 12, color: p.texteDoux)),
            ),
          const SizedBox(height: 8),
          Row(children: [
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
            const Spacer(),
            IconButton(
                tooltip: 'Supprimer le composant et ses fils',
                onPressed: () => _supprimerComposant(k.id),
                icon: IconeFine(Ic.poubelle, couleur: p.danger)),
          ]),
        ],
        if (fil != null) ...[
          Text('Fil ${fil.id}', style: TextStyle(fontSize: 12, color: p.texteFaible)),
          const SizedBox(height: 4),
          Text('${_libelleBorne(fil.a)}  →  ${_libelleBorne(fil.b)}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final col in kCouleursFils)
              GestureDetector(
                onTap: () => c.appliquer(() => fil!.couleur = col),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Color(col),
                    shape: BoxShape.circle,
                    border: Border.all(color: fil.couleur == col ? p.texte : Colors.transparent, width: 2),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
                tooltip: 'Supprimer le fil',
                onPressed: () {
                  c.appliquer(() => cab.fils.removeWhere((f) => f.id == fil!.id));
                  setState(() => _filSel = null);
                },
                icon: IconeFine(Ic.poubelle, couleur: p.danger)),
          ),
        ],
      ]),
    );
  }
}

class _PeintreCablage extends CustomPainter {
  _PeintreCablage(this.s, this.p);
  final _CablageViewState s;
  final Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    final c = s.c;
    canvas.drawRect(Offset.zero & size, Paint()..color = p.canvas);
    canvas.save();
    canvas.translate(s._pan.dx, s._pan.dy);
    canvas.scale(s._echelle);
    final px = 1 / s._echelle;

    if (s._afficherPlan) {
      for (final r in c.layout.support) {
        final rect = Rect.fromLTWH(r.x, r.y, r.largeur, r.hauteur);
        canvas.drawRect(rect, Paint()..color = p.supportFond.withAlpha(0x80));
        canvas.drawRect(rect, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = px
          ..color = p.supportBord);
      }
      for (final r in c.layout.rails) {
        final dp = cheminsDe(c.def(r.defId));
        canvas.save();
        canvas.translate(r.x, r.y);
        canvas.rotate(r.cap * kDegToRad);
        final trait = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = kLargeurBallast
          ..color = p.ballastNeutre.withAlpha(0x55);
        for (final path in dp.centres) {
          canvas.drawPath(path, trait);
        }
        trait
          ..strokeWidth = math.max(1.2, px)
          ..color = p.railInactif;
        for (final path in dp.centres) {
          canvas.drawPath(path, trait);
        }
        canvas.restore();
      }
    }

    // Fils.
    final cab = c.layout.cablage;
    for (final f in cab.fils) {
      final a = s._positionBorne(f.a), b = s._positionBorne(f.b);
      if (a == null || b == null) continue;
      final sel = f.id == s._filSel;
      final path = s._cheminFil(a, b);
      if (sel) {
        canvas.drawPath(path, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(5.0, 6 * px)
          ..color = p.selection);
      }
      canvas.drawPath(path, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 2.2 * px)
        ..strokeCap = StrokeCap.round
        ..color = Color(f.couleur));
    }

    // Composants.
    for (final k in cab.composants) {
      final d = k.def;
      if (d == null) continue;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(k.x, k.y, d.largeur, d.hauteur), const Radius.circular(5));
      if (k.id == s._compSel) {
        canvas.drawRRect(rect.inflate(3 * px), Paint()..color = p.selection);
      }
      canvas.drawRRect(rect, Paint()..color = p.surface);
      canvas.drawRRect(rect, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, 1.2 * px)
        ..color = p.bordureForte);
      _texte(canvas, k.nom, Offset(k.x + 6, k.y + 4), 10, p.texte, bold: true, largeurMax: d.largeur - 10);
      _texte(canvas, d.nom, Offset(k.x + 6, k.y + 15), 6.5, p.texteFaible, largeurMax: d.largeur - 10);
      for (final b in d.broches) {
        final pos = d.positionBroche(b.id)!;
        final o = Offset(k.x + pos.$1, k.y + pos.$2);
        final cabl = cab.filsDe(Borne.composant(k.id, b.id)).isNotEmpty;
        canvas.drawCircle(o, 3.2, Paint()
          ..color = _couleurType(b.type, p)
          ..style = cabl ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1.2);
        final etiquette = b.nom + (b.pwm ? '~' : '');
        if (b.droite) {
          _texte(canvas, etiquette, Offset(o.dx - 6, o.dy - 4.2), 7, p.texteDoux, droite: true);
        } else {
          _texte(canvas, etiquette, Offset(o.dx + 6, o.dy - 4.2), 7, p.texteDoux);
        }
      }
    }

    // Points électriques des rails, alimentations.
    for (final b in s._bornes()) {
      if (b.borne.genre == GenreBorne.composant) continue;
      final cabl = cab.filsDe(b.borne).isNotEmpty;
      final r = math.max(3.0, 4 * px);
      canvas.drawCircle(b.monde, r, Paint()
        ..color = _couleurType(b.type, p)
        ..style = cabl ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, px));
    }
    // Problèmes : halo rouge sur les bornes concernées.
    for (final pb in s._problemes) {
      if (pb.niveau == Gravite.info) continue;
      for (final b in pb.bornes) {
        final o = s._positionBorne(b);
        if (o == null) continue;
        canvas.drawCircle(o, 7, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, 1.5 * px)
          ..color = pb.niveau == Gravite.erreur ? p.danger : p.attention);
      }
    }
    // Borne de départ d'un fil.
    final d = s._debut;
    if (d != null) {
      final o = s._positionBorne(d);
      if (o != null) {
        canvas.drawCircle(o, 8, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, 2 * px)
          ..color = p.accent);
      }
    }
    canvas.restore();
  }

  void _texte(Canvas canvas, String t, Offset o, double taille, Color col,
      {bool bold = false, bool droite = false, double? largeurMax}) {
    final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(fontSize: taille, color: col, fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: largeurMax ?? 200);
    tp.paint(canvas, droite ? Offset(o.dx - tp.width, o.dy) : o);
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _PeintreCablage o) => true;
}
