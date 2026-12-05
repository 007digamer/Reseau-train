// Rassemble les avertissements de la voie, du courant et du câblage.
import '../model/layout.dart';
import 'alertes.dart';
import 'cablage_validation.dart';
import 'courant.dart';
import 'topology.dart';

/// Retrouve l'élément cité par un message de câblage sans bornes.
Alerte alerteCablage(Layout l, Probleme p) {
  bool cite(String id) => RegExp('(^|[^A-Za-z0-9_/])${RegExp.escape(id)}(\$|[^A-Za-z0-9_])').hasMatch(p.texte);
  var rails = const <String>[];
  String? alim, comp;
  if (p.bornes.isEmpty) {
    for (final k in l.cablage.composants) {
      if (p.texte.startsWith('${k.nom} :')) comp = k.id;
    }
    if (comp == null) {
      rails = [for (final r in l.rails) if (cite(r.id)) r.id];
      for (final a in l.alimentations) {
        if (rails.isEmpty && cite(a.id)) alim = a.id;
      }
      if (rails.isEmpty && alim == null) {
        // Section citée : ses rails.
        for (final s in l.sections) {
          if (cite(s.id)) rails = [...s.rails];
        }
      }
    }
  }
  return Alerte(p.niveau, GroupeAlerte.cablage, p.texte,
      bornes: p.bornes, rails: rails, alimentation: alim, composant: comp);
}

/// Toutes les alertes, les plus graves d'abord.
List<Alerte> collecterAlertes(Layout l, DefResolver def, Topologie topo, Courant courant) {
  final res = [
    ...topo.alertes,
    ...courant.alertes,
    for (final p in validerCablage(l, def, topo)) alerteCablage(l, p),
  ];
  // Tri stable par gravité.
  return [for (final g in Gravite.values) ...res.where((a) => a.gravite == g)];
}
