// Réglage de la table : rectangles dimensionnés et placés au millimètre, avec
// aperçu où on les fait glisser.
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../logic/table.dart';
import '../model/layout.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';
import '../tutoriel/ancres.dart';

class ResultatTable {
  final List<RectSupport> rectangles;
  final bool aVerifier;
  const ResultatTable(this.rectangles, this.aVerifier);
}

/// Nouveau réseau avec la table choisie. La forme par défaut laissée telle
/// quelle reste signalée « à vérifier ».
Layout nouveauReseau(String id, String nom, ResultatTable t) {
  final l = Layout.nouveau(id, nom);
  final parDefaut = memeTable(t.rectangles, tableParDefaut());
  l.support
    ..clear()
    ..addAll(t.rectangles);
  l.supportAVerifier = t.aVerifier || parDefaut;
  return l;
}

class TableScreen extends StatefulWidget {
  const TableScreen(
      {super.key, required this.initial, required this.aVerifier, required this.titre, required this.valider});
  final List<RectSupport> initial;
  final bool aVerifier;
  final String titre;
  final String valider; // libellé du bouton

  static Future<ResultatTable?> ouvrir(BuildContext context,
          {required List<RectSupport> initial, required bool aVerifier, required String titre, required String valider}) =>
      Navigator.of(context).push(MaterialPageRoute<ResultatTable>(
          settings: const RouteSettings(name: kRouteMasquee),
          builder: (_) => TableScreen(initial: initial, aVerifier: aVerifier, titre: titre, valider: valider)));

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  late final List<RectSupport> _table = copierTable(widget.initial);
  late bool _aVerifier = widget.aVerifier;
  int _sel = 0;
  Rect? _cadre; // figé pendant un glissement
  Offset _origine = Offset.zero, _cumul = Offset.zero;
  bool _glisse = false;
  double _echelle = 1;
  Offset _decalage = Offset.zero;

  RectSupport? get _choisi => _sel >= 0 && _sel < _table.length ? _table[_sel] : null;

  void _calculerVue(Size s) {
    final b = _cadre ?? empriseTable(_table) ?? const Rect.fromLTWH(0, 0, 2400, 1200);
    final z = b.inflate(150);
    _echelle = math.max(0.001, math.min(s.width / math.max(z.width, 1), s.height / math.max(z.height, 1)));
    _decalage = Offset(s.width / 2, s.height / 2) - z.center * _echelle;
  }

  int _sous(Offset ecran) {
    final m = (ecran - _decalage) / _echelle;
    if (_choisi != null && rectTable(_choisi!).contains(m)) return _sel;
    for (var i = _table.length - 1; i >= 0; i--) {
      if (rectTable(_table[i]).contains(m)) return i;
    }
    return -1;
  }

  void _ajouter(RectSupport r) => setState(() {
        _table.add(r);
        _sel = _table.length - 1;
      });

  void _modele(List<RectSupport> t) => setState(() {
        _table
          ..clear()
          ..addAll(t);
        _sel = 0;
        _cadre = null;
      });

  void _valider() {
    final e = erreurTable(_table);
    if (e != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
      return;
    }
    Navigator.of(context).pop(ResultatTable(copierTable(_table), _aVerifier));
  }

  Widget _apercu(Pal p) => LayoutBuilder(builder: (context, box) {
        _calculerVue(box.biggest);
        return GestureDetector(
          key: const ValueKey('apercu-table'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (d) => setState(() => _sel = _sous(d.localPosition)),
          onPanDown: (d) {
            final i = _sous(d.localPosition);
            if (i < 0) return;
            setState(() => _sel = i);
            _origine = Offset(_table[i].x, _table[i].y);
            _cumul = Offset.zero;
          },
          onPanStart: (d) {
            _glisse = _sous(d.localPosition) >= 0;
            if (_glisse) _cadre = empriseTable(_table);
          },
          onPanUpdate: (d) {
            final r = _choisi;
            if (!_glisse || r == null) return;
            _cumul += d.delta / _echelle;
            setState(() {
              r.x = aimanterTable(_origine.dx + _cumul.dx);
              r.y = aimanterTable(_origine.dy + _cumul.dy);
            });
          },
          onPanEnd: (_) => setState(() {
            _glisse = false;
            _cadre = null;
          }),
          child: CustomPaint(
              size: Size.infinite, painter: _PeintreTable(copierTable(_table), _sel, _echelle, _decalage, p)),
        );
      });

  Widget _reglages(Pal p) {
    final r = _choisi;
    final b = empriseTable(_table);
    Widget champ(String label, double v, ValueChanged<double> f) => NumField(
        key: ValueKey('table-$label-${identityHashCode(r)}'),
        label: label,
        suffixe: 'mm',
        value: v,
        immediat: true,
        largeur: 140,
        onChanged: (x) => setState(() => f(x ?? v)));
    return ListView(padding: const EdgeInsets.all(14), children: [
      Text('Modèles', style: TextStyle(fontSize: 12, color: p.texteFaible)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in kModelesTable.entries) ActionChip(label: Text(e.key), onPressed: () => _modele(e.value())),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < _table.length; i++)
          ChoiceChip(label: Text('Rectangle ${i + 1}'), selected: i == _sel, onSelected: (_) => setState(() => _sel = i)),
        ActionChip(
            avatar: const IconeFine(Ic.plus, taille: 14),
            label: const Text('Ajouter'),
            onPressed: () {
              final e = empriseTable(_table);
              _ajouter(RectSupport(e == null ? 0 : aimanterTable(e.right + 100), e == null ? 0 : e.top, 1000, 600));
            }),
      ]),
      if (r != null) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          champ('Largeur', r.largeur, (v) => r.largeur = v),
          champ('Longueur', r.hauteur, (v) => r.hauteur = v),
          champ('Position X', r.x, (v) => r.x = v),
          champ('Position Y', r.y, (v) => r.y = v),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: () => _ajouter(RectSupport(r.x + 100, r.y + 100, r.largeur, r.hauteur)),
              child: const Text('Dupliquer')),
          TextButton(
              onPressed: () => setState(() {
                    _table.removeAt(_sel);
                    _sel = math.min(_sel, _table.length - 1);
                  }),
              child: Text('Supprimer', style: TextStyle(color: p.danger))),
        ]),
      ],
      const SizedBox(height: 10),
      if (b != null)
        Text('Encombrement : ${b.width.round()} × ${b.height.round()} mm', style: TextStyle(color: p.texteDoux)),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: _aVerifier,
        title: const Text('Cotes à vérifier'),
        onChanged: (v) => setState(() => _aVerifier = v ?? false),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Scaffold(
      backgroundColor: p.fond,
      appBar: AppBar(title: Text(widget.titre), actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
        const SizedBox(width: 8),
        FilledButton(onPressed: _valider, child: Text(widget.valider)),
        const SizedBox(width: 12),
      ]),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final large = box.maxWidth > 720;
          return Flex(direction: large ? Axis.horizontal : Axis.vertical, children: [
            Expanded(child: ClipRect(child: _apercu(p))),
            SizedBox(width: large ? 340 : box.maxWidth, height: large ? box.maxHeight : box.maxHeight / 2, child: _reglages(p)),
          ]);
        }),
      ),
    );
  }
}

class _PeintreTable extends CustomPainter {
  _PeintreTable(this.table, this.sel, this.echelle, this.decalage, this.p);
  final List<RectSupport> table;
  final int sel;
  final double echelle;
  final Offset decalage;
  final Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    final rects = [
      for (final r in table)
        Rect.fromPoints(rectTable(r).topLeft * echelle + decalage, rectTable(r).bottomRight * echelle + decalage)
    ];
    for (final r in rects) {
      canvas.drawRect(r, Paint()..color = p.supportFond);
    }
    for (var i = 0; i < rects.length; i++) {
      canvas.drawRect(
          rects[i],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = i == sel ? 2.5 : 1.2
            ..color = i == sel ? p.accent : p.supportBord);
      final t = TextPainter(
        text: TextSpan(
            text: '${i + 1}\n${table[i].largeur.round()} × ${table[i].hauteur.round()}',
            style: TextStyle(fontSize: 12, color: p.texte)),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, rects[i].center - Offset(t.width / 2, t.height / 2));
    }
  }

  @override
  bool shouldRepaint(_PeintreTable a) => true;
}
