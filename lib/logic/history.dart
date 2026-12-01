/// Annuler / rétablir par instantanés JSON (simples et sûrs).
class History {
  History(this.max);
  final int max;
  final List<String> _annuler = [];
  final List<String> _retablir = [];

  bool get peutAnnuler => _annuler.isNotEmpty;
  bool get peutRetablir => _retablir.isNotEmpty;

  void push(String etatAvant) {
    _annuler.add(etatAvant);
    if (_annuler.length > max) _annuler.removeAt(0);
    _retablir.clear();
  }

  String? annuler(String etatCourant) {
    if (_annuler.isEmpty) return null;
    _retablir.add(etatCourant);
    return _annuler.removeLast();
  }

  String? retablir(String etatCourant) {
    if (_retablir.isEmpty) return null;
    _annuler.add(etatCourant);
    return _retablir.removeLast();
  }

  void vider() {
    _annuler.clear();
    _retablir.clear();
  }
}
