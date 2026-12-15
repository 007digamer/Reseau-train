// V4.6 : couleur des feux et occupation des cantons (logique pure).
import '../model/automatismes.dart';

enum CouleurFeu { rouge, orange, vert }

String lettreFeu(CouleurFeu c) => switch (c) { CouleurFeu.rouge => 'R', CouleurFeu.orange => 'O', CouleurFeu.vert => 'V' };

/// Canton qui suit [section] dans le sens demandé (en marche arrière : celui
/// qui la précède), selon la position des aiguillages.
String? cantonSuivant(Automatismes a, String section, int Function(String) etatAig, {bool avant = true}) {
  bool ok(Suite s) => s.si.entries.every((e) => etatAig(e.key) == e.value);
  if (avant) {
    for (final s in a.canton(section)?.suites ?? const <Suite>[]) {
      if (ok(s) && s.section != section) return s.section;
    }
    return null;
  }
  for (final c in a.cantons) {
    if (c.section != section && c.suites.any((s) => s.section == section && ok(s))) return c.section;
  }
  return null;
}

/// Occupation des cantons, déduite des détecteurs.
class Occupation {
  final Set<String> detecteurs = {}; // détecteurs actifs
  final Set<String> memorises = {}; // cantons occupés par impulsion

  bool occupe(Automatismes a, String section) {
    final c = a.canton(section);
    if (c == null) return false;
    return c.parImpulsion ? memorises.contains(section) : c.detecteurs.any(detecteurs.contains);
  }

  /// Un détecteur change d'état. Au front montant, le canton qui le porte
  /// devient occupé et ceux qui y menaient (mode impulsion) sont libérés.
  void detecteur(Automatismes a, String rail, bool actif, int Function(String) etatAig, {bool Function(String)? avant}) {
    final change = actif ? detecteurs.add(rail) : detecteurs.remove(rail);
    if (!change || !actif) return;
    for (final c in a.cantons) {
      if (!c.detecteurs.contains(rail)) continue;
      memorises.add(c.section);
      for (final p in a.cantons) {
        if (p.section == c.section) continue;
        if (cantonSuivant(a, p.section, etatAig, avant: avant?.call(p.section) ?? true) == c.section) {
          memorises.remove(p.section);
        }
      }
    }
  }

  void liberer(String section) => memorises.remove(section);
}

CouleurFeu couleurFeu(Automatismes a, Feu f,
    {required int Function(String) etatAig, required Occupation occupation, Set<String> forces = const {}}) {
  bool arret(Feu x) =>
      forces.contains(x.id) ||
      x.detecteurs.any(occupation.detecteurs.contains) ||
      (x.canton != null && occupation.occupe(a, x.canton!)) ||
      x.exige.entries.any((e) => etatAig(e.key) != e.value);
  if (arret(f)) return CouleurFeu.rouge;
  if (f.ralentir.entries.any((e) => etatAig(e.key) == e.value)) return CouleurFeu.orange;
  final s = f.suivant == null || f.suivant == f.id ? null : a.feu(f.suivant!);
  if (s != null && arret(s)) return CouleurFeu.orange;
  return CouleurFeu.vert;
}

/// V5.4 : état d'un passage à niveau (non enregistré). Temps en secondes.
class EtatPassage {
  bool _main = false; // fermé à la main
  String? _entree; // côté par lequel le train est arrivé
  double? _ouvrirA, _limite;

  bool get ferme => _main || _entree != null;

  /// Prochaine réouverture programmée, ou null.
  double? get echeance {
    final a = _ouvrirA, b = _limite;
    if (a == null || b == null) return a ?? b;
    return a < b ? a : b;
  }

  /// Front montant d'un détecteur.
  void detecteur(PassageNiveau p, String det, double t) {
    final cote = p.coteA.contains(det) ? 'A' : (p.coteB.contains(det) ? 'B' : null);
    if (cote == null) return;
    _limite = p.delaiMax > 0 ? t + p.delaiMax : null;
    if (_entree == null) {
      _entree = cote;
      _ouvrirA = null;
    } else {
      _ouvrirA = cote == _entree ? null : t + p.delai;
    }
  }

  void tic(double t) {
    final e = echeance;
    if (e != null && t >= e) _ouvrir();
  }

  /// Toucher : ouvre un passage fermé, ferme un passage ouvert.
  void basculer() {
    if (ferme) {
      _main = false;
      _ouvrir();
    } else {
      _main = true;
    }
  }

  void _ouvrir() {
    _entree = null;
    _ouvrirA = null;
    _limite = null;
  }
}
