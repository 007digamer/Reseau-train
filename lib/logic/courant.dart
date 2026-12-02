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
import '../model/track_def.dart';
import 'topology.dart';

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
  /// true : la file qui continue est le + ; false : le − ; null : inconnu.
  final bool? continuePlus;
  /// Sections de part et d'autre (ids), si connues.
  final String? sectionA, sectionB;
  const InfoCoupureSimple(this.continuePlus, this.sectionA, this.sectionB);
}

class Courant {
  /// Clé de segment -> la file gauche (dans le sens du chemin) est le +.
  /// Absent : section non alimentée ou polarité inconnue.
  final Map<String, bool> gauchePlus = {};
  final Map<String, InfoCoupureSimple> coupuresSimples = {};
  final List<String> avertissements = [];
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

Courant calculerCourant(Layout l, DefResolver def, Topologie t) {
  final res = Courant();
  final p = _calculerParite(l, def, t);

  // Polarité de chaque section : file + déduite de ses alimentations.
  final plusSection = <String, FileId>{};
  for (final a in l.alimentations) {
    final sid = t.sectionParAlim[a.id];
    if (sid == null) continue;
    final g = _fileGauche(l, def, p, a.pos);
    if (g == null) continue;
    final plus = a.polarite == 'd' ? g.autre : g;
    final deja = plusSection[sid];
    if (deja != null && deja != plus) {
      res.avertissements.add(
          'Section $sid : les alimentations ont des polarités opposées (court-circuit entre alimentations)');
    } else {
      plusSection[sid] = plus;
    }
  }

  // Sens gauche/droite de chaque segment alimenté.
  for (final r in l.rails) {
    final d = def(r.defId);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final k = cleConn(r.id, d.chemins[pi].de);
      final b = p.bit[k], c = p.comp[k];
      if (b == null || c == null) continue;
      final gauche = FileId(c, 1 - b);
      for (var s = 0;; s++) {
        final ks = cleSegment(r.id, pi, s);
        if (!t.segments.containsKey(ks)) break;
        final sid = t.sectionParSegment[ks];
        final plus = sid == null ? null : plusSection[sid];
        if (plus == null || plus.comp != c) continue;
        res.gauchePlus[ks] = gauche == plus;
      }
    }
  }

  // Coupures simples : la file non coupée continue entre les deux sections.
  for (final cp in l.coupures) {
    if (cp.type != 'simple') continue;
    final g = _fileGauche(l, def, p, cp.pos);
    if (g == null) continue;
    final coupee = cp.file == 'droite' ? g.autre : g;
    final continue_ = coupee.autre;
    final (sa, sb) = _segmentsAutour(l, def, t, cp.pos);
    final secA = sa == null ? null : t.sectionParSegment[sa];
    final secB = sb == null ? null : t.sectionParSegment[sb];
    bool? signe(String? sec) {
      final plus = sec == null ? null : plusSection[sec];
      if (plus == null || plus.comp != continue_.comp) return null;
      return plus == continue_;
    }

    final x = signe(secA), y = signe(secB);
    if (x != null && y != null && x != y) {
      res.avertissements.add(
          'Coupure ${cp.id} : la file commune est + dans la section $secA et − dans la section $secB (court-circuit)');
    }
    res.coupuresSimples[cp.id] = InfoCoupureSimple(x ?? y, secA, secB);
  }
  return res;
}
