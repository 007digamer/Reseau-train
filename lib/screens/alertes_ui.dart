// Avertissements : icônes par gravité, liste groupée avec compteurs, et mise
// en évidence de l'élément en cause.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/alertes.dart';
import '../logic/alertes_collecte.dart';
import '../theme/theme.dart';

Color couleurGravite(Pal p, Gravite g) => switch (g) {
      Gravite.erreur => p.danger,
      Gravite.avertissement => p.attention,
      Gravite.info => const Color(0xFF3B78C2),
    };

/// Octogone « ! » (erreur), triangle « ! » (avertissement), rond « i ».
class IconeGravite extends StatelessWidget {
  const IconeGravite(this.gravite, {super.key, this.taille = 20});
  final Gravite gravite;
  final double taille;

  @override
  Widget build(BuildContext context) => SizedBox(
      width: taille,
      height: taille,
      child: CustomPaint(painter: _PeintreGravite(gravite, couleurGravite(Pal.of(context), gravite))));
}

class _PeintreGravite extends CustomPainter {
  _PeintreGravite(this.g, this.couleur);
  final Gravite g;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final fond = Paint()..color = couleur;
    switch (g) {
      case Gravite.erreur:
        final o = Path();
        for (var i = 0; i < 8; i++) {
          final a = math.pi / 8 + i * math.pi / 4;
          final x = 12 + 11.5 * math.cos(a), y = 12 + 11.5 * math.sin(a);
          i == 0 ? o.moveTo(x, y) : o.lineTo(x, y);
        }
        canvas.drawPath(o..close(), fond);
      case Gravite.avertissement:
        final t = Path()
          ..moveTo(12, 2.5)
          ..lineTo(22.8, 21.5)
          ..lineTo(1.2, 21.5)
          ..close();
        canvas.drawPath(t, fond);
        canvas.drawPath(
            t,
            Paint()
              ..color = couleur
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = 2.4);
      case Gravite.info:
        canvas.drawCircle(const Offset(12, 12), 11, fond);
    }
    final signe = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.8;
    final bas = g == Gravite.avertissement ? 2.0 : 0.0;
    if (g == Gravite.info) {
      canvas.drawLine(const Offset(12, 11), const Offset(12, 17.5), signe);
      canvas.drawCircle(const Offset(12, 6.8), 1.7, signe);
    } else {
      canvas.drawLine(Offset(12, 7 + bas), Offset(12, 13 + bas), signe);
      canvas.drawCircle(Offset(12, 16.8 + bas), 1.7, signe);
    }
  }

  @override
  bool shouldRepaint(_PeintreGravite a) => a.g != g || a.couleur != couleur;
}

int _nombre(List<Alerte> l, Gravite g) => l.where((a) => a.gravite == g).length;

String resumeAlertes(List<Alerte> l) => l.isEmpty
    ? 'Aucun avertissement'
    : '${_nombre(l, Gravite.erreur)} erreur(s), ${_nombre(l, Gravite.avertissement)} avertissement(s), '
        '${_nombre(l, Gravite.info)} information(s)';

/// Bouton : icône de la gravité la plus haute, nombre d'erreurs et
/// d'avertissements en pastille.
class IconeAlertes extends StatelessWidget {
  const IconeAlertes(this.alertes, {super.key});
  final List<Alerte> alertes;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    if (alertes.isEmpty) return Icon(Icons.check_circle_outline, size: 20, color: p.succes);
    final pire = Gravite.values[alertes.map((a) => a.gravite.index).reduce(math.min)];
    final n = alertes.length - _nombre(alertes, Gravite.info);
    return Badge(
      isLabelVisible: n > 0,
      label: Text('$n'),
      backgroundColor: couleurGravite(p, pire),
      child: IconeGravite(pire, taille: 21),
    );
  }
}

Future<void> dialogueAlertes(BuildContext context, EditorController c) {
  final alertes = collecterAlertes(c.layout, c.def, c.topo, c.courant);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
        child: ListeAlertes(
          alertes,
          onChoix: (a) {
            Navigator.pop(ctx);
            c.montrerAlerte(a);
          },
        ),
      ),
    ),
  );
}

class ListeAlertes extends StatelessWidget {
  const ListeAlertes(this.alertes, {super.key, required this.onChoix});
  final List<Alerte> alertes; // triées par gravité
  final ValueChanged<Alerte> onChoix;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    Widget compte(Gravite g, int n) => Row(mainAxisSize: MainAxisSize.min, children: [
          IconeGravite(g, taille: 16),
          const SizedBox(width: 5),
          Text('$n', style: TextStyle(fontSize: 13, color: p.texte)),
        ]);
    // Rubriques, la plus grave en premier.
    final groupes = <GroupeAlerte, List<Alerte>>{};
    for (final a in alertes) {
      groupes.putIfAbsent(a.groupe, () => []).add(a);
    }
    final lignes = <Widget>[];
    groupes.forEach((groupe, l) {
      lignes.add(Container(
        color: p.surfaceAlt,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Row(children: [
          Expanded(
              child: Text('${kNomsGroupes[groupe]} (${l.length})',
                  style: TextStyle(fontWeight: FontWeight.w600, color: p.texte))),
          for (final g in Gravite.values)
            if (_nombre(l, g) > 0) Padding(padding: const EdgeInsets.only(left: 14), child: compte(g, _nombre(l, g))),
        ]),
      ));
      for (final g in Gravite.values) {
        final memes = l.where((a) => a.gravite == g).toList();
        if (memes.isEmpty) continue;
        lignes.add(Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Text('${kNomsGravites[g]} · ${memes.length}',
              style: TextStyle(fontSize: 11.5, color: couleurGravite(p, g), fontWeight: FontWeight.w600)),
        ));
        for (final a in memes) {
          lignes.add(ListTile(
            dense: true,
            leading: IconeGravite(a.gravite),
            title: Text(a.texte),
            trailing: Icon(Icons.chevron_right, color: p.texteFaible),
            onTap: () => onChoix(a),
          ));
        }
      }
    });
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 8, 12),
        child: Row(children: [
          Expanded(child: Text('Avertissements', style: Theme.of(context).textTheme.titleLarge)),
          for (final g in Gravite.values)
            Padding(padding: const EdgeInsets.only(right: 14), child: compte(g, _nombre(alertes, g))),
          IconButton(tooltip: 'Fermer', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close)),
        ]),
      ),
      Flexible(
        child: alertes.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Text('Rien à signaler.'))
            : ListView(shrinkWrap: true, children: lignes),
      ),
    ]);
  }
}

/// Surcouche d'une vue : à la demande, cadre l'élément visé et le fait
/// clignoter quelques secondes.
class SurbrillanceAlerte extends StatefulWidget {
  const SurbrillanceAlerte(
      {super.key,
      required this.c,
      required this.cablage,
      required this.zones,
      required this.cadrer,
      required this.versEcran});
  final EditorController c;
  final bool cablage; // vue câblage (sinon plan de conception)
  final List<Rect> Function(Alerte) zones; // mm
  final void Function(Rect zone, Size taille) cadrer;
  final Offset Function(Offset) versEcran;

  @override
  State<SurbrillanceAlerte> createState() => _SurbrillanceAlerteState();
}

class _SurbrillanceAlerteState extends State<SurbrillanceAlerte> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(seconds: 6));
  List<Rect> _zones = const [];
  Alerte? _alerte;

  @override
  void initState() {
    super.initState();
    widget.c.addListener(_verifier);
    _verifier();
  }

  @override
  void dispose() {
    widget.c.removeListener(_verifier);
    _anim.dispose();
    super.dispose();
  }

  void _verifier() {
    final c = widget.c;
    final a = c.alerte;
    if (a == null || c.serieAlerte == c.serieAlerteTraitee || a.surCablage != widget.cablage) return;
    c.serieAlerteTraitee = c.serieAlerte;
    // Deux images : le temps que l'onglet soit affiché et la vue dimensionnée.
    final b = WidgetsBinding.instance;
    b.addPostFrameCallback((_) {
      b.addPostFrameCallback((_) => _montrer(a));
      b.scheduleFrame();
    });
    b.scheduleFrame();
  }

  void _montrer(Alerte a) {
    if (!mounted) return;
    final z = widget.zones(a);
    setState(() {
      _alerte = a;
      _zones = z;
    });
    if (z.isNotEmpty) widget.cadrer(z.reduce((x, y) => x.expandToInclude(y)), context.size ?? Size.zero);
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final a = _alerte;
        if (a == null || _anim.isCompleted) return const SizedBox.shrink();
        final couleur = couleurGravite(p, a.gravite);
        return IgnorePointer(
          child: Stack(children: [
            Positioned.fill(
                child: CustomPaint(
                    painter: _PeintreSurbrillance(
                        [for (final z in _zones) Rect.fromPoints(widget.versEcran(z.topLeft), widget.versEcran(z.bottomRight))],
                        couleur,
                        0.5 - 0.5 * math.cos(_anim.value * 2 * math.pi * 6)))),
            Positioned(
              left: 60,
              right: 60,
              bottom: 40,
              child: Center(
                child: Container(
                  key: const ValueKey('bandeau-alerte'),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                      color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: couleur, width: 2)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconeGravite(a.gravite),
                    const SizedBox(width: 10),
                    Flexible(child: Text(a.texte, style: TextStyle(fontSize: 13, color: p.texte))),
                  ]),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _PeintreSurbrillance extends CustomPainter {
  _PeintreSurbrillance(this.zones, this.couleur, this.pulsation);
  final List<Rect> zones; // écran
  final Color couleur;
  final double pulsation; // 0 à 1

  @override
  void paint(Canvas canvas, Size size) {
    for (final z in zones) {
      final r = Rect.fromCenter(center: z.center, width: math.max(z.width, 30), height: math.max(z.height, 30))
          .inflate(3 + 6 * pulsation);
      final f = RRect.fromRectAndRadius(r, const Radius.circular(10));
      canvas.drawRRect(f, Paint()..color = couleur.withAlpha(30 + (50 * pulsation).round()));
      canvas.drawRRect(
          f,
          Paint()
            ..color = couleur
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_PeintreSurbrillance a) => true;
}
