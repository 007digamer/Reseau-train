// Interface des extensions (« addons »). Voir docs/ADDONS.md.
//
// Règle de compatibilité : un ajout avec valeur par défaut ne change rien ; un
// membre supprimé ou modifié incrémente [kApiAddons], et le composeur refuse
// alors les extensions écrites pour l'ancienne interface.
import 'package:flutter/widgets.dart';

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

/// Ce que l'application met à disposition d'une extension (plan ouvert).
abstract class HoteAddon {
  /// Prévient des changements du plan (modification, annulation, import).
  Listenable get changements;

  /// Données de l'extension dans le plan (null : rien encore). À relire après
  /// chaque changement : « annuler » remplace les objets.
  Map<String, dynamic>? get donnees;

  /// Modification annulable et enregistrée. Les appels successifs de même
  /// [fusion], rapprochés, ne forment qu'une étape d'annulation.
  void modifier(void Function(Map<String, dynamic> donnees) f, {String? fusion});

  bool get peutAnnuler;
  bool get peutRetablir;
  void annuler();
  void retablir();

  String get nomReseau;

  /// Rectangles de la table, en mm.
  List<Rect> get table;

  /// Tracé des voies ferrées du plan, en mm (pour les dessiner en fond).
  List<List<Offset>> get voiesTrain;

  /// Enregistre un fichier texte choisi par l'utilisateur ; null si annulé.
  Future<String?> enregistrerFichier(String nom, String contenu);

  /// Ports série disponibles (câble USB).
  Future<List<String>> listerPorts();

  /// Ouvre un port série, indépendant de la liaison des trains.
  Future<PortAddon> ouvrirPort(String nom, {int baud = 115200});
}

/// Port série ouvert pour une extension.
abstract class PortAddon {
  /// Lignes reçues, sans le saut de ligne.
  Stream<String> get lignes;
  Future<void> envoyer(String ligne);
  Future<void> fermer();
}

/// Espace de travail d'une extension : un choix « Train | [nom] » apparaît dans
/// Conception et Simulation, et l'extension dessine alors tout l'écran.
class Atelier {
  const Atelier({required this.nom, required this.icone, required this.conception, this.simulation});
  final String nom;
  final IconData icone;
  final Widget Function(BuildContext context, HoteAddon hote) conception;
  final Widget Function(BuildContext context, HoteAddon hote)? simulation;
}

/// Une extension « extends » cette classe (jamais « implements »), pour que les
/// membres ajoutés plus tard gardent leur valeur par défaut.
abstract class Addon {
  const Addon();
  String get id;
  String get nom;
  String get version;
  List<TypeElement> get elements => const [];

  /// Espace de travail propre à l'extension (7.3).
  Atelier? get atelier => null;

  /// Convertit à l'ouverture d'un plan les données d'une version précédente ;
  /// renvoie vrai si elles ont changé (7.3).
  bool migrer(Map<String, dynamic> donnees) => false;

  /// Dessin discret sur le plan des trains, en mm (7.3).
  void dessinerFond(Canvas canvas, Map<String, dynamic> donnees, ContexteDessin d) {}
}
