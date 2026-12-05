// Lignes de texte et transport série (USB, Wi-Fi) vers la carte.

/// Découpe un flux d'octets en lignes (tampon entre deux lectures).
class DecoupeurLignes {
  String _reste = '';
  List<String> ajouter(String morceau) {
    final t = _reste + morceau;
    final lignes = t.split(RegExp(r'\r?\n'));
    _reste = lignes.removeLast();
    return lignes.where((l) => l.trim().isNotEmpty).toList();
  }
}

/// Port série disponible (nom affiché + identifiant).
class PortSerie {
  final String id;
  final String nom;
  const PortSerie(this.id, this.nom);
}

/// Transport série (implémenté par la plateforme ; remplaçable en test).
abstract class TransportSerie {
  Future<List<PortSerie>> lister();
  Future<void> ouvrir(PortSerie p, int baud);
  Stream<String> get texte;
  Future<void> ecrire(String texte);
  Future<void> fermer();
}
