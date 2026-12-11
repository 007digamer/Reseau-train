// V4.6 : réglages d'affichage de l'application (hors des plans).
import 'package:flutter/foundation.dart';

import 'storage.dart';

/// Toucher une voie ou une section la met en avant (simulation).
final ValueNotifier<bool> selectionLignes = ValueNotifier(true);

/// Fenêtre de débogage flottante affichée.
final ValueNotifier<bool> debugVisible = ValueNotifier(false);

Future<void> chargerReglages() async {
  try {
    final p = await Storage.lireParametres();
    selectionLignes.value = p['selection_lignes'] != false;
  } catch (_) {
    // réglages illisibles : valeurs par défaut
  }
}

Future<void> reglerSelectionLignes(bool v) async {
  selectionLignes.value = v;
  try {
    final p = await Storage.lireParametres();
    p['selection_lignes'] = v;
    await Storage.sauverParametres(p);
  } catch (_) {
    // non enregistré : le réglage vaut jusqu'à la fermeture
  }
}
