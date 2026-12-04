// V2 — Session de simulation partagée par les vues (plan, 3D, câblage,
// blocs) : moteur de programme, horloge, état des sections / détecteurs et
// estimation des trains (aperçu).
import 'dart:async';

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../model/programme.dart';
import '../model/trains.dart';
import '../view3d/projection.dart';
import 'sim_engine.dart';
import 'trains_estimation.dart';

class SimSession extends ChangeNotifier {
  SimSession(this.c);
  final EditorController c;

  SimEngine? moteur;
  Programme? programme;
  double vitesse = 1; // facteur de temps

  /// Vue 3D : conservée quand on bascule 2D / 3D ou plein écran.
  final Camera3D camera3d = Camera3D();
  double exagerationZ = 1;
  Timer? _minuterie;
  DateTime _dernier = DateTime.now();
  final Map<String, EstimateurTrain> estimateurs = {};

  bool get actif => moteur != null;

  void demarrer(Programme p) {
    arreter();
    programme = p;
    final m = SimEngine(c.layout, c.def, c.topo, p);
    moteur = m;
    estimateurs.clear();
    m.ecouteurs.add(_surDetecteur);
    m.demarrer();
    _dernier = DateTime.now();
    _minuterie = Timer.periodic(const Duration(milliseconds: 50), (_) => _tic());
    notifyListeners();
  }

  void arreter() {
    _minuterie?.cancel();
    _minuterie = null;
    moteur = null;
    notifyListeners();
  }

  void _tic() {
    final m = moteur;
    if (m == null) return;
    final now = DateTime.now();
    final dt = now.difference(_dernier).inMicroseconds / 1e6 * vitesse;
    _dernier = now;
    m.avancer(dt);
    notifyListeners();
  }

  /// Bascule un détecteur à la main (test de programme).
  void basculerDetecteur(String rail) {
    moteur?.basculerDetecteur(rail);
    notifyListeners();
  }

  /// Aperçu trains : le premier train du plan suit les détecteurs franchis.
  void _surDetecteur(String rail, bool actif, double t) {
    if (!actif || c.layout.trains.isEmpty) return;
    final TrainSimple tr = c.layout.trains.first;
    final e = estimateurs.putIfAbsent(
        tr.id, () => EstimateurTrain(tr, c.layout, c.def, c.topo));
    e.activation(rail, t);
    for (final r in c.layout.rails) {
      if (r.id != rail) continue;
      final d = c.def(r.defId);
      if (d.chemins.isEmpty) break;
      tr.position = PositionTrain(rail, 0, d.chemins.first.geom.length / 2);
    }
  }

  /// Couleur d'un segment de voie pour les vues : couleur de section ;
  /// pendant la simulation, section sous tension plus vive, hors tension grisée.
  Color couleurSegment(String ks) {
    final sid = c.topo.sectionParSegment[ks];
    final base = c.couleurSection(sid);
    final neutre = const Color(0xFFB5AFA3);
    final m = moteur;
    if (m == null) return Color.lerp(neutre, base, 0.55)!;
    final pct = (sid == null ? null : m.sections[sid]?.pct) ?? 0;
    if (pct <= 0) return Color.lerp(neutre, base, 0.2)!;
    return Color.lerp(base, Colors.white, 0.0)!.withAlpha(255);
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }
}
