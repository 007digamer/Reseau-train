// Présence d'un tag sur le lecteur. La carte répète « UID:… » tant que le tag
// est posé : la fiche ne doit s'ouvrir qu'à son arrivée.
class PresenceTag {
  PresenceTag({this.delaiRetrait = const Duration(milliseconds: 2500)});

  /// Sans lecture pendant ce délai, le tag est considéré comme retiré.
  final Duration delaiRetrait;
  String? _uid;
  DateTime? _vu;

  /// Tag actuellement posé, ou null.
  String? present(DateTime maintenant) {
    final v = _vu;
    if (v == null || maintenant.difference(v) >= delaiRetrait) return null;
    return _uid;
  }

  /// Enregistre une lecture ; vrai si ce tag vient d'arriver.
  bool lire(String uid, DateTime maintenant) {
    final arrive = present(maintenant) != uid;
    _uid = uid;
    _vu = maintenant;
    return arrive;
  }

  void oublier() {
    _uid = null;
    _vu = null;
  }
}
