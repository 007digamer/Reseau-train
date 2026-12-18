// V5.8 : incidents d'exploitation (liaison coupée, capteur qui rate un train,
// deux trains dans un canton, tag inconnu…). Chaque incident dit ce qui s'est
// passé, ce que l'application a fait toute seule et propose les gestes pour
// repartir. Aucun train ne redémarre sans geste de l'utilisateur.

enum GraviteIncident { info, attention, arret }

class ActionIncident {
  final String libelle;
  final void Function() agir;

  /// Le geste règle l'incident : il disparaît après.
  final bool ferme;
  const ActionIncident(this.libelle, this.agir, {this.ferme = true});
}

class Incident {
  /// Identifiant : un même incident (même clé) n'est affiché qu'une fois.
  final String cle;
  final GraviteIncident gravite;
  final String titre, detail;
  final DateTime heure;
  final List<ActionIncident> actions;

  Incident({
    required this.cle,
    required this.gravite,
    required this.titre,
    this.detail = '',
    DateTime? heure,
    this.actions = const [],
  }) : heure = heure ?? DateTime.now();
}

/// Liste d'incidents sans doublon, les plus graves puis les plus récents d'abord.
class JournalIncidents {
  JournalIncidents({this.max = 6});
  final int max;
  final List<Incident> actifs = [];

  /// Compteur de chaque clé depuis le début de la session (« ILS 3 manqué 2 fois »).
  final Map<String, int> compteurs = {};

  /// Ajoute ou remplace ; retourne vrai si l'incident est nouveau.
  bool signaler(Incident i) {
    compteurs[i.cle] = (compteurs[i.cle] ?? 0) + 1;
    final k = actifs.indexWhere((x) => x.cle == i.cle);
    final nouveau = k < 0;
    if (!nouveau) actifs.removeAt(k);
    actifs.add(i);
    actifs.sort((a, b) {
      final g = b.gravite.index.compareTo(a.gravite.index);
      return g != 0 ? g : b.heure.compareTo(a.heure);
    });
    while (actifs.length > max) {
      actifs.removeLast();
    }
    return nouveau;
  }

  bool resoudre(String cle) {
    final n = actifs.length;
    actifs.removeWhere((x) => x.cle == cle);
    return actifs.length != n;
  }

  bool resoudrePrefixe(String prefixe) {
    final n = actifs.length;
    actifs.removeWhere((x) => x.cle.startsWith(prefixe));
    return actifs.length != n;
  }

  bool contient(String cle) => actifs.any((x) => x.cle == cle);
  void vider() => actifs.clear();
}
