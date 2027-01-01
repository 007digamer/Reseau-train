// Interface des extensions (« addons »). Voir docs/ADDONS.md.
//
// Règle de compatibilité : un ajout avec valeur par défaut ne change rien ; un
// membre supprimé ou modifié incrémente [kApiAddons], et le composeur refuse
// alors les extensions écrites pour l'ancienne interface.
import 'dart:ui';

/// Version de l'interface des extensions.
const int kApiAddons = 1;

/// Identifiant d'extension : sert aux noms de fichiers publiés et aux plans.
final RegExp kIdAddon = RegExp(r'^[a-z][a-z0-9_]{1,23}$');

/// Extrémité raccordable d'un élément, en repère local (mm). [cap] est la
/// direction sortante en degrés, sens horaire, 0 = vers +x.
class Extremite {
  const Extremite(this.x, this.y, this.cap);
  final double x, y, cap;
}

/// Ce qu'un élément reçoit pour se dessiner (champs ajoutés au fil des versions).
class ContexteDessin {
  const ContexteDessin({required this.px, required this.sombre, this.selectionne = false, this.simulation = false});

  /// Taille d'un pixel d'écran, en mm.
  final double px;
  final bool sombre, selectionne, simulation;
}

typedef DessinElement = void Function(Canvas canvas, ContexteDessin d);

/// Type d'élément posable sur le plan. Repère local : origine au centre, mm ;
/// [longueur] selon x, [largeur] selon y.
class TypeElement {
  const TypeElement({
    required this.id,
    required this.nom,
    required this.longueur,
    required this.largeur,
    required this.dessiner,
    this.extremites = const [],
  });

  /// Enregistré dans les plans : ne jamais le renommer.
  final String id;
  final String nom;
  final double longueur, largeur;
  final DessinElement dessiner;
  final List<Extremite> extremites;
}

/// Une extension « extends » cette classe (jamais « implements »), pour que les
/// membres ajoutés plus tard gardent leur valeur par défaut.
abstract class Addon {
  const Addon();
  String get id;
  String get nom;
  String get version;
  List<TypeElement> get elements => const [];
}
