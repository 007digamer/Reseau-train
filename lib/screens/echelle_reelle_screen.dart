// V6 : affichage d'un rail à l'échelle 1:1, pour poser la vraie pièce sur
// l'écran, ajuster les cotes jusqu'à la superposition, ou tracer une courbe.
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../editor/layout_painter.dart';
import '../logic/geometrie_rail.dart';
import '../model/geometry.dart';
import '../model/track_def.dart';
import '../services/storage.dart';
import '../theme/theme.dart';

const String _cleEchelle = 'px_par_mm';

/// Pixels logiques par millimètre avant étalonnage (valeur approximative).
double get _echelleParDefaut => Platform.isAndroid ? 5.0 : 96 / 25.4;

/// Cotes ajustables en direct : clé, libellé, unité.
const _cotes = [
  ('longueur', 'Longueur', 'mm'),
  ('rayon', 'Rayon', 'mm'),
  ('angle', 'Angle', '°'),
  ('rayon2', 'Rayon 2', 'mm'),
  ('angle2', 'Angle 2', '°'),
  ('diametre', 'Ø pont', 'mm'),
  ('diametre_fosse', 'Ø fosse', 'mm'),
];

class EchelleReelleScreen extends StatefulWidget {
  const EchelleReelleScreen(
      {super.key, required this.json, this.tracer = false, this.pxParMm});

  /// Définition du type à afficher (copiée, jamais modifiée).
  final Map<String, dynamic> json;

  /// Ouvre directement le tracé d'une courbe par 3 points.
  final bool tracer;

  /// Échelle imposée (tests) ; sinon celle enregistrée.
  final double? pxParMm;

  /// L'écran renvoie les cotes modifiées (Map), ou null.
  @override
  State<EchelleReelleScreen> createState() => _EchelleReelleScreenState();
}

class _EchelleReelleScreenState extends State<EchelleReelleScreen> {
  late final Map<String, dynamic> _json = Map<String, dynamic>.of(widget.json);
  final Map<String, double> _modifs = {};
  late bool _tracer = widget.tracer;
  late double _pxParMm = widget.pxParMm ?? _echelleParDefaut;
  late bool _etalonne = widget.pxParMm != null;
  Offset _pan = Offset.zero;
  double _rotation = 0; // degrés
  double _rotationDepart = 0;
  bool _verrou = false;
  bool _panneau = true;
  int _pas = 1; // 0 fin, 1 moyen, 2 gros
  Repere _repere = Repere.exterieurRailExterieur;
  List<Offset>? _points; // tracé, en pixels de la zone de dessin
  int? _saisi;
  Size _zone = Size.zero;
  TrackDef? _dernierValide;

  @override
  void initState() {
    super.initState();
    if (widget.pxParMm == null) _charger();
  }

  Future<void> _charger() async {
    final v = (await Storage.lireParametres())[_cleEchelle];
    if (!mounted || v is! num || v <= 0) return;
    setState(() {
      _pxParMm = v.toDouble();
      _etalonne = true;
    });
  }

  TrackDef? get _def {
    try {
      return _dernierValide = TrackDef.fromJson(_json);
    } on FormatException {
      return _dernierValide;
    }
  }

  Future<void> _etalonner() async {
    final v = await Navigator.of(context).push<double>(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => _Etalonnage(_pxParMm)));
    if (v == null || !mounted) return;
    final p = await Storage.lireParametres();
    p[_cleEchelle] = v;
    await Storage.sauverParametres(p);
    if (!mounted) return;
    setState(() {
      _pxParMm = v;
      _etalonne = true;
    });
  }

  void _regler(String cle, double v) {
    if (v <= 0 || ((cle == 'angle' || cle == 'angle2') && v > 180)) return;
    setState(() {
      final a = arrondi(v, 2);
      _json[cle] = a;
      _modifs[cle] = a;
    });
  }

  List<Offset> _pointsInitiaux(Size s) => [
        Offset(s.width * 0.3, s.height * 0.55),
        Offset(s.width * 0.5, s.height * 0.45),
        Offset(s.width * 0.7, s.height * 0.55),
      ];

  Courbe? get _trace {
    final pts = _points;
    if (pts == null) return null;
    final voie = _def?.voie ?? kEcartement;
    return courbeDepuisPoints(pts[0] / _pxParMm, pts[1] / _pxParMm, pts[2] / _pxParMm,
        decalage: decalageRepere(_repere, voie));
  }

  void _utiliserTrace(Courbe c, double angle) {
    _regler('rayon', arrondi(c.rayon, 1));
    _regler('angle', angle);
    setState(() => _tracer = false);
  }

  void _debutGeste(ScaleStartDetails d) {
    _rotationDepart = _rotation;
    _saisi = null;
    final pts = _points;
    if (!_tracer || pts == null || d.pointerCount > 1) return;
    var mieux = 70.0;
    for (var i = 0; i < pts.length; i++) {
      final dist = (pts[i] - d.localFocalPoint).distance;
      if (dist < mieux) {
        mieux = dist;
        _saisi = i;
      }
    }
  }

  void _geste(ScaleUpdateDetails d) {
    if (_verrou) return;
    setState(() {
      final i = _saisi;
      if (i != null) {
        // Déplacement relatif : le doigt n'a pas besoin de cacher le point.
        _points![i] += d.focalPointDelta;
      } else {
        _pan += d.focalPointDelta;
        if (d.pointerCount > 1) _rotation = _rotationDepart + d.rotation / kDegToRad;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final d = _def;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (fait, _) {
        if (!fait && !_verrou) _fermer();
      },
      child: Scaffold(
        backgroundColor: p.canvas,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            _zone = c.biggest;
            if (_tracer) _points ??= _pointsInitiaux(_zone);
            final trace = _tracer ? _trace : null;
            return Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _debutGeste,
                  onScaleUpdate: _geste,
                  child: CustomPaint(
                    painter: _ReelPainter(
                      d: _tracer ? null : d,
                      pal: p,
                      pxParMm: _pxParMm,
                      pan: _pan,
                      rotation: _rotation,
                      points: _tracer ? List.of(_points!) : null,
                      trace: trace,
                      decalage: decalageRepere(_repere, d?.voie ?? kEcartement),
                      voie: d?.voie ?? kEcartement,
                    ),
                  ),
                ),
              ),
              if (_verrou)
                Positioned(
                  top: 8,
                  right: 8,
                  child: OutlinedButton.icon(
                    onPressed: () {},
                    onLongPress: () => setState(() => _verrou = false),
                    icon: const Icon(Icons.lock, size: 16),
                    label: const Text('Appui long pour déverrouiller'),
                  ),
                )
              else ...[
                Positioned(top: 4, left: 4, right: 4, child: _barre(p)),
                if (!_etalonne)
                  Positioned(
                    top: 52,
                    right: 8,
                    child: TextButton(
                      onPressed: _etalonner,
                      child: Text('Écran non étalonné : taille approximative',
                          style: TextStyle(color: p.attention)),
                    ),
                  ),
                if (_panneau || _tracer)
                  Positioned(left: 8, bottom: 8, child: _tracer ? _panneauTrace(p, trace) : _panneauCotes(p)),
              ],
            ]);
          }),
        ),
      ),
    );
  }

  void _fermer() => Navigator.of(context)
      .pop(_modifs.isEmpty ? null : Map<String, dynamic>.of(_modifs));

  Widget _barre(Pal p) {
    Widget bouton(IconData i, String aide, VoidCallback f, {bool actif = false}) => IconButton(
        tooltip: aide,
        onPressed: f,
        color: actif ? p.attention : p.texte,
        icon: Icon(i, size: 20));
    final courbe = _json['gabarit'] == 'courbe';
    return Row(children: [
      bouton(Icons.arrow_back, _modifs.isEmpty ? 'Retour' : 'Retour (garder les cotes)', _fermer),
      Flexible(
        child: Text('${_json['nom'] ?? _json['id']} · 1:1',
            overflow: TextOverflow.ellipsis, style: TextStyle(color: p.texte, fontSize: 14)),
      ),
      const Spacer(),
      if (courbe)
        bouton(Icons.timeline, 'Tracer par 3 points', () => setState(() => _tracer = !_tracer),
            actif: _tracer),
      bouton(Icons.rotate_left, 'Tourner −5°', () => setState(() => _rotation -= 5)),
      bouton(Icons.rotate_right, 'Tourner +5°', () => setState(() => _rotation += 5)),
      bouton(Icons.center_focus_strong, 'Recentrer', () {
        setState(() {
          _pan = Offset.zero;
          _rotation = 0;
          if (_tracer) _points = _pointsInitiaux(_zone);
        });
      }),
      bouton(Icons.straighten, 'Étalonner l\'écran', _etalonner),
      bouton(Icons.tune, 'Afficher ou masquer les cotes', () => setState(() => _panneau = !_panneau)),
      bouton(Icons.lock_open, 'Verrouiller (rail posé)', () => setState(() => _verrou = true)),
    ]);
  }

  Widget _cadre(Pal p, List<Widget> enfants) => Container(
        width: 270,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: p.surface.withAlpha(235),
          border: Border.all(color: p.bordure),
          borderRadius: BorderRadius.circular(kRayon),
        ),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: enfants),
      );

  Widget _panneauCotes(Pal p) {
    final gab = _json['gabarit'] as String?;
    final champs = kChampsGabarit[gab] ?? const <String>[];
    final lignes = <Widget>[
      for (final (cle, label, unite) in _cotes)
        if (champs.contains(cle) && _json[cle] is num)
          Row(children: [
            SizedBox(width: 72, child: Text(label, style: TextStyle(fontSize: 12.5, color: p.texteDoux))),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '$label −',
              onPressed: () => _regler(cle, (_json[cle] as num).toDouble() - _increment(unite)),
              icon: const Icon(Icons.remove, size: 18),
            ),
            Expanded(
              child: Text('${nombre((_json[cle] as num).toDouble())} $unite',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: p.texte)),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '$label +',
              onPressed: () => _regler(cle, (_json[cle] as num).toDouble() + _increment(unite)),
              icon: const Icon(Icons.add, size: 18),
            ),
          ]),
    ];
    if (lignes.isEmpty) return const SizedBox.shrink();
    return _cadre(p, [
      ...lignes,
      Wrap(spacing: 4, children: [
        for (final (i, nom) in const [(0, 'fin'), (1, 'moyen'), (2, 'gros')])
          ChoiceChip(
            label: Text(nom, style: const TextStyle(fontSize: 11.5)),
            selected: _pas == i,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _pas = i),
          ),
      ]),
    ]);
  }

  double _increment(String unite) =>
      unite == '°' ? const [0.25, 1.0, 5.0][_pas] : const [0.5, 2.0, 10.0][_pas];

  Widget _panneauTrace(Pal p, Courbe? c) {
    final std = c == null ? null : angleStandard(c.angle);
    return _cadre(p, [
      Text('Place 1 et 3 aux bouts, 2 au milieu, le long de :',
          style: TextStyle(fontSize: 12, color: p.texteDoux)),
      DropdownButton<Repere>(
        isExpanded: true,
        isDense: true,
        value: _repere,
        style: TextStyle(fontSize: 12.5, color: p.texte),
        dropdownColor: p.surface,
        items: [
          for (final e in kLibellesRepere.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _repere = v ?? _repere),
      ),
      const SizedBox(height: 6),
      Text(
          c == null
              ? 'Points alignés ou incohérents.'
              : 'R ${c.rayon.toStringAsFixed(0)} mm · ${c.angle.toStringAsFixed(1)}°',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.texte)),
      if (c != null)
        Wrap(spacing: 6, children: [
          if (std != null)
            FilledButton(
                onPressed: () => _utiliserTrace(c, std), child: Text('Utiliser ${nombre(std)}°')),
          OutlinedButton(
              onPressed: () => _utiliserTrace(c, arrondi(c.angle, 1)),
              child: const Text('Angle mesuré')),
        ]),
    ]);
  }
}

class _ReelPainter extends CustomPainter {
  _ReelPainter({
    required this.d,
    required this.pal,
    required this.pxParMm,
    required this.pan,
    required this.rotation,
    required this.points,
    required this.trace,
    required this.decalage,
    required this.voie,
  });

  final TrackDef? d;
  final Pal pal;
  final double pxParMm;
  final Offset pan;
  final double rotation;
  final List<Offset>? points;
  final Courbe? trace;
  final double decalage;
  final double voie;

  @override
  void paint(Canvas canvas, Size size) {
    // Grille de 10 mm (trait plus marqué tous les 50 mm).
    final fin = Paint()
      ..color = pal.bordure.withAlpha(110)
      ..strokeWidth = 0.6;
    final fort = Paint()
      ..color = pal.bordureForte.withAlpha(150)
      ..strokeWidth = 0.8;
    final pas = 10 * pxParMm;
    for (var i = 0; i * pas <= size.width; i++) {
      canvas.drawLine(Offset(i * pas, 0), Offset(i * pas, size.height), i % 5 == 0 ? fort : fin);
    }
    for (var i = 0; i * pas <= size.height; i++) {
      canvas.drawLine(Offset(0, i * pas), Offset(size.width, i * pas), i % 5 == 0 ? fort : fin);
    }
    final piece = d;
    if (piece != null) _piece(canvas, size, piece);
    final pts = points;
    if (pts != null) _trace(canvas, pts);
  }

  void _piece(Canvas canvas, Size size, TrackDef piece) {
    canvas.save();
    canvas.translate(size.width / 2 + pan.dx, size.height / 2 + pan.dy);
    canvas.scale(pxParMm);
    canvas.rotate(rotation * kDegToRad);
    canvas.translate(-piece.centreLocal.dx, -piece.centreLocal.dy);
    final chemins = cheminsDe(piece);
    final rail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = kLargeurRail
      ..color = pal.texte;
    final axe = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.3
      ..color = pal.texteFaible;
    final pl = piece.plaque;
    if (pl != null) canvas.drawCircle(pl.centre, pl.rayonFosse, axe);
    final nb = pl == null ? chemins.centres.length : math.min(1, chemins.centres.length);
    for (var i = 0; i < nb; i++) {
      canvas.drawPath(chemins.centres[i], axe);
      canvas.drawPath(chemins.rails[i], rail);
    }
    // Coupes des extrémités, pour caler les bouts de la vraie pièce.
    final bout = Paint()
      ..strokeWidth = 0.6
      ..color = pal.extremiteLibre;
    for (final c in piece.connecteurs) {
      final n = c.pose.normaleGauche * (piece.ballast / 2);
      canvas.drawLine(c.pose.offset + n, c.pose.offset - n, bout);
    }
    canvas.restore();
  }

  void _trace(Canvas canvas, List<Offset> pts) {
    final t = trace;
    if (t != null) {
      _arcs(canvas, pts, t);
    }
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = pal.extremiteLibre;
    for (var i = 0; i < pts.length; i++) {
      final o = pts[i];
      canvas.drawCircle(o, 14, trait);
      canvas.drawLine(o - const Offset(20, 0), o + const Offset(20, 0), trait);
      canvas.drawLine(o - const Offset(0, 20), o + const Offset(0, 20), trait);
      final txt = TextPainter(
          text: TextSpan(text: '${i + 1}', style: TextStyle(color: pal.texte, fontSize: 13)),
          textDirection: TextDirection.ltr)
        ..layout();
      txt.paint(canvas, o + const Offset(12, -30));
    }
  }

  /// Les deux rails de la courbe calculée, superposés aux points.
  void _arcs(Canvas canvas, List<Offset> pts, Courbe t) {
    final a = pts[0], b = pts[1], c = pts[2];
    final d = 2 * (a.dx * (b.dy - c.dy) + b.dx * (c.dy - a.dy) + c.dx * (a.dy - b.dy));
    if (d == 0) return;
    final a2 = a.distanceSquared, b2 = b.distanceSquared, c2 = c.distanceSquared;
    final centre = Offset(
      (a2 * (b.dy - c.dy) + b2 * (c.dy - a.dy) + c2 * (a.dy - b.dy)) / d,
      (a2 * (c.dx - b.dx) + b2 * (a.dx - c.dx) + c2 * (b.dx - a.dx)) / d,
    );
    double cap(Offset p) => math.atan2(p.dy - centre.dy, p.dx - centre.dx) / kDegToRad;
    final ac = normDeg(cap(c) - cap(a));
    final direct = normDeg(cap(b) - cap(a)) <= ac;
    final balayage = direct ? ac : ac - 360;
    final rail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = kLargeurRail * pxParMm
      ..color = pal.texte.withAlpha(150);
    for (final e in [-voie / 2, voie / 2]) {
      canvas.drawArc(Rect.fromCircle(center: centre, radius: (t.rayon + e) * pxParMm),
          cap(a) * kDegToRad, balayage * kDegToRad, false, rail);
    }
  }

  @override
  bool shouldRepaint(covariant _ReelPainter o) => true;
}

/// Étalonnage : faire coïncider le rectangle avec une carte bancaire.
class _Etalonnage extends StatefulWidget {
  const _Etalonnage(this.initial);
  final double initial;
  @override
  State<_Etalonnage> createState() => _EtalonnageState();
}

class _EtalonnageState extends State<_Etalonnage> {
  static const double _min = 2.0, _max = 12.0;
  late double _v = widget.initial.clamp(_min, _max).toDouble();

  void _regler(double v) => setState(() => _v = v.clamp(_min, _max).toDouble());

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Scaffold(
      backgroundColor: p.fond,
      appBar: AppBar(title: const Text('Étalonner l\'écran'), actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(_v), child: const Text('Enregistrer')),
      ]),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Pose une carte bancaire sur le cadre et règle jusqu\'à ce que les bords coïncident. '
              'Vérifie ensuite la barre de 100 mm avec une règle.',
              style: TextStyle(color: p.texteDoux)),
          Row(children: [
            IconButton(tooltip: 'Plus petit', onPressed: () => _regler(_v - 0.02), icon: const Icon(Icons.remove)),
            Expanded(child: Slider(value: _v, min: _min, max: _max, onChanged: _regler)),
            IconButton(tooltip: 'Plus grand', onPressed: () => _regler(_v + 0.02), icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 85.6 * _v,
              height: 53.98 * _v,
              decoration: BoxDecoration(
                border: Border.all(color: p.texte, width: 1.5),
                borderRadius: BorderRadius.circular(3.18 * _v),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(width: 100 * _v, height: 6, color: p.texte),
          ),
          const SizedBox(height: 4),
          Text('100 mm', style: TextStyle(color: p.texteDoux, fontSize: 12)),
        ]),
      ),
    );
  }
}
