// V5.7 : visites guidées. L'écran est assombri, l'élément à utiliser est cerclé
// d'un cadre lumineux et une bulle explique quoi faire. Les étapes « à toi de
// jouer » laissent passer le toucher dans la zone éclairée et passent seules à
// la suite dès que le geste est fait ; si l'utilisateur n'est pas au bon endroit,
// la visite lui montre d'abord où aller (onglet, menu, panneau…).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/icones.dart';
import '../theme/theme.dart';
import 'ancres.dart';
import 'contenu_tutoriel.dart';
import 'tutoriel_widgets.dart';

/// Une étape d'une visite guidée.
class EtapeVisite {
  EtapeVisite({
    required this.titre,
    required this.texte,
    this.ancre,
    this.ctx = Ctx.aucun,
    this.pilotage,
    this.menu = false,
    this.puces = const [],
    this.astuce,
    this.consigne,
    this.fait,
    this.passe = false,
    this.ignorer,
  });

  final String titre;
  final String texte;

  /// Élément à éclairer : identifiant d'ancre, `a|b` (première présente) ou
  /// `id#k/n` (k-ième des n segments). Null : bulle centrée.
  final String? ancre;

  /// Écran où l'étape a lieu (sinon la visite guide d'abord vers lui).
  final Ctx ctx;

  /// Panneau de pilotage requis : 0 à 3 = onglet ouvert, -1 = panneau replié.
  final int? pilotage;

  /// Menu de la simulation (plein écran) requis ouvert.
  final bool menu;

  final List<String> puces;
  final String? astuce;

  /// « Touche… » : étape à jouer, la zone éclairée reste active.
  final String? consigne;

  /// Détecte que le geste de [consigne] est fait (passage automatique à la suite).
  final bool Function()? fait;

  /// Zone éclairée active sans attendre un geste précis (essayer librement).
  final bool passe;

  /// Étape sautée quand cette condition est vraie (élément absent du réseau…).
  final bool Function()? ignorer;
}

class Visite {
  Visite(this.etapes, {this.auDebut, this.auFin});
  final List<EtapeVisite> etapes;
  final VoidCallback? auDebut;
  final VoidCallback? auFin;
}

/// Visite en cours (null : aucune).
final ValueNotifier<Visite?> visiteActive = ValueNotifier<Visite?>(null);

void lancerVisite(Visite v) {
  final precedente = visiteActive.value;
  if (precedente != null) {
    visiteActive.value = null; // repart de zéro même si une visite était en cours
    precedente.auFin?.call();
  }
  v.auDebut?.call();
  visiteActive.value = v;
}

void arreterVisite() {
  final v = visiteActive.value;
  visiteActive.value = null;
  v?.auFin?.call();
}

/// Couche à ajouter dans `MaterialApp.builder` (voir `coucheDebug`).
Widget coucheVisite() => ValueListenableBuilder<Visite?>(
      valueListenable: visiteActive,
      builder: (context, v, _) => v == null
          ? const SizedBox.shrink()
          : ValueListenableBuilder<int>(
              valueListenable: tutoMasques,
              // Offstage : la visite garde son état (étape courante) mais le voile ne
              // couvre plus le dialogue ou l'écran de saisie ouvert par-dessus.
              builder: (context, n, _) => Offstage(offstage: n > 0, child: VisiteGuidee(key: ObjectKey(v), visite: v)),
            ),
    );

const List<String> _nomsOnglets = ['Conception', 'Simulation', 'Trains'];
const List<String> _nomsPilotage = ['Conduire', 'Trains', 'Réseau', 'Carte'];

/// Étape intermédiaire : « va d'abord là » (null si l'étape peut se jouer ici).
EtapeVisite? detourVers(EtapeVisite e, Ctx actuel) {
  EtapeVisite aller(String ancre, String texte) => EtapeVisite(
        titre: 'D\'abord, par ici',
        texte: texte,
        ancre: ancre,
        consigne: 'Touche la zone éclairée',
        passe: true,
      );

  final menuOuvert = rectAncre('menu-simulation') != null;
  EtapeVisite quitterPleinEcran() => menuOuvert
      ? aller('menu-quitter', 'Touche « Quitter le plein écran » : la barre des onglets réapparaît.')
      : aller('flottant-menu', 'Touche le bouton rond « Menu », en haut à droite.');

  // 1. Bon écran.
  if (!contexteSatisfait(e.ctx, actuel)) {
    if (e.ctx == Ctx.accueil) {
      return actuel == Ctx.simulation
          ? quitterPleinEcran()
          : aller('barre-retour', 'Touche la flèche ← en haut à gauche pour revenir à la liste des réseaux.');
    }
    if (actuel == Ctx.accueil) {
      return rectAncre('accueil-reseau-0') != null
          ? aller('accueil-reseau-0', 'Ouvre un réseau : touche son nom dans la liste.')
          : aller('accueil-nouveau', 'Il n\'y a pas encore de réseau : crée-en un avec « Nouveau réseau ».');
    }
    final cible = switch (e.ctx) {
      Ctx.conception => 0,
      Ctx.trains => 2,
      _ => 1,
    };
    if (actuel == Ctx.simulation && !(e.ctx == Ctx.simulation || e.ctx == Ctx.simulationQuelconque)) {
      return quitterPleinEcran();
    }
    if (actuel == Ctx.simulationFenetre && e.ctx == Ctx.simulation) {
      return aller('sim-col-plein', 'Touche l\'icône « Plein écran », la première de la colonne de gauche.');
    }
    return aller('onglet-$cible', 'Touche l\'onglet « ${_nomsOnglets[cible]} », en haut de l\'écran.');
  }

  // 2. Panneau de pilotage.
  final dansSimulation = actuel == Ctx.simulation || actuel == Ctx.simulationFenetre;
  if (dansSimulation && e.pilotage != null) {
    final panneau = rectAncre('pilotage-panneau') != null;
    if (e.pilotage! < 0) {
      if (panneau) {
        return aller('pilotage-fermer', 'Replie le panneau de pilotage avec la flèche ‹ en haut du panneau.');
      }
    } else if (!panneau) {
      if (actuel == Ctx.simulationFenetre) {
        return aller('sim-col-pilotage', 'Ouvre le pilotage : touche l\'icône « Pilotage des appareils » de la colonne de gauche.');
      }
      return menuOuvert
          ? aller('menu-pilotage', 'Touche « Pilotage des appareils » : le panneau de commande s\'ouvre à gauche.')
          : aller('flottant-menu', 'Pour ouvrir le pilotage, touche d\'abord le bouton rond « Menu » en haut à droite.');
    } else if (tutoPilotage.value != e.pilotage) {
      return aller('onglets-pilotage#${e.pilotage}/4', 'Touche l\'onglet « ${_nomsPilotage[e.pilotage!]} » du panneau.');
    }
  }

  // 3. Menu de la simulation.
  if (e.menu && actuel == Ctx.simulation && !menuOuvert) {
    return aller('flottant-menu', 'Ouvre le menu : touche le bouton rond en haut à droite.');
  }
  return null;
}

class VisiteGuidee extends StatefulWidget {
  const VisiteGuidee({super.key, required this.visite});
  final Visite visite;

  @override
  State<VisiteGuidee> createState() => _VisiteGuideeState();
}

class _VisiteGuideeState extends State<VisiteGuidee> {
  late int _i;
  bool _arme = false; // attend le geste de l'étape courante
  int _phase = 0;
  Timer? _minuterie;

  List<EtapeVisite> get _etapes => widget.visite.etapes;
  EtapeVisite get _e => _etapes[_i];

  @override
  void initState() {
    super.initState();
    _i = -1;
    _minuterie = Timer.periodic(const Duration(milliseconds: 120), (_) => _tic());
    // Première étape à jouer.
    final j = _prochaine(-1);
    if (j < 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => arreterVisite());
      _i = 0;
    } else {
      _i = j;
      _arme = _e.consigne != null && _e.fait != null;
    }
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  /// Index de la prochaine étape à jouer après [depuis] (-1 : il n'y en a plus).
  int _prochaine(int depuis) {
    for (var j = depuis + 1; j < _etapes.length; j++) {
      final e = _etapes[j];
      if (e.ignorer?.call() == true) continue;
      if (e.consigne != null && e.fait != null && e.fait!()) continue; // déjà fait
      return j;
    }
    return -1;
  }

  int _precedente(int depuis) {
    for (var j = depuis - 1; j >= 0; j--) {
      final e = _etapes[j];
      if (e.ignorer?.call() == true) continue;
      if (e.consigne != null && e.fait != null && e.fait!()) continue; // geste déjà fait
      return j;
    }
    return -1;
  }

  void _suivant() {
    final j = _prochaine(_i);
    if (j < 0) {
      arreterVisite();
      return;
    }
    setState(() {
      _i = j;
      _arme = _etapes[j].consigne != null && _etapes[j].fait != null;
    });
  }

  void _precedent() {
    final j = _precedente(_i);
    if (j < 0) return;
    setState(() {
      _i = j;
      _arme = false;
    });
  }

  void _tic() {
    if (!mounted) return;
    // Le geste est jugé AVANT le détour : ouvrir un réseau change d'écran, ce qui
    // ne doit pas renvoyer l'utilisateur en arrière (boucle « d'abord par ici »).
    if (_arme && _e.fait!()) {
      _suivant();
      return;
    }
    setState(() => _phase++);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final taille = MediaQuery.sizeOf(context);
    final ecran = Offset.zero & taille;
    final e = _e;
    final detour = (_arme && e.fait!()) ? null : detourVers(e, contexteActuel());
    final actif = detour ?? e;
    final spec = actif.ancre;
    final ancre = spec == null ? null : ancrePresente(spec);
    final rect = ancre == null ? null : rectAncre(ancre);
    final trou = rect?.inflate(6).intersect(ecran);
    final jouable = detour != null || e.consigne != null || e.passe;
    final pulse = (math.sin(_phase * math.pi / 4) + 1) / 2;

    Widget bloc(Rect r) => r.width > 0 && r.height > 0
        ? Positioned.fromRect(rect: r, child: const AbsorbPointer(child: SizedBox.expand()))
        : const SizedBox.shrink();

    return Material(
      type: MaterialType.transparency,
      child: Stack(children: [
        // Voile avec un trou autour de l'élément éclairé.
        Positioned.fill(
          child: IgnorePointer(child: CustomPaint(painter: _PeintreVoile(trou, Colors.black.withAlpha(0x66)))),
        ),
        // Le voile bloque les touchers, sauf dans le trou s'il est jouable.
        if (trou == null)
          const Positioned.fill(child: AbsorbPointer(child: SizedBox.expand()))
        else ...[
          bloc(Rect.fromLTRB(0, 0, taille.width, trou.top)),
          bloc(Rect.fromLTRB(0, trou.bottom, taille.width, taille.height)),
          bloc(Rect.fromLTRB(0, trou.top, trou.left, trou.bottom)),
          bloc(Rect.fromLTRB(trou.right, trou.top, taille.width, trou.bottom)),
          if (!jouable) bloc(trou),
        ],
        if (trou != null)
          Positioned.fromRect(
            rect: trou,
            child: IgnorePointer(child: CustomPaint(painter: _PeintreCadre(p.accent, pulse))),
          ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _DelegueBulle(trou),
            child: _bulle(context, p, e, detour, ancre != null || spec == null),
          ),
        ),
      ]),
    );
  }

  Widget _bulle(BuildContext context, Pal p, EtapeVisite e, EtapeVisite? detour, bool ancreOk) {
    final actif = detour ?? e;
    final style = TextStyle(fontSize: 17, height: 1.42, color: p.texte);
    const boutons = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
    final precedente = detour == null ? _precedente(_i) : -1;
    final derniere = _prochaine(_i) < 0;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Material(
        key: const ValueKey('visite-bulle'),
        color: p.surface,
        elevation: 12,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.accent, width: 1.5)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(
                  detour != null ? 'POUR CONTINUER' : 'ÉTAPE ${_i + 1} SUR ${_etapes.length}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: p.accent),
                ),
              ),
              IconButton(
                key: const ValueKey('visite-quitter'),
                visualDensity: VisualDensity.compact,
                onPressed: arreterVisite,
                icon: const IconeFine(Ic.fermer, taille: 22),
              ),
            ]),
            Flexible(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(actif.titre,
                        key: const ValueKey('visite-titre'),
                        style: TextStyle(fontFamily: kPoliceTitres, fontSize: 22, height: 1.2, color: p.texte)),
                    const SizedBox(height: 6),
                    texteRiche(actif.texte, style),
                    if (actif.puces.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      construireBloc(context, puces(actif.puces), taille: 16),
                    ],
                    if (actif.astuce != null) construireBloc(context, astuce(actif.astuce!), taille: 16),
                    if (!ancreOk)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Cet élément n\'est pas affiché pour le moment.',
                            style: TextStyle(fontSize: 14.5, color: p.attention)),
                      ),
                    if (actif.consigne != null)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.accentDoux,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.accent),
                        ),
                        child: Row(children: [
                          Icon(Icons.touch_app_outlined, size: 24, color: p.accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(actif.consigne!,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.accent)),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ),
            ),
            if (detour == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  if (precedente >= 0)
                    TextButton(
                        key: const ValueKey('visite-precedent'),
                        style: TextButton.styleFrom(textStyle: boutons),
                        onPressed: _precedent,
                        child: const Text('Précédent')),
                  const Spacer(),
                  if (_arme)
                    TextButton(
                        key: const ValueKey('visite-passer'),
                        style: TextButton.styleFrom(textStyle: boutons),
                        onPressed: _suivant,
                        child: const Text('Passer'))
                  else
                    FilledButton(
                        key: const ValueKey('visite-suivant'),
                        style: FilledButton.styleFrom(textStyle: boutons),
                        onPressed: _suivant,
                        child: Text(derniere ? 'Terminer' : 'Suivant')),
                  const SizedBox(width: 8),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Cadre lumineux : trait blanc fin + halo orange translucide dessiné seulement
/// à l'extérieur, pour que le contenu éclairé reste parfaitement lisible.
class _PeintreCadre extends CustomPainter {
  _PeintreCadre(this.couleur, this.pulse);
  final Color couleur;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10));
    canvas.save();
    canvas.clipPath(Path()
      ..addRect((Offset.zero & size).inflate(60))
      ..addRRect(rr)
      ..fillType = PathFillType.evenOdd);
    canvas.drawRRect(
      rr,
      Paint()
        ..color = couleur.withAlpha(0x70)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 + 3 * pulse
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 + 4 * pulse),
    );
    canvas.restore();
    canvas.drawRRect(
      rr,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_PeintreCadre old) => old.pulse != pulse || old.couleur != couleur;
}

class _PeintreVoile extends CustomPainter {
  _PeintreVoile(this.trou, this.couleur);
  final Rect? trou;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    final trace = Path()..addRect(Offset.zero & size);
    if (trou != null) trace.addRRect(RRect.fromRectAndRadius(trou!, const Radius.circular(10)));
    trace.fillType = PathFillType.evenOdd;
    canvas.drawPath(trace, Paint()..color = couleur);
  }

  @override
  bool shouldRepaint(_PeintreVoile old) => old.trou != trou || old.couleur != couleur;
}

/// Place la bulle à côté de l'élément éclairé : dessous, dessus, à droite, à
/// gauche, et à défaut au bord de l'écran.
class _DelegueBulle extends SingleChildLayoutDelegate {
  _DelegueBulle(this.cible);
  final Rect? cible;

  static const double _largeurMax = 460;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints(maxWidth: math.min(c.maxWidth, _largeurMax), maxHeight: c.maxHeight);

  @override
  Offset getPositionForChild(Size size, Size enfant) {
    final w = enfant.width, h = enfant.height;
    double cx(double x) => x.clamp(0.0, math.max(0.0, size.width - w));
    double cy(double y) => y.clamp(0.0, math.max(0.0, size.height - h));
    final t = cible;
    if (t == null) return Offset((size.width - w) / 2, (size.height - h) / 2);
    if (t.bottom + h <= size.height) return Offset(cx(t.center.dx - w / 2), t.bottom);
    if (t.top - h >= 0) return Offset(cx(t.center.dx - w / 2), t.top - h);
    if (t.right + w <= size.width) return Offset(t.right, cy(t.center.dy - h / 2));
    if (t.left - w >= 0) return Offset(t.left - w, cy(t.center.dy - h / 2));
    // Élément très grand : bulle au bord opposé de l'écran.
    return Offset(cx(t.center.dx - w / 2), t.center.dy < size.height / 2 ? size.height - h : 0);
  }

  @override
  bool shouldRelayout(_DelegueBulle old) => old.cible != cible;
}
