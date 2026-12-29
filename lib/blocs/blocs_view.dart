// V2 — Programmation par blocs (style Scratch) : palette par catégories,
// scripts empilés. V6.7 : tout se fait au glisser-déposer (palette → script,
// déplacement, palette = corbeille). Exécution simulée et export Arduino.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../logic/arduino_codegen.dart';
import '../logic/sim_session.dart';
import '../model/programme.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'choix_sur_plan.dart';

const Map<String, Color> _couleursCategories = {
  'evenement': Color(0xFFE5A100),
  'section': Color(0xFF4C8DFF),
  'aiguillage': Color(0xFF8E6BFF),
  'plaque': Color(0xFFD0599B),
  'sortie': Color(0xFF3FAE5A),
  'controle': Color(0xFFEE8A1F),
  'condition': Color(0xFF2FA4B8),
  'variable': Color(0xFFE0584A),
};

Color _couleurDe(BlocDef? d) => _couleursCategories[d?.categorie] ?? Colors.grey;

/// Ce qu'on glisse : un bloc et l'endroit d'où il vient.
class _Charge {
  final Bloc bloc;
  final List<Bloc>? origine; // liste d'un script
  final Bloc? porteur; // bloc dont c'est la condition
  final Script? script; // chapeau : tout le script
  const _Charge(this.bloc, {this.origine, this.porteur, this.script});
  bool get neuf => origine == null && porteur == null && script == null;
  bool get chapeau => bloc.def?.forme == FormeBloc.chapeau;
  bool get condition => bloc.def?.forme == FormeBloc.condition;
}

class _Slot {
  final List<Bloc> liste;
  final int index;
  const _Slot(this.liste, this.index);
  bool egal(_Slot? o) => o != null && identical(o.liste, liste) && o.index == index;
}

/// Glisser immédiat (sans appui long) : il démarre après quelques pixels, un
/// simple toucher reste un toucher. [horizontal] : au doigt, seul un geste vers
/// le côté glisse (la palette défile toujours de haut en bas).
class _Glissable extends Draggable<_Charge> {
  const _Glissable({
    required _Charge charge,
    required super.child,
    required super.feedback,
    super.childWhenDragging,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragCompleted,
    super.onDraggableCanceled,
    this.horizontal = false,
  }) : super(data: charge, dragAnchorStrategy: pointerDragAnchorStrategy, maxSimultaneousDrags: 1);
  final bool horizontal;

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      _Reconnaisseur(horizontal)..onStart = onStart;
}

class _Reconnaisseur extends MultiDragGestureRecognizer {
  _Reconnaisseur(this.horizontal) : super(debugOwner: null, allowedButtonsFilter: (b) => b == kPrimaryButton);
  final bool horizontal;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _EtatGlisser(event.position, event.kind, gestureSettings, horizontal);

  @override
  String get debugDescription => 'glisser un bloc';
}

class _EtatGlisser extends MultiDragPointerState {
  _EtatGlisser(super.initialPosition, super.kind, super.gestureSettings, this.horizontal);
  final bool horizontal;

  @override
  void checkForResolutionAfterMove() {
    final d = pendingDelta!;
    if (d.distance <= 6) return;
    if (horizontal && kind != PointerDeviceKind.mouse && d.dx.abs() <= d.dy.abs()) return;
    resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) => starter(initialPosition);
}

class BlocsView extends StatefulWidget {
  const BlocsView({super.key, required this.c, required this.session});
  final EditorController c;
  final SimSession session;

  @override
  State<BlocsView> createState() => _BlocsViewState();
}

class _BlocsViewState extends State<BlocsView> {
  String? _progId;
  _Slot? _survol; // où tombera le bloc glissé
  Bloc? _fantome; // le bloc glissé, montré à sa future place
  bool _enGlisse = false;
  Bloc? _sel;
  final ScrollController _scrollScripts = ScrollController();
  final GlobalKey _zoneScripts = GlobalKey();
  Timer? _defilement;
  Offset _pointeur = Offset.zero;
  final ScrollController _scrollPalette = ScrollController();

  EditorController get c => widget.c;

  Programme? get _prog {
    final l = c.layout.programmes;
    if (l.isEmpty) return null;
    for (final p in l) {
      if (p.id == _progId) return p;
    }
    return l.first;
  }

  @override
  void initState() {
    super.initState();
    c.addListener(_maj);
    widget.session.addListener(_maj);
  }

  @override
  void dispose() {
    c.removeListener(_maj);
    widget.session.removeListener(_maj);
    _scrollPalette.dispose();
    _scrollScripts.dispose();
    _defilement?.cancel();
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ programmes
  void _nouveauProgramme() async {
    final nom = await demanderTexte(context, 'Nom du programme', 'Programme ${c.layout.programmes.length + 1}');
    if (nom == null || nom.trim().isEmpty) return;
    var n = 1;
    while (c.layout.programmes.any((p) => p.id == 'P$n')) {
      n++;
    }
    final id = 'P$n';
    c.appliquer(() => c.layout.programmes.add(Programme(id: id, nom: nom.trim())));
    setState(() {
      _progId = id;
      _sel = null;
    });
  }

  void _renommer(Programme p) async {
    final nom = await demanderTexte(context, 'Nom du programme', p.nom);
    if (nom != null && nom.trim().isNotEmpty) c.appliquer(() => p.nom = nom.trim());
  }

  void _supprimerProgramme(Programme p) async {
    if (!await confirmer(context, 'Supprimer le programme « ${p.nom} » ?')) return;
    if (widget.session.programme == p) widget.session.arreter();
    c.appliquer(() => c.layout.programmes.removeWhere((x) => x.id == p.id));
    setState(() {
      _progId = null;
      _sel = null;
    });
  }

  // ------------------------------------------------------------ glisser-déposer
  bool _contient(Bloc b, List<Bloc> liste) {
    for (final x in b.tous()) {
      if (identical(x.corps, liste) || identical(x.sinon, liste)) return true;
    }
    return false;
  }

  /// Le bloc glissé peut-il entrer dans cette liste ?
  bool _entre(_Charge ch, List<Bloc> liste) => !ch.chapeau && !ch.condition && !_contient(ch.bloc, liste);

  void _survoler(_Charge ch, List<Bloc> liste, int index) {
    final s = _Slot(liste, index);
    if (s.egal(_survol)) return;
    setState(() {
      _survol = s;
      _fantome = ch.bloc;
    });
  }

  void _quitter(List<Bloc> liste, int index) {
    if (_Slot(liste, index).egal(_survol)) setState(() => _survol = null);
  }

  void _deposer(_Charge ch, List<Bloc> liste, int index) {
    if (!_entre(ch, liste)) return;
    final b = ch.bloc;
    c.appliquer(() {
      var i = index;
      final o = ch.origine;
      if (o != null) {
        final k = o.indexWhere((x) => identical(x, b));
        if (k >= 0) {
          o.removeAt(k);
          if (identical(o, liste) && k < i) i--;
        }
      }
      liste.insert(i.clamp(0, liste.length).toInt(), ch.neuf ? b.copie() : b);
    });
  }

  void _deposerCondition(_Charge ch, Bloc cible) {
    if (identical(ch.porteur, cible)) return;
    c.appliquer(() {
      cible.cond = ch.neuf ? ch.bloc.copie() : ch.bloc;
      ch.porteur?.cond = null;
    });
  }

  /// Chapeau : nouveau script, ou script existant déplacé avant [avant].
  void _deposerScript(_Charge ch, Programme p, {Script? avant}) {
    if (identical(ch.script, avant) && avant != null) return;
    c.appliquer(() {
      final s = ch.script ?? Script(blocs: [ch.bloc.copie()]);
      p.scripts.remove(s);
      final i = avant == null ? -1 : p.scripts.indexOf(avant);
      i < 0 ? p.scripts.add(s) : p.scripts.insert(i, s);
    });
  }

  void _supprimerCharge(_Charge ch, Programme p) {
    c.appliquer(() {
      if (ch.script != null) p.scripts.remove(ch.script);
      ch.porteur?.cond = null;
      ch.origine?.removeWhere((x) => identical(x, ch.bloc));
    });
    if (identical(_sel, ch.bloc)) setState(() => _sel = null);
  }

  void _debutGlisser(_Charge ch) {
    setState(() {
      _enGlisse = true;
      _fantome = ch.bloc;
      _survol = null;
    });
    // Défile quand le bloc approche du haut ou du bas.
    _pointeur = Offset.zero;
    _defilement?.cancel();
    _defilement = Timer.periodic(const Duration(milliseconds: 30), (_) {
      final box = _zoneScripts.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !_scrollScripts.hasClients || _pointeur == Offset.zero) return;
      final p = box.globalToLocal(_pointeur);
      if (p.dx < 0 || p.dx > box.size.width) return;
      final v = p.dy < 48 ? -14.0 : (p.dy > box.size.height - 48 ? 14.0 : 0.0);
      if (v == 0) return;
      final pos = _scrollScripts.position;
      _scrollScripts.jumpTo((pos.pixels + v).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble());
    });
  }

  void _finGlisser() {
    _defilement?.cancel();
    if (mounted) {
      setState(() {
        _enGlisse = false;
        _survol = null;
        _fantome = null;
      });
    }
  }

  Widget _apercu(Bloc b) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: _couleurDe(b.def), borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: _libelle(b)),
      );

  Widget _glissable(_Charge ch, Widget enfant, {Widget? pendant, bool horizontal = false}) => _Glissable(
        charge: ch,
        horizontal: horizontal,
        onDragStarted: () => _debutGlisser(ch),
        onDragUpdate: (d) => _pointeur = d.globalPosition,
        // Ces deux rappels restent appelés même si le bloc d'origine a disparu.
        onDragCompleted: _finGlisser,
        onDraggableCanceled: (_, __) => _finGlisser(),
        childWhenDragging: pendant,
        feedback: Transform.translate(
          offset: const Offset(-14, -16),
          child: Material(
            color: Colors.transparent,
            child: Opacity(opacity: 0.9, child: _apercu(ch.bloc)),
          ),
        ),
        child: enfant,
      );

  /// Un bloc entier sert de cible : moitié haute = avant, moitié basse = après
  /// (ou au début du corps pour une boucle / un « si »).
  Widget _cibleBloc(Widget enfant, Bloc b, List<Bloc> parent) {
    final forme = b.def?.forme;
    (List<Bloc>, int) place(BuildContext ctx, Offset global) {
      final box = ctx.findRenderObject() as RenderBox;
      final bas = box.globalToLocal(global).dy > box.size.height / 2;
      final i = parent.indexWhere((x) => identical(x, b));
      if (!bas && forme != FormeBloc.chapeau) return (parent, i);
      if (forme == FormeBloc.c || forme == FormeBloc.cSinon) return (b.corps, 0);
      return (parent, i + 1);
    }

    return Builder(
      builder: (ctx) => DragTarget<_Charge>(
        onWillAcceptWithDetails: (d) => d.data.condition
            ? kBlocsAvecCondition.contains(b.type) && !identical(d.data.porteur, b)
            : !identical(d.data.bloc, b) && _entre(d.data, parent),
        onMove: (d) {
          if (d.data.condition) return;
          final (l, i) = place(ctx, d.offset);
          if (_entre(d.data, l)) _survoler(d.data, l, i);
        },
        onLeave: (_) {
          if (_survol != null) setState(() => _survol = null);
        },
        onAcceptWithDetails: (d) {
          if (d.data.condition) {
            _deposerCondition(d.data, b);
          } else {
            final (l, i) = place(ctx, d.offset);
            _deposer(d.data, l, i);
          }
        },
        builder: (_, cand, __) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: cand.isNotEmpty && cand.first!.condition ? Border.all(color: Colors.white, width: 3) : null,
          ),
          child: enfant,
        ),
      ),
    );
  }

  /// Zone qui ajoute à la fin d'une liste (corps d'une boucle, fin d'un script).
  Widget _cibleFin(Widget enfant, List<Bloc> liste) => DragTarget<_Charge>(
        onWillAcceptWithDetails: (d) => _entre(d.data, liste),
        onMove: (d) => _survoler(d.data, liste, liste.length),
        onLeave: (d) => _quitter(liste, liste.length),
        onAcceptWithDetails: (d) => _deposer(d.data, liste, liste.length),
        builder: (_, __, ___) => enfant,
      );

  void _message(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 4)));

  // ------------------------------------------------------------ paramètres
  List<(dynamic, String)> _options(GenreParam g, Bloc b) {
    switch (g) {
      case GenreParam.section:
        final ids = c.topo.sectionParSegment.values.toSet().toList()..sort();
        return [for (final id in ids) (id, '${c.section(id)?.nom ?? id}')];
      case GenreParam.aiguillage:
        return [
          for (final r in c.layout.rails)
            if (c.def(r.defId).estAiguillage) (r.id, '${r.id} — ${c.def(r.defId).nom}')
        ];
      case GenreParam.etatAiguillage:
        final r = _railDe(b, 'aig');
        final n = r == null ? 2 : c.def(r.defId).etats.length;
        final noms = r == null ? const <String>[] : c.def(r.defId).nomsEtats;
        return [for (var i = 0; i < n; i++) (i, i < noms.length && noms[i].isNotEmpty ? '$i — ${noms[i]}' : 'position $i')];
      case GenreParam.plaque:
        return [
          for (final r in c.layout.rails)
            if (c.def(r.defId).estPlaque) (r.id, '${r.id} — ${c.def(r.defId).nom}')
        ];
      case GenreParam.voiePlaque:
        final r = _railDe(b, 'plaque');
        final n = r == null ? 3 : c.def(r.defId).etats.length;
        return [for (var i = 0; i < n; i++) (i, 'voie $i')];
      case GenreParam.detecteur:
        return [
          for (final r in c.layout.rails)
            if (c.def(r.defId).capteur != null) (r.id, '${r.id} — ${c.def(r.defId).nom}')
        ];
      case GenreParam.relais:
        return [
          for (final k in c.layout.cablage.composants)
            if (k.def?.categorie == 'relais') (k.id, k.nom)
        ];
      case GenreParam.canal:
        final id = '${b.p['relais'] ?? ''}';
        final k = c.layout.cablage.composant(id);
        final n = k == null ? 4 : k.def!.broches.where((x) => x.id.startsWith('IN')).length;
        return [for (var i = 1; i <= n; i++) (i, 'voie $i')];
      case GenreParam.lumiere:
        return [
          for (final k in c.layout.cablage.composants)
            if (k.type == 'led' || k.type == 'ampoule') (k.id, k.nom)
        ];
      case GenreParam.onOff:
        return const [(true, 'allumé / activé'), (false, 'éteint / relâché')];
      case GenreParam.sens:
        return const [('avant', 'avant'), ('arriere', 'arrière')];
      case GenreParam.operateur:
        return const [('=', '='), ('!=', '≠'), ('<', '<'), ('>', '>'), ('<=', '≤'), ('>=', '≥')];
      case GenreParam.variable:
      case GenreParam.nombre:
        return const [];
    }
  }

  dynamic _railDe(Bloc b, String cle) {
    final id = '${b.p[cle] ?? ''}';
    for (final r in c.layout.rails) {
      if (r.id == id) return r;
    }
    return null;
  }

  String _texteParam(Bloc b, ParamDef pd) {
    final v = b[pd.nom];
    switch (pd.genre) {
      case GenreParam.nombre:
        final x = v is num ? v.toDouble() : 0.0;
        final s = x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toString();
        return '$s${pd.suffixe == null ? '' : ' ${pd.suffixe}'}';
      case GenreParam.variable:
        return '$v';
      case GenreParam.section:
      case GenreParam.aiguillage:
      case GenreParam.plaque:
      case GenreParam.detecteur:
      case GenreParam.relais:
      case GenreParam.lumiere:
        if (v == null) return '…';
        for (final o in _options(pd.genre, b)) {
          if (o.$1 == v) return o.$2.split(' — ').first;
        }
        return '$v ?';
      default:
        for (final o in _options(pd.genre, b)) {
          // « 0 — droit » s'affiche « droit ».
          if (o.$1 == v) return o.$2.split(' — ').last;
        }
        return '$v';
    }
  }

  Future<void> _editerParam(Bloc b, ParamDef pd) async {
    if (pd.genre == GenreParam.nombre) {
      final v = b[pd.nom];
      final r = await demanderTexte(context, pd.nom, v is num ? '$v' : '0');
      final x = r == null ? null : double.tryParse(r.trim().replaceAll(',', '.'));
      if (x != null) c.appliquer(() => b.p[pd.nom] = x);
      return;
    }
    if (pd.genre == GenreParam.variable) {
      final r = await demanderTexte(context, 'Nom de la variable', '${b[pd.nom]}');
      if (r != null && r.trim().isNotEmpty) c.appliquer(() => b.p[pd.nom] = r.trim());
      return;
    }
    final opts = _options(pd.genre, b);
    if (opts.isEmpty) {
      _message(switch (pd.genre) {
        GenreParam.section => 'Aucune section : posez des coupures et alimentations dans le plan.',
        GenreParam.aiguillage => 'Aucun aiguillage dans le plan.',
        GenreParam.plaque => 'Aucune plaque tournante dans le plan.',
        GenreParam.detecteur => 'Aucun rail détecteur dans le plan.',
        GenreParam.relais => 'Aucun module relais : ajoutez-en un dans le câblage.',
        GenreParam.lumiere => 'Aucune LED / ampoule : ajoutez-en une dans le câblage.',
        _ => 'Aucun choix disponible.',
      });
      return;
    }
    final titre = switch (pd.genre) {
      GenreParam.aiguillage => 'Quel aiguillage ?',
      GenreParam.etatAiguillage => 'Quelle position ?',
      GenreParam.plaque => 'Quelle plaque ?',
      GenreParam.voiePlaque => 'Quelle voie ?',
      GenreParam.detecteur => 'Quel détecteur ?',
      GenreParam.section => 'Quelle section ?',
      _ => pd.nom,
    };
    final plan = reperesPlan(c, pd.genre, b, opts);
    final int? choix;
    if (plan != null) {
      final actuel = opts.indexWhere((o) => o.$1 == b[pd.nom]);
      choix = await choisirSurPlan(context,
          titre: titre,
          libelles: [for (final o in opts) o.$2],
          plan: plan,
          couleur: _couleurDe(b.def),
          initial: actuel < 0 ? null : actuel);
    } else {
      choix = await showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(titre),
          children: [
            for (var i = 0; i < opts.length; i++)
              SimpleDialogOption(onPressed: () => Navigator.pop(ctx, i), child: Text(opts[i].$2)),
          ],
        ),
      );
    }
    if (choix != null) {
      final v = opts[choix].$1;
      c.appliquer(() {
        b.p[pd.nom] = v;
        // Un changement d'aiguillage / plaque / relais remet l'état dépendant à 0 / 1.
        if (pd.nom == 'aig') b.p['etat'] = 0;
        if (pd.nom == 'plaque') b.p['voie'] = 0;
        if (pd.nom == 'relais') b.p['canal'] = 1;
      });
    }
  }

  Future<void> _choisirCondition(Bloc b) async {
    final defs = kBlocs.where((d) => d.forme == FormeBloc.condition).toList();
    final choix = await showDialog<BlocDef>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Condition'),
        children: [
          for (final d in defs)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, d),
              child: Text(d.libelle.replaceAll(RegExp(r'\{\w+\}'), '…')),
            ),
        ],
      ),
    );
    if (choix != null) c.appliquer(() => b.cond = Bloc.nouveau(choix.type));
  }

  // ------------------------------------------------------------ widgets blocs
  Widget _pastilleParam(Bloc b, ParamDef pd, Color col) {
    return GestureDetector(
      onTap: () => _editerParam(b, pd),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(0xE6),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(_texteParam(b, pd), style: TextStyle(fontSize: 13, color: col.withAlpha(0xFF), fontWeight: FontWeight.w600)),
      ),
    );
  }

  List<Widget> _libelle(Bloc b) {
    final d = b.def;
    if (d == null) return [Text('? ${b.type}', style: const TextStyle(color: Colors.white))];
    final col = _couleurDe(d);
    final res = <Widget>[];
    final re = RegExp(r'\{(\w+)\}');
    var pos = 0;
    for (final m in re.allMatches(d.libelle)) {
      if (m.start > pos) res.add(_t(d.libelle.substring(pos, m.start)));
      final pd = d.params.where((x) => x.nom == m.group(1)).firstOrNull;
      if (pd != null) res.add(_pastilleParam(b, pd, HSVColor.fromColor(col).withValue(0.55).toColor()));
      pos = m.end;
    }
    if (pos < d.libelle.length) res.add(_t(d.libelle.substring(pos)));
    return res;
  }

  Widget _t(String s) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Text(s, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500)),
      );

  Widget _emplacementCondition(Bloc b) {
    final cond = b.cond;
    if (cond == null) {
      return GestureDetector(
        onTap: () => _choisirCondition(b),
        child: DragTarget<_Charge>(
          onWillAcceptWithDetails: (d) => d.data.condition,
          onAcceptWithDetails: (d) => _deposerCondition(d.data, b),
          builder: (ctx, cand, _) => Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(cand.isNotEmpty ? 0x66 : 0x33),
              borderRadius: BorderRadius.circular(12),
              border: _enGlisse && _fantome?.def?.forme == FormeBloc.condition
                  ? Border.all(color: Colors.white, width: 2)
                  : null,
            ),
            child: const Text('condition ?', style: TextStyle(color: Colors.white70, fontSize: 13)),
          ),
        ),
      );
    }
    final col = _couleurDe(cond.def);
    Widget pastille() => Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: _libelle(cond)),
        );
    return _glissable(_Charge(cond, porteur: b), pastille(), pendant: Opacity(opacity: 0.3, child: pastille()));
  }

  Widget _slotW(List<Bloc> liste, int index) {
    final p = Pal.of(context);
    final actif = _Slot(liste, index).egal(_survol);
    final f = _fantome;
    return DragTarget<_Charge>(
      key: ValueKey('slot-${identityHashCode(liste)}-$index'),
      onWillAcceptWithDetails: (d) => _entre(d.data, liste),
      onMove: (d) => _survoler(d.data, liste, index),
      onLeave: (d) => _quitter(liste, index),
      onAcceptWithDetails: (d) => _deposer(d.data, liste, index),
      builder: (ctx, cand, _) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 14, minWidth: 180),
        child: actif && f != null
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Opacity(opacity: 0.45, child: IgnorePointer(child: _apercu(f))),
              )
            : Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  height: 4,
                  width: _enGlisse ? 160 : 28,
                  decoration: BoxDecoration(
                    color: _enGlisse ? p.accent.withAlpha(0x55) : p.bordure,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _liste(List<Bloc> blocs, {Script? script}) {
    final enfants = <Widget>[];
    final debut = script != null && blocs.isNotEmpty && blocs.first.def?.forme == FormeBloc.chapeau ? 1 : 0;
    for (var i = 0; i < blocs.length; i++) {
      if (i >= debut) enfants.add(_slotW(blocs, i));
      enfants.add(_blocW(blocs[i], blocs, script: i < debut ? script : null));
    }
    enfants.add(_slotW(blocs, blocs.length));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: enfants);
  }

  /// [script] : ce bloc est le chapeau de ce script.
  Widget _blocW(Bloc b, List<Bloc> parent, {Script? script}) {
    final d = b.def;
    final col = _couleurDe(d);
    final sel = identical(_sel, b);
    final forme = d?.forme ?? FormeBloc.instruction;
    Widget tete() => GestureDetector(
          onTap: () => setState(() => _sel = sel ? null : b),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: col,
              borderRadius: forme == FormeBloc.chapeau
                  ? const BorderRadius.only(
                      topLeft: Radius.circular(18), topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(6), bottomRight: Radius.circular(6))
                  : BorderRadius.circular(6),
              border: sel ? Border.all(color: Colors.white, width: 2) : null,
            ),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              ..._libelle(b),
              if (kBlocsAvecCondition.contains(b.type)) _emplacementCondition(b),
            ]),
          ),
        );

    Widget corps(List<Bloc> l) => Padding(
          padding: const EdgeInsets.only(left: 14),
          child: _cibleFin(
            Container(
              padding: const EdgeInsets.only(left: 8),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: col, width: 6))),
              child: _liste(l),
            ),
            l,
          ),
        );

    Widget contenu() {
      final entete = _cibleBloc(tete(), b, parent);
      if (forme != FormeBloc.c && forme != FormeBloc.cSinon) return entete;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        entete,
        corps(b.corps),
        if (forme == FormeBloc.cSinon) ...[
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(6)),
            child: _t('sinon'),
          ),
          corps(b.sinon),
        ],
        Container(
          width: 60,
          height: 10,
          decoration: BoxDecoration(color: col, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6))),
        ),
      ]);
    }

    return _glissable(
      _Charge(b, origine: script == null ? parent : null, script: script),
      contenu(),
      pendant: IgnorePointer(child: Opacity(opacity: 0.3, child: contenu())),
    );
  }

  // ------------------------------------------------------------ palette
  /// Liste continue de tous les blocs ; la couleur indique la catégorie.
  Widget _palette(Programme p, Pal pal) {
    final defs = [
      for (final k in kCategoriesBlocs) ...kBlocs.where((d) => d.categorie == k),
    ];
    final contenu = Container(
      width: 220,
      decoration: BoxDecoration(color: pal.surface, border: Border(right: BorderSide(color: pal.bordure))),
      child: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.bordure))),
          child: Wrap(spacing: 8, runSpacing: 2, children: [
            for (final k in kCategoriesBlocs)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: _couleursCategories[k], shape: BoxShape.circle)),
                const SizedBox(width: 3),
                Text(kLibellesCategoriesBlocs[k] ?? k, style: TextStyle(fontSize: 10, color: pal.texteDoux)),
              ]),
          ]),
        ),
        Expanded(
          child: Scrollbar(
            controller: _scrollPalette,
            child: ListView(
                key: const ValueKey('palette-blocs'),
                controller: _scrollPalette,
                padding: const EdgeInsets.all(8),
                children: [
                  for (final d in defs) _blocPalette(d),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Glisser un bloc dans un script.\nLe ramener ici le supprime.',
                        style: TextStyle(fontSize: 11, color: pal.texteFaible)),
                  ),
                ]),
          ),
        ),
      ]),
    );
    return contenu;
  }

  Widget _corbeille(Programme p, Pal pal, Widget contenu) => DragTarget<_Charge>(
        onWillAcceptWithDetails: (d) => !d.data.neuf,
        onAcceptWithDetails: (d) => _supprimerCharge(d.data, p),
        builder: (_, cand, __) => Stack(children: [
          contenu,
          if (cand.isNotEmpty)
            Positioned.fill(
              child: ColoredBox(
                color: pal.danger.withAlpha(0xD0),
                child: const Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.delete_outline, color: Colors.white, size: 40),
                    Text('Lâcher pour supprimer', style: TextStyle(color: Colors.white)),
                  ]),
                ),
              ),
            ),
        ]),
      );

  Widget _blocPalette(BlocDef d) {
    final texte = d.libelle.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => '…');
    final forme = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: _couleurDe(d),
        borderRadius: d.forme == FormeBloc.chapeau
            ? const BorderRadius.vertical(top: Radius.circular(14), bottom: Radius.circular(5))
            : (d.forme == FormeBloc.condition ? BorderRadius.circular(14) : BorderRadius.circular(5)),
      ),
      child: Text(texte, style: const TextStyle(color: Colors.white, fontSize: 13)),
    );
    return Padding(
      key: ValueKey('palette-${d.type}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Tooltip(
        message: d.aide,
        child: _glissable(_Charge(Bloc.nouveau(d.type)), forme, horizontal: true),
      ),
    );
  }

  // ------------------------------------------------------------ export
  void _exporter(Programme p) {
    final r = genererArduino(c.layout, c.def, c.topo, p);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Code Arduino — ${p.nom}'),
        content: SizedBox(
          width: 720,
          height: 480,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (r.avertissements.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('⚠ ${r.avertissements.join('\n⚠ ')}', style: const TextStyle(fontSize: 12)),
              ),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(r.code, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: r.code));
                if (ctx.mounted) Navigator.pop(ctx);
                _message('Code copié dans le presse-papiers.');
              },
              child: const Text('Copier')),
          TextButton(
              onPressed: () async {
                try {
                  final nom = Storage.nomFichier(p.nom).replaceAll('.json', '.ino');
                  final chemin = await Storage.exporter(nom, r.code);
                  if (chemin != null) _message('Enregistré : $chemin');
                } catch (e) {
                  _message('Enregistrement impossible : $e');
                }
              },
              child: const Text('Enregistrer…')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ panneau d'exécution
  Widget _panneauExecution(Pal pal) {
    final s = widget.session;
    final m = s.moteur;
    if (m == null) return const SizedBox.shrink();
    final detecteurs = [
      for (final r in c.layout.rails)
        if (c.def(r.defId).capteur != null) r.id
    ];
    TextStyle st = const TextStyle(fontSize: 12);
    return Container(
      width: 250,
      decoration: BoxDecoration(color: pal.surface, border: Border(left: BorderSide(color: pal.bordure))),
      child: ListView(padding: const EdgeInsets.all(10), children: [
        Text('Simulation — ${m.temps.toStringAsFixed(1)} s', style: const TextStyle(fontWeight: FontWeight.w600)),
        Row(children: [
          const Text('Vitesse', style: TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              value: s.vitesse.clamp(0.5, 10).toDouble(),
              min: 0.5,
              max: 10,
              onChanged: (v) => setState(() => s.vitesse = v),
            ),
          ),
          Text('×${s.vitesse.toStringAsFixed(1)}', style: st),
        ]),
        const SizedBox(height: 4),
        if (detecteurs.isNotEmpty) ...[
          Text('Détecteurs (toucher = passage d\'un train)', style: TextStyle(fontSize: 11, color: pal.texteFaible)),
          Wrap(spacing: 6, children: [
            for (final id in detecteurs)
              FilterChip(
                label: Text(id, style: const TextStyle(fontSize: 12)),
                selected: m.detecteursActifs.contains(id),
                onSelected: (_) => s.basculerDetecteur(id),
              ),
          ]),
        ],
        const SizedBox(height: 8),
        Text('Sections', style: TextStyle(fontSize: 11, color: pal.texteFaible)),
        for (final e in m.sections.entries)
          Text('${c.section(e.key)?.nom ?? e.key} : ${e.value.pct.round()} % ${e.value.avant ? '→' : '←'}', style: st),
        if (m.aiguillages.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Aiguillages', style: TextStyle(fontSize: 11, color: pal.texteFaible)),
          for (final e in m.aiguillages.entries) Text('${e.key} : position ${e.value}', style: st),
        ],
        if (m.plaques.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final e in m.plaques.entries) Text('Plaque ${e.key} : voie ${e.value}', style: st),
        ],
        if (m.relais.isNotEmpty || m.lumieres.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final e in m.relais.entries) Text('Relais ${e.key} : ${e.value ? 'collé' : 'relâché'}', style: st),
          for (final e in m.lumieres.entries) Text('Lumière ${e.key} : ${e.value ? 'allumée' : 'éteinte'}', style: st),
        ],
        if (m.variables.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final e in m.variables.entries) Text('${e.key} = ${e.value}', style: st),
        ],
        if (c.layout.trains.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final t in c.layout.trains)
            Text('${t.nom} : ${t.vitesseMmS > 0 ? '≈ ${t.vitesseMmS.round()} mm/s' : 'vitesse inconnue'}', style: st),
        ],
        const SizedBox(height: 8),
        Text('Journal', style: TextStyle(fontSize: 11, color: pal.texteFaible)),
        for (final l in m.journal.reversed.take(30)) Text(l, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
      ]),
    );
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final p = _prog;
    final s = widget.session;
    final cartes = [
      for (final k in c.layout.cablage.composants)
        if (k.def?.estCarte ?? false) k
    ];
    return Column(children: [
      Container(
        height: 48,
        padding: const EdgeInsets.only(left: 8, right: 8),
        decoration: BoxDecoration(color: pal.surface, border: Border(bottom: BorderSide(color: pal.bordure))),
        child: Row(children: [
          if (c.layout.programmes.isEmpty)
            const Text('Aucun programme')
          else
            DropdownButton<String>(
              value: p?.id,
              underline: const SizedBox.shrink(),
              items: [for (final x in c.layout.programmes) DropdownMenuItem(value: x.id, child: Text(x.nom))],
              onChanged: (v) => setState(() {
                _progId = v;
                          _sel = null;
              }),
            ),
          IconButton(tooltip: 'Nouveau programme', onPressed: _nouveauProgramme, icon: const IconeFine(Ic.plus)),
          if (p != null) ...[
            IconButton(tooltip: 'Renommer', onPressed: () => _renommer(p), icon: const IconeFine(Ic.crayon)),
            IconButton(
                tooltip: 'Supprimer le programme',
                onPressed: () => _supprimerProgramme(p),
                icon: IconeFine(Ic.poubelle, couleur: pal.danger)),
            const SizedBox(width: 8),
            if (cartes.isNotEmpty)
              DropdownButton<String>(
                value: cartes.any((k) => k.id == p.carte) ? p.carte : null,
                hint: const Text('Carte cible', style: TextStyle(fontSize: 13)),
                underline: const SizedBox.shrink(),
                items: [for (final k in cartes) DropdownMenuItem(value: k.id, child: Text(k.nom))],
                onChanged: (v) => c.appliquer(() => p.carte = v),
              ),
            const Spacer(),
            TextButton.icon(
                onPressed: () => _exporter(p),
                icon: const IconeFine(Ic.exporter),
                label: const Text('Code Arduino')),
            const SizedBox(width: 8),
            s.actif && s.programme == p
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: pal.danger),
                    onPressed: s.arreter,
                    icon: const IconeFine(Ic.arret, couleur: Colors.white),
                    label: const Text('Arrêter'))
                : FilledButton.icon(
                    onPressed: () => s.demarrer(p),
                    icon: const IconeFine(Ic.lecture, couleur: Colors.white),
                    label: const Text('Exécuter')),
          ],
        ]),
      ),
      Expanded(
        child: p == null
            ? Center(
                child: FilledButton(onPressed: _nouveauProgramme, child: const Text('Créer un programme')))
            : Row(children: [
                _corbeille(p, pal, _palette(p, pal)),
                Expanded(
                  key: _zoneScripts,
                  child: Stack(children: [
                    Positioned.fill(
                        // Un chapeau lâché dans le vide crée un script.
                        child: DragTarget<_Charge>(
                      onWillAcceptWithDetails: (d) => d.data.chapeau,
                      onAcceptWithDetails: (d) => _deposerScript(d.data, p),
                      builder: (_, __, ___) =>
                          ListView(controller: _scrollScripts, padding: const EdgeInsets.fromLTRB(16, 12, 16, 160), children: [
                        for (final (i, script) in p.scripts.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: DragTarget<_Charge>(
                              onWillAcceptWithDetails: (d) =>
                                  d.data.chapeau || _entre(d.data, script.blocs),
                              onMove: (d) {
                                if (!d.data.chapeau) _survoler(d.data, script.blocs, script.blocs.length);
                              },
                              onLeave: (_) => _quitter(script.blocs, script.blocs.length),
                              onAcceptWithDetails: (d) => d.data.chapeau
                                  ? _deposerScript(d.data, p, avant: script)
                                  : _deposer(d.data, script.blocs, script.blocs.length),
                              builder: (_, __, ___) => Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: pal.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: script.executable ? pal.bordure : pal.attention),
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Text('Script ${i + 1}', style: TextStyle(fontSize: 11, color: pal.texteFaible)),
                                  if (!script.executable)
                                    Text('  — sans événement de départ : ignoré',
                                        style: TextStyle(fontSize: 11, color: pal.attention)),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () => c.appliquer(() => p.scripts.removeAt(i)),
                                    child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: IconeFine(Ic.poubelle, taille: 16, couleur: pal.danger)),
                                  ),
                                ]),
                                _liste(script.blocs, script: script),
                              ]),
                            ),
                            ),
                          ),
                        if (p.scripts.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text('Glissez ici un événement (jaune) de la palette pour commencer un script.',
                                style: TextStyle(color: pal.texteDoux)),
                          ),
                      ]),
                    )),
                    if (_sel != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 12,
                        child: Center(
                          child: Material(
                            elevation: 3,
                            borderRadius: BorderRadius.circular(22),
                            color: pal.surface,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              TextButton.icon(
                                  onPressed: _dupliquerSel,
                                  icon: const IconeFine(Ic.dupliquer),
                                  label: const Text('Dupliquer')),
                              TextButton.icon(
                                  onPressed: _supprimerSel,
                                  icon: IconeFine(Ic.poubelle, couleur: pal.danger),
                                  label: Text('Supprimer', style: TextStyle(color: pal.danger))),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
                _panneauExecution(pal),
              ]),
      ),
    ]);
  }

  /// Retrouve la liste qui contient le bloc sélectionné.
  List<Bloc>? _parentDe(Bloc b, Programme p) {
    List<Bloc>? res;
    void cherche(List<Bloc> l) {
      for (final x in l) {
        if (identical(x, b)) res = l;
        cherche(x.corps);
        cherche(x.sinon);
      }
    }

    for (final s in p.scripts) {
      cherche(s.blocs);
    }
    return res;
  }

  void _dupliquerSel() {
    final p = _prog, b = _sel;
    if (p == null || b == null) return;
    final l = _parentDe(b, p);
    if (l == null) return;
    final i = l.indexWhere((x) => identical(x, b));
    c.appliquer(() => l.insert(i + 1, b.copie()));
  }

  void _supprimerSel() {
    final p = _prog, b = _sel;
    if (p == null || b == null) return;
    final l = _parentDe(b, p);
    if (l == null) return;
    c.appliquer(() => l.removeWhere((x) => identical(x, b)));
    setState(() => _sel = null);
  }
}
