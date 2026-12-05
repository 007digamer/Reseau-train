// Avertissements structurés : gravité, rubrique et élément(s) en cause.
import '../model/cablage.dart';

/// De la plus grave à la moins grave.
enum Gravite { erreur, avertissement, info }

enum GroupeAlerte { voie, sections, aiguillages, alimentation, cablage }

const Map<GroupeAlerte, String> kNomsGroupes = {
  GroupeAlerte.voie: 'Voie',
  GroupeAlerte.sections: 'Sections',
  GroupeAlerte.aiguillages: 'Aiguillages',
  GroupeAlerte.alimentation: 'Alimentation et courant',
  GroupeAlerte.cablage: 'Câblage',
};

const Map<Gravite, String> kNomsGravites = {
  Gravite.erreur: 'Erreurs',
  Gravite.avertissement: 'Avertissements',
  Gravite.info: 'Informations',
};

class Alerte {
  final Gravite gravite;
  final GroupeAlerte groupe;
  final String texte;
  final List<String> rails;
  final String? alimentation;
  final String? composant;
  final List<Borne> bornes;
  const Alerte(this.gravite, this.groupe, this.texte,
      {this.rails = const [], this.alimentation, this.composant, this.bornes = const []});

  /// À montrer dans la vue câblage plutôt que sur le plan de conception.
  bool get surCablage => groupe == GroupeAlerte.cablage;
}
