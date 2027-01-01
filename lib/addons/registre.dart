// Extensions présentes dans l'application en cours d'exécution.
import 'api.dart';
import 'installes.dart';

class Registre {
  /// Remplaçable par les tests.
  static List<Addon> addons = kAddonsInstalles;

  static List<String> get ids => [for (final a in addons) a.id]..sort();

  static Addon? addon(String id) {
    for (final a in addons) {
      if (a.id == id) return a;
    }
    return null;
  }

  static TypeElement? type(String addonId, String typeId) {
    for (final t in addon(addonId)?.elements ?? const <TypeElement>[]) {
      if (t.id == typeId) return t;
    }
    return null;
  }
}
