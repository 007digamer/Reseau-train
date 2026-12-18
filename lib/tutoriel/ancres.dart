// V5.7 : ancres des visites guidées. Un widget enveloppé dans [AncreTuto] peut
// être éclairé par une visite (cadre lumineux + bulle) : la visite retrouve sa
// position à l'écran par son identifiant, sans que l'écran ait à la connaître.
import 'package:flutter/material.dart';

/// Contexte d'écran où se trouve l'utilisateur.
enum Ctx {
  /// N'importe où.
  aucun,

  /// Liste des réseaux.
  accueil,

  /// Dans un réseau (n'importe quel onglet).
  projet,
  conception,

  /// Simulation en plein écran (un seul bouton rond).
  simulation,

  /// Simulation avec sa colonne d'icônes (câblage, blocs…).
  simulationFenetre,

  /// Simulation, plein écran ou non.
  simulationQuelconque,
  trains,
}

/// Onglet du réseau ouvert (0 Conception, 1 Simulation, 2 Trains) ; null = liste des réseaux.
final ValueNotifier<int?> tutoOnglet = ValueNotifier<int?>(null);

/// Simulation en plein écran.
final ValueNotifier<bool> tutoPlein = ValueNotifier<bool>(false);

/// Onglet du panneau de pilotage (0 Conduire, 1 Trains, 2 Réseau, 3 Carte).
final ValueNotifier<int> tutoPilotage = ValueNotifier<int>(0);

Ctx contexteActuel() {
  final o = tutoOnglet.value;
  if (o == null) return Ctx.accueil;
  if (o == 0) return Ctx.conception;
  if (o == 2) return Ctx.trains;
  return tutoPlein.value ? Ctx.simulation : Ctx.simulationFenetre;
}

bool contexteSatisfait(Ctx requis, Ctx actuel) {
  switch (requis) {
    case Ctx.aucun:
      return true;
    case Ctx.projet:
      return actuel != Ctx.accueil;
    case Ctx.simulationQuelconque:
      return actuel == Ctx.simulation || actuel == Ctx.simulationFenetre;
    case Ctx.accueil:
    case Ctx.conception:
    case Ctx.simulation:
    case Ctx.simulationFenetre:
    case Ctx.trains:
      return requis == actuel;
  }
}

/// Nombre d'écrans de saisie ouverts par-dessus l'appli (dialogues, menus, routes
/// nommées [kRouteMasquee]) : la visite guidée s'efface tant qu'il y en a un.
final ValueNotifier<int> tutoMasques = ValueNotifier<int>(0);

/// Nom de route à donner à un écran plein page que la visite ne doit pas couvrir.
const String kRouteMasquee = 'tuto-masquee';

bool _routeMasquee(Route<dynamic>? r) => r is PopupRoute || r?.settings.name == kRouteMasquee;

/// À passer à `MaterialApp.navigatorObservers`.
class ObservateurTuto extends NavigatorObserver {
  void _delta(int d) {
    final v = tutoMasques.value + d;
    tutoMasques.value = v < 0 ? 0 : v;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routeMasquee(route)) _delta(1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routeMasquee(route)) _delta(-1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routeMasquee(route)) _delta(-1);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_routeMasquee(oldRoute)) _delta(-1);
    if (_routeMasquee(newRoute)) _delta(1);
  }
}

final Map<String, GlobalKey> _cles = <String, GlobalKey>{};
final Map<String, Rect? Function()> _dynamiques = <String, Rect? Function()>{};

/// Enveloppe un widget pour qu'une visite guidée puisse l'éclairer.
/// Chaque identifiant ne doit exister qu'une fois à la fois dans l'arbre.
class AncreTuto extends StatelessWidget {
  const AncreTuto(this.id, {super.key, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _cles.putIfAbsent(id, () => GlobalKey(debugLabel: 'ancre-$id')), child: child);
}

/// Ancre calculée (par exemple un rail du plan, qui n'est pas un widget).
/// [f] renvoie un rectangle en coordonnées de l'écran, ou null si absent.
void enregistrerAncreDyn(String id, Rect? Function() f) => _dynamiques[id] = f;

void retirerAncreDyn(String id) => _dynamiques.remove(id);

/// Rectangle (coordonnées de l'écran) d'une ancre, ou null si elle n'est pas affichée.
/// `id#k/n` désigne le k-ième des n segments égaux (de gauche à droite).
Rect? rectAncre(String spec) {
  var id = spec;
  int? k, n;
  final h = spec.indexOf('#');
  if (h >= 0) {
    id = spec.substring(0, h);
    final parts = spec.substring(h + 1).split('/');
    if (parts.length == 2) {
      k = int.tryParse(parts[0]);
      n = int.tryParse(parts[1]);
    }
  }
  Rect? r;
  final dyn = _dynamiques[id];
  if (dyn != null) {
    r = dyn();
  } else {
    final ro = _cles[id]?.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      r = ro.localToGlobal(Offset.zero) & ro.size;
    }
  }
  if (r == null || r.isEmpty || !r.isFinite) return null;
  if (k != null && n != null && n > 0) {
    final w = r.width / n;
    r = Rect.fromLTWH(r.left + w * k, r.top, w, r.height);
  }
  return r;
}

/// Première ancre présente d'une liste `a|b|c`, ou null.
String? ancrePresente(String liste) {
  for (final a in liste.split('|')) {
    if (rectAncre(a) != null) return a;
  }
  return null;
}

bool ancreAffichee(String liste) => ancrePresente(liste) != null;
