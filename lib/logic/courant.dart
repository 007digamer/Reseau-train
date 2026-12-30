// V2 — Polarité et sens du courant.
//
// Chaque rail a deux files. On donne une identité géométrique stable à chaque
// file par un marquage de parité des connecteurs : une file « gauche » vue du
// connecteur A (dans le sens sortant du rail) est la file « droite » vue du
// connecteur B de l'autre côté d'une jonction ou du même chemin.
//
// À partir de la polarité choisie sur chaque alimentation, on déduit pour
// chaque segment alimenté quelle file est le + et quelle file est le −, y
// compris à travers une coupure simple (une seule file coupée : l'autre file,
// commune, continue de conduire et reste affichée avec son signe).
import '../model/layout.dart';
import 'topology.dart';
import 'alertes.dart';

/// Identité d'une file : composante géométrique + bit de parité.
class FileId {
  final int comp;
  final int bit;
  const FileId(this.comp, this.bit);
  FileId get autre => FileId(comp, 1 - bit);
  @override
  bool operator ==(Object o) => o is FileId && o.comp == comp && o.bit == bit;
  @override
  int get hashCode => comp * 2 + bit;
}

class InfoCoupureSimple {
  /// true : la file qui continue est le + ; false : le − ; null : inconnu
  /// (aucune alimentation ne la touche).
  final bool? continuePlus;
  const InfoCoupureSimple(this.continuePlus);
}

class Courant {
  /// Clé de segment -> signe de la file gauche / droite (dans le sens du
  /// chemin) : true = +, false = −. Absent : file non alimentée.
  final Map<String, bool> gauche = {};
  final Map<String, bool> droite = {};
  final Map<String, InfoCoupureSimple> coupuresSimples = {};
  final List<String> avertissements = [];
  final List<Alerte> alertes = [];

  void signaler(String texte, Alimentation a) {
    avertissements.add(texte);
    alertes.add(Alerte(Gravite.erreur, GroupeAlerte.alimentation, texte, alimentation: a.id, rails: [a.pos.rail]));
  }
}

class _Parite {
  final Map<String, int> bit = {};
  final Map<String, int> comp = {};
}

_Parite _calculerParite(Layout l, DefResolver def, Topologie t) {
  final adj = <String, List<String>>{};
  void lier(String a, String b) {
    adj.putIfAbsent(a, () => []).add(b);
    adj.putIfAbsent(b, () => []).add(a);
  }

  for (final r in l.rails) {
    final d = def(r.defId);
    for (final c in d.connecteurs) {
      adj.putIfAbsent(cleConn(r.id, c.id), () => []);
    }
    for (final ch in d.chemins) {
      if (ch.vers >= 0) lier(cleConn(r.id, ch.de), cleConn(r.id, ch.vers));
    }
  }
  for (final j in t.jonctions) {
    lier(j.a.cle, j.b.cle);
  }
  final res = _Parite();
  var n = 0;
  for (final k in adj.keys) {
    if (res.bit.containsKey(k)) continue;
    res.bit[k] = 0;
    res.comp[k] = n;
    final pile = <String>[k];
    while (pile.isNotEmpty) {
      final x = pile.removeLast();
      for (final y in adj[x]!) {
        if (res.bit.containsKey(y)) continue;
        res.bit[y] = 1 - res.bit[x]!;
        res.comp[y] = n;
        pile.add(y);
      }
    }
    n++;
  }
  return res;
}

/// File « gauche » d'un emplacement (sens du chemin, ou sens sortant du rail
/// à une jonction).
FileId? _fileGauche(Layout l, DefResolver def, _Parite p, Emplacement e) {
  RailInstance? r;
  for (final x in l.rails) {
    if (x.id == e.rail) {
      r = x;
      break;
    }
  }
  if (r == null) return null;
  final d = def(r.defId);
  if (e.connecteur != null) {
    final k = cleConn(r.id, e.connecteur!);
    final b = p.bit[k], c = p.comp[k];
    if (b == null || c == null) return null;
    return FileId(c, b);
  }
  final pi = e.chemin ?? 0;
  if (pi < 0 || pi >= d.chemins.length) return null;
  final k = cleConn(r.id, d.chemins[pi].de);
  final b = p.bit[k], c = p.comp[k];
  if (b == null || c == null) return null;
  return FileId(c, 1 - b);
}

/// Les files « + » de deux alimentations sont-elles la même file électrique ?
/// Vrai aussi quand on ne peut pas les comparer (voies non reliées).
bool memePolarite(Layout l, DefResolver def, Topologie t, Alimentation a, Alimentation b) {
  final p = _calculerParite(l, def, t);
  FileId? plus(Alimentation x) {
    final g = _fileGauche(l, def, p, x.pos);
    return x.polarite == 'd' ? g?.autre : g;
  }

  final fa = plus(a), fb = plus(b);
  return fa == null || fb == null || fa.comp != fb.comp || fa.bit == fb.bit;
}

/// Segments de part et d'autre d'une coupure : (avant, après).
(String?, String?) _segmentsAutour(
    Layout l, DefResolver def, Topologie t, Emplacement e) {
  RailInstance? r;
  for (final x in l.rails) {
    if (x.id == e.rail) {
      r = x;
      break;
    }
  }
  if (r == null) return (null, null);
  final d = def(r.defId);
  String? segConn(RailInstance rr, int conn) {
    final dd = def(rr.defId);
    for (var pi = 0; pi < dd.chemins.length; pi++) {
      final ch = dd.chemins[pi];
      if (ch.de == conn) return cleSegment(rr.id, pi, 0);
      if (ch.vers == conn) {
        final n = (t.coupuresParChemin[cleChemin(rr.id, pi)] ?? const <double>[]).length;
        return cleSegment(rr.id, pi, n);
      }
    }
    return null;
  }

  if (e.connecteur != null) {
    final a = segConn(r, e.connecteur!);
    final part = t.partenaire[cleConn(r.id, e.connecteur!)];
    String? b;
    if (part != null) {
      for (final x in l.rails) {
        if (x.id == part.rail) {
          b = segConn(x, part.conn);
          break;
        }
      }
    }
    return (a, b);
  }
  final pi = e.chemin ?? 0;
  if (pi < 0 || pi >= d.chemins.length || e.t == null) return (null, null);
  final ts = t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
  final idx = ts.where((x) => x < e.t!).length;
  return (cleSegment(r.id, pi, idx), cleSegment(r.id, pi, idx + 1));
}

/// [inversees] : alimentations en marche arrière (V6.9), + et − échangés.
Courant calculerCourant(Layout l, DefResolver def, Topologie t, {Set<String> inversees = const {}}) {
  final res = Courant();
  final p = _calculerParite(l, def, t);

  // --- Nœuds : (segment, côté) ; côté 0 = file gauche, 1 = file droite. ---
  final noeud = <String, int>{};
  final idFile = <FileId?>[];
  final parent = <int>[];
  int creer(String cle, FileId? f) {
    final n = parent.length;
    noeud[cle] = n;
    parent.add(n);
    idFile.add(f);
    return n;
  }

  int racine(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  void unir(int a, int b) {
    final ra = racine(a), rb = racine(b);
    if (ra != rb) parent[ra] = rb;
  }

  final segments = <String>[];
  for (final r in l.rails) {
    final d = def(r.defId);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final k = cleConn(r.id, d.chemins[pi].de);
      final b = p.bit[k], c = p.comp[k];
      for (var s = 0;; s++) {
        final ks = cleSegment(r.id, pi, s);
        if (!t.segments.containsKey(ks)) break;
        segments.add(ks);
        creer('$ks|0', b == null || c == null ? null : FileId(c, 1 - b));
        creer('$ks|1', b == null || c == null ? null : FileId(c, b));
      }
    }
  }
  int? n(String ks, int cote) => noeud['$ks|$cote'];
  int? coteDe(String ks, FileId f) {
    for (var c = 0; c < 2; c++) {
      final x = n(ks, c);
      if (x != null && idFile[x] == f) return c;
    }
    return null;
  }

  /// Segment qui touche un connecteur d'un rail.
  String? segConn(RailInstance rr, int conn) {
    final dd = def(rr.defId);
    for (var pi = 0; pi < dd.chemins.length; pi++) {
      final ch = dd.chemins[pi];
      if (ch.de == conn) return cleSegment(rr.id, pi, 0);
      if (ch.vers == conn) {
        final nn = (t.coupuresParChemin[cleChemin(rr.id, pi)] ?? const <double>[]).length;
        return cleSegment(rr.id, pi, nn);
      }
    }
    return null;
  }

  // Index par identifiant (évite un parcours complet à chaque jonction).
  final parId = <String, RailInstance>{};
  for (final x in l.rails) {
    parId.putIfAbsent(x.id, () => x);
  }
  RailInstance? rail(String id) => parId[id];

  // Coupures par emplacement.
  final coupJonction = <String, Coupure>{};
  for (final cp in l.coupures) {
    if (cp.pos.connecteur != null) {
      coupJonction[cleConn(cp.pos.rail, cp.pos.connecteur!)] = cp;
    }
  }
  FileId? fileCoupee(Coupure cp) {
    if (cp.type != 'simple') return null;
    final g = _fileGauche(l, def, p, cp.pos);
    if (g == null) return null;
    return cp.file == 'droite' ? g.autre : g;
  }

  // Continuité le long d'un chemin et entre chemins d'un même connecteur.
  for (final r in l.rails) {
    final d = def(r.defId);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final ts = t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
      for (var k = 0; k < ts.length; k++) {
        final cuts = l.coupures.where((c) =>
            c.pos.rail == r.id && c.pos.chemin == pi && c.pos.t != null && (c.pos.t! - ts[k]).abs() < 0.5);
        final tout = cuts.isEmpty || cuts.any((c) => c.type != 'simple');
        final coupees = {for (final c in cuts) fileCoupee(c)};
        final a = cleSegment(r.id, pi, k), b = cleSegment(r.id, pi, k + 1);
        for (var c = 0; c < 2; c++) {
          if (tout) continue;
          final x = n(a, c), y = n(b, c);
          if (x == null || y == null) continue;
          if (coupees.contains(idFile[x])) continue;
          unir(x, y);
        }
      }
    }
    // Chemins qui partagent un connecteur (aiguillages).
    for (final cn in d.connecteurs) {
      final touchants = <String>[];
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        if (ch.de == cn.id) touchants.add(cleSegment(r.id, pi, 0));
        if (ch.vers == cn.id) {
          final nn = (t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[]).length;
          touchants.add(cleSegment(r.id, pi, nn));
        }
      }
      for (var i = 1; i < touchants.length; i++) {
        for (var c = 0; c < 2; c++) {
          final x = n(touchants[0], c);
          if (x == null || idFile[x] == null) continue;
          final c2 = coteDe(touchants[i], idFile[x]!);
          final y = c2 == null ? null : n(touchants[i], c2);
          if (y != null) unir(x, y);
        }
      }
    }
  }
  // Jonctions entre rails.
  for (final j in t.jonctions) {
    final ra = rail(j.a.rail), rb = rail(j.b.rail);
    if (ra == null || rb == null) continue;
    final sa = segConn(ra, j.a.conn), sb = segConn(rb, j.b.conn);
    if (sa == null || sb == null) continue;
    final cp = coupJonction[j.a.cle] ?? coupJonction[j.b.cle];
    final coupee = cp == null ? null : fileCoupee(cp);
    final toutCoupe = cp != null && cp.type != 'simple';
    if (toutCoupe) continue;
    for (var c = 0; c < 2; c++) {
      final x = n(sa, c);
      if (x == null || idFile[x] == null) continue;
      if (coupee != null && idFile[x] == coupee) continue;
      final c2 = coteDe(sb, idFile[x]!);
      final y = c2 == null ? null : n(sb, c2);
      if (y != null) unir(x, y);
    }
  }

  // --- Sources : chaque alimentation impose + / − à ses deux files. ---
  String? segmentDe(Emplacement e) {
    final r = rail(e.rail);
    if (r == null) return null;
    if (e.connecteur != null) return segConn(r, e.connecteur!);
    final pi = e.chemin ?? 0;
    final ts = t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[];
    final idx = ts.where((x) => x < (e.t ?? 0)).length;
    final ks = cleSegment(r.id, pi, idx);
    return t.segments.containsKey(ks) ? ks : null;
  }

  final signe = <int, bool>{};
  for (final a in l.alimentations) {
    final ks = segmentDe(a.pos);
    if (ks == null) continue;
    final gauchePlus = (a.polarite != 'd') != inversees.contains(a.id);
    final xg = n(ks, 0), xd = n(ks, 1);
    if (xg == null || xd == null) continue;
    if (racine(xg) == racine(xd)) {
      res.signaler('Alimentation ${a.id} : ses deux files sont reliées (boucle de retournement ?) — court-circuit', a);
      continue;
    }
    for (final (x, plus) in [(xg, gauchePlus), (xd, !gauchePlus)]) {
      final r = racine(x);
      final deja = signe[r];
      if (deja != null && deja != plus) {
        res.signaler('Alimentation ${a.id} : une file reçoit à la fois + et − (court-circuit entre alimentations)', a);
      } else {
        signe[r] = plus;
      }
    }
  }
  // Une même racine ne peut pas avoir été signée deux fois différemment ;
  // les racines ont pu changer : on relit les signes une fois les unions finies.
  for (final ks in segments) {
    final xg = n(ks, 0)!, xd = n(ks, 1)!;
    final g = signe[racine(xg)], d = signe[racine(xd)];
    if (g != null) res.gauche[ks] = g;
    if (d != null) res.droite[ks] = d;
  }

  // --- Coupures simples : signe de la file qui continue. ---
  for (final cp in l.coupures) {
    if (cp.type != 'simple') continue;
    final coupee = fileCoupee(cp);
    if (coupee == null) continue;
    final continue_ = coupee.autre;
    final (sa, sb) = _segmentsAutour(l, def, t, cp.pos);
    bool? sg;
    for (final ks in [sa, sb]) {
      if (ks == null || sg != null) continue;
      final c = coteDe(ks, continue_);
      final x = c == null ? null : n(ks, c);
      if (x != null) sg = signe[racine(x)];
    }
    res.coupuresSimples[cp.id] = InfoCoupureSimple(sg);
  }
  return res;
}
