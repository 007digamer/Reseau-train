// V5.8 : conduite douce. Fonctions pures (testées sans interface) : la rampe
// d'accélération / de freinage et le plafond de puissance en courbe ou en gare.
import 'dart:math' as math;

import '../model/conduite.dart';

/// En dessous, une loco ne démarre pas : un ralentissement ne passe jamais
/// sous ce plancher (sauf si la puissance demandée est elle-même plus basse).
const double kPlancherRalentissement = 20;

/// Puissance atteinte [dt] secondes plus tard : [accel] et [frein] en % par
/// seconde. Ne dépasse jamais [cible].
double pasRampe(double actuelle, double cible, double accel, double frein, double dt) {
  if (dt <= 0) return actuelle;
  if (actuelle < cible) return math.min(cible, actuelle + accel * dt);
  if (actuelle > cible) return math.max(cible, actuelle - frein * dt);
  return actuelle;
}

/// Puissance plafonnée selon la situation du train. Un seul ralentissement
/// s'applique (le plus fort), pas leur produit.
double plafonner(double consigne, ReglagesConduite r, {bool courbe = false, bool gare = false}) {
  var f = 1.0;
  if (courbe && r.ralentirCourbes) f = math.min(f, r.facteurCourbe);
  if (gare && r.ralentirGares) f = math.min(f, r.facteurGare);
  if (f >= 1) return consigne;
  return math.max(consigne * f, math.min(consigne, kPlancherRalentissement));
}

/// Puissance par défaut des trois préréglages d'un train (lent, normal, rapide).
const List<double> kPresetsDefaut = [25, 45, 75];
const List<String> kNomsPresets = ['Lent', 'Normal', 'Rapide'];
