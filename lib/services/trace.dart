// V4.0.2 : trace de tout ce qui passe entre l'appli et la carte (aide au
// diagnostic : relais qui ne claque pas, carte muette, commande non envoyée…).
import 'package:flutter/foundation.dart';

/// tx : envoyé à la carte · rx : reçu de la carte · info : événement de liaison ·
/// alerte : commande non envoyée, erreur, redémarrage.
enum SensTrace { tx, rx, info, alerte }

class EntreeTrace {
  EntreeTrace(this.sens, this.texte, [DateTime? t]) : t = t ?? DateTime.now();
  final DateTime t;
  final SensTrace sens;
  final String texte;

  /// Lignes de simple entretien (PING / OK), masquables.
  bool get bruit {
    final x = texte.trim();
    return x == 'PING' || x == 'OK' || x.startsWith('OK:');
  }

  String get heure {
    String d(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    return '${d(t.hour)}:${d(t.minute)}:${d(t.second)}.${d(t.millisecond, 3)}';
  }

  String get marque => switch (sens) {
        SensTrace.tx => 'TX →',
        SensTrace.rx => 'RX ←',
        SensTrace.info => 'INFO',
        SensTrace.alerte => '⚠',
      };

  @override
  String toString() => '$heure  $marque  $texte';
}

class Trace extends ChangeNotifier {
  static const int max = 1500;
  final List<EntreeTrace> entrees = [];

  /// Nombre total d'entrées depuis l'ouverture (même celles déjà effacées).
  int total = 0;

  void ajouter(SensTrace sens, String texte) {
    entrees.add(EntreeTrace(sens, texte));
    total++;
    if (entrees.length > max) entrees.removeRange(0, entrees.length - max);
    notifyListeners();
  }

  void vider() {
    entrees.clear();
    notifyListeners();
  }

  String exporter({bool sansBruit = false}) =>
      [for (final e in entrees) if (!sansBruit || !e.bruit) e.toString()].join('\n');
}
