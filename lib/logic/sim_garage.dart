// Voies de garage sur relais (V7). La voie n'a pas de commande de vitesse : le
// relais (ouvert au repos) la relie à la ligne voisine, dont elle reçoit la
// tension et le sens. `section(id).pct` vaut 100 (relais collé) ou 0.
part of 'sim_session.dart';

extension GaragesSession on SimSession {
  /// La section est-elle traitée comme voie de garage ?
  bool voieDeGarage(String section) => estVoieDeGarage(c.layout, c.topo, section);

  /// Coche ou décoche « voie de garage » (revenir à la détection efface le choix).
  void reglerVoieDeGarage(String section, bool garage) {
    // La section change de nature : on la coupe d'abord.
    if (this.section(section).pct > 0) commanderSection(section, pct: 0);
    c.noter(() {
      final g = c.layout.automatismes.garages;
      if (garage == garageDetecte(c.topo, section)) {
        g.remove(section);
      } else {
        g[section] = garage;
      }
    });
    _oublierLignes();
    rafraichir();
  }

  /// Ligne qui alimente [id] à travers son relais ; null : section ordinaire
  /// (ou garage encore câblé sur sa propre sortie L298N).
  String? ligneRelais(String id) {
    if (!identical(_lignesTopo, c.topo)) {
      _oublierLignes();
      _lignesTopo = c.topo;
    }
    final ligne = _lignes.putIfAbsent(id, () => ligneDeGarage(c.layout, c.topo, id));
    if (ligne == null || materielDe(c).sections[id]?.type == TypeSortie.l298n) return null;
    return ligne;
  }

  /// Vrai si la polarité dessinée du garage est celle de sa ligne.
  bool _memeSens(String id, String ligne) => _sensGarages.putIfAbsent(id, () {
    Alimentation? premiere(String s) =>
        c.layout.alimentations.where((a) => c.topo.sectionParAlim[a.id] == s).firstOrNull;
    final a = premiere(id), b = premiere(ligne);
    return a == null || b == null || memePolarite(c.layout, c.def, c.topo, a, b);
  });

  /// Sens d'une section du garage exprimé dans celui de la ligne, et inversement.
  bool _convertir(String id, String ligne, bool avant) => _memeSens(id, ligne) ? avant : !avant;

  /// Puissance (%) et sens réellement demandés à la voie : pour un garage, ceux
  /// de la ligne si le relais est collé.
  TensionSection tensionDe(String id) {
    final s = section(id);
    final ligne = ligneRelais(id);
    if (ligne == null) return s;
    final l = section(ligne);
    return TensionSection(s.pct > 0 ? l.pct : 0, _convertir(id, ligne, l.avant));
  }

  /// Puissance réellement envoyée à la section.
  double _sortie(String id, double pct) => retenue(id) ? 0 : pct;
}
