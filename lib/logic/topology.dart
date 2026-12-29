// Topologie : connexions entre rails, sections d'alimentation, avertissements,
// et export du graphe de voies pour la future simulation.
import '../model/geometry.dart';
import '../model/layout.dart';
import '../model/track_def.dart';
import 'alertes.dart';

typedef DefResolver = TrackDef Function(String defId);

String cleConn(String rail, int c) => '$rail.c$c';
String cleChemin(String rail, int ch) => '$rail/$ch';
String cleSegment(String rail, int ch, int k) => '$rail/$ch/$k';

int compareIds(String a, String b) {
  final na = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), ''));
  final nb = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), ''));
  if (na != null && nb != null && na != nb) return na.compareTo(nb);
  return a.compareTo(b);
}

class ConnRef {
  final String rail;
  final int conn;
  const ConnRef(this.rail, this.conn);
  String get cle => cleConn(rail, conn);
}

class Jonction {
  final ConnRef a;
  final ConnRef b;
  /// V6.2 : écart entre les deux extrémités (mm).
  final double ecart;
  const Jonction(this.a, this.b, [this.ecart = 0]);
  /// Raccord qui n'existe que grâce au jeu des éclisses.
  bool get forcee => ecart > kJeuMin;
}

class SegmentInfo {
  final String cle;
  final String rail;
  final int chemin;
  final int index;
  final double t0;
  final double t1;
  const SegmentInfo(
      this.cle, this.rail, this.chemin, this.index, this.t0, this.t1);
}

class Topologie {
  final Map<String, ConnRef> partenaire = {};
  final List<Jonction> jonctions = [];
  final Map<String, List<double>> coupuresParChemin = {};
  final Map<String, SegmentInfo> segments = {};
  final Map<String, String> sectionParSegment = {};
  final Map<String, String> sectionParAlim = {};
  final Set<String> sectionsAlimentees = {};
  final List<String> avertissements = [];
  final List<Alerte> alertes = [];
  final Map<String, List<String>> avertissementsSection = {};

  /// V6.8 : connecteurs (de, vers) de chaque chemin, et sections des segments
  /// qui touchent chaque connecteur.
  final Map<String, (int, int)> extremites = {};
  final Map<String, Set<String>> sectionsAuConnecteur = {};
}

class _PtConn {
  final RailInstance rail;
  final int conn;
  final Pose p;
  _PtConn(this.rail, this.conn, this.p);
  String get cle => cleConn(rail.id, conn);
}

class _UF {
  final _idx = <String, int>{};
  final _p = <int>[];
  int id(String k) {
    final e = _idx[k];
    if (e != null) return e;
    final n = _p.length;
    _idx[k] = n;
    _p.add(n);
    return n;
  }

  int _find(int a) {
    while (_p[a] != a) {
      _p[a] = _p[_p[a]];
      a = _p[a];
    }
    return a;
  }

  int root(String k) => _find(id(k));
  void union(String a, String b) {
    final ra = root(a), rb = root(b);
    if (ra != rb) _p[ra] = rb;
  }
}

/// Union-find avec parité : détecte les boucles de retournement
/// (cycle impair = la file gauche rejoint la file droite = court-circuit).
class _UFParite {
  final _idx = <String, int>{};
  final _p = <int>[];
  final _par = <int>[];
  int _id(String k) {
    final e = _idx[k];
    if (e != null) return e;
    final n = _p.length;
    _idx[k] = n;
    _p.add(n);
    _par.add(0);
    return n;
  }

  (int, int) _find(int a) {
    var par = 0;
    var x = a;
    while (_p[x] != x) {
      par ^= _par[x];
      x = _p[x];
    }
    return (x, par);
  }

  bool unir(String a, String b, int parite) {
    final (ra, pa) = _find(_id(a));
    final (rb, pb) = _find(_id(b));
    if (ra == rb) return (pa ^ pb) == parite;
    _p[ra] = rb;
    _par[ra] = pa ^ pb ^ parite;
    return true;
  }
}

double altitudeConnecteur(Layout l, RailInstance r, int c) {
  final a = r.altitudes[c];
  if (a != null) return a;
  for (final n in l.niveaux) {
    if (n.id == r.niveau) return n.altitude;
  }
  return 0;
}

String coeurEffectif(RailInstance r, TrackDef d) => r.coeur ?? d.coeur;

/// Index de l'état courant (borné) et chemins actifs d'un rail posé.
int etatEffectif(RailInstance r, TrackDef d) =>
    d.etats.isEmpty ? 0 : r.etat.clamp(0, d.etats.length - 1).toInt();

Set<int> cheminsActifs(RailInstance r, TrackDef d) =>
    d.etats.isEmpty ? <int>{} : d.etats[etatEffectif(r, d)].toSet();

Topologie calculerTopologie(Layout layout, DefResolver def) {
  final t = Topologie();
  final railsParId = {for (final r in layout.rails) r.id: r};

  // 1. Connexions géométriques (caps opposés à 3° près). Les raccords les plus
  // proches d'abord : un raccord exact passe avant un raccord avec du jeu.
  final pts = <_PtConn>[];
  for (final r in layout.rails) {
    final d = def(r.defId);
    final rp = r.pose;
    for (final c in d.connecteurs) {
      pts.add(_PtConn(r, c.id, c.pose.toWorld(rp)));
    }
  }
  pts.sort((a, b) => a.p.x.compareTo(b.p.x));
  final jeu = layout.jeuJonction;
  final raccords = <(double, _PtConn, _PtConn)>[];
  for (var i = 0; i < pts.length; i++) {
    final a = pts[i];
    for (var j = i + 1; j < pts.length; j++) {
      final b = pts[j];
      if (b.p.x - a.p.x > jeu) break;
      if (b.rail.id == a.rail.id) continue;
      final ecart = (b.p.offset - a.p.offset).distance;
      if (ecart > jeu) continue;
      if (diffDeg(a.p.cap, b.p.cap + 180).abs() > 3.0) continue;
      // V5.3 : HO et HOe ne s'emboîtent pas (circuits séparés).
      if (def(a.rail.defId).ecartement != def(b.rail.defId).ecartement) continue;
      raccords.add((ecart, a, b));
    }
  }
  raccords.sort((u, v) => u.$1.compareTo(v.$1));
  for (final (ecart, a, b) in raccords) {
    if (t.partenaire.containsKey(a.cle) || t.partenaire.containsKey(b.cle)) continue;
    final ra = ConnRef(a.rail.id, a.conn), rb = ConnRef(b.rail.id, b.conn);
    t.partenaire[ra.cle] = rb;
    t.partenaire[rb.cle] = ra;
    t.jonctions.add(Jonction(ra, rb, ecart));
  }

  // 2. Coupures.
  final coupJonction = <String, String>{}; // clé connecteur -> type
  final coupDoubleChemin = <String>{};
  // V3.2 : un rail de catégorie « coupure » (Jouef R618, double isolation)
  // coupe les deux files au milieu de son premier chemin, même sans marqueur.
  final coupuresEff = <Coupure>[...layout.coupures];
  for (final r in layout.rails) {
    final d = def(r.defId);
    if (d.categorie != 'coupure' || d.chemins.isEmpty) continue;
    if (layout.coupures.any((c) => c.pos.rail == r.id && c.pos.chemin != null)) {
      continue;
    }
    coupuresEff.add(Coupure('auto:${r.id}',
        Emplacement.surRail(r.id, 0, d.chemins[0].geom.length / 2)));
  }
  for (final c in coupuresEff) {
    final e = c.pos;
    if (!railsParId.containsKey(e.rail)) continue;
    if (e.connecteur != null) {
      final k = cleConn(e.rail, e.connecteur!);
      coupJonction[k] = c.type;
      final p = t.partenaire[k];
      if (p != null) coupJonction[p.cle] = c.type;
    } else if (e.chemin != null && e.t != null) {
      final kc = cleChemin(e.rail, e.chemin!);
      t.coupuresParChemin.putIfAbsent(kc, () => []).add(e.t!);
      if (c.type == 'double') coupDoubleChemin.add(kc);
    }
  }

  // 3. Segments électriques et union-find.
  final uf = _UF();
  for (final r in layout.rails) {
    final d = def(r.defId);
    final milieux = <String>[];
    final actifs = cheminsActifs(r, d);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      // Plaque tournante : seul le pont aligné conduit le courant.
      if (d.selonEtat && !actifs.contains(pi)) continue;
      final ch = d.chemins[pi];
      final len = ch.geom.length;
      final kc = cleChemin(r.id, pi);
      t.extremites[kc] = (ch.de, ch.vers);
      final ts = (t.coupuresParChemin[kc] ?? const <double>[])
          .where((x) => x > 0.5 && x < len - 0.5)
          .toList()
        ..sort();
      if (ts.isEmpty) {
        t.coupuresParChemin.remove(kc);
      } else {
        t.coupuresParChemin[kc] = ts;
      }
      final bornes = <double>[0.0, ...ts, len];
      for (var k = 0; k < bornes.length - 1; k++) {
        final ks = cleSegment(r.id, pi, k);
        t.segments[ks] = SegmentInfo(ks, r.id, pi, k, bornes[k], bornes[k + 1]);
        uf.id(ks);
      }
      uf.union(cleSegment(r.id, pi, 0), cleConn(r.id, ch.de));
      if (ch.vers >= 0) {
        uf.union(cleSegment(r.id, pi, ts.length), cleConn(r.id, ch.vers));
      }
      if (d.relieInterne) {
        milieux.add(cleSegment(r.id, pi, ts.where((x) => x < len / 2).length));
      }
    }
    for (var i = 1; i < milieux.length; i++) {
      uf.union(milieux[0], milieux[i]);
    }
  }
  for (final j in t.jonctions) {
    if (coupJonction.containsKey(j.a.cle) || coupJonction.containsKey(j.b.cle)) {
      continue;
    }
    uf.union(j.a.cle, j.b.cle);
  }

  String? segmentDe(Emplacement e) {
    final r = railsParId[e.rail];
    if (r == null) return null;
    final d = def(r.defId);
    if (e.connecteur != null) {
      for (var pi = 0; pi < d.chemins.length; pi++) {
        final ch = d.chemins[pi];
        if (ch.de == e.connecteur) return cleSegment(r.id, pi, 0);
        if (ch.vers == e.connecteur) {
          final n = (t.coupuresParChemin[cleChemin(r.id, pi)] ?? const <double>[])
              .length;
          return cleSegment(r.id, pi, n);
        }
      }
      return null;
    }
    if (e.chemin == null || e.t == null || e.chemin! >= d.chemins.length) {
      return null;
    }
    final ts = t.coupuresParChemin[cleChemin(r.id, e.chemin!)] ?? const <double>[];
    return cleSegment(r.id, e.chemin!, ts.where((x) => x < e.t!).length);
  }

  // 4. Composantes -> sections.
  final comps = <int, List<String>>{};
  for (final ks in t.segments.keys) {
    comps.putIfAbsent(uf.root(ks), () => []).add(ks);
  }
  final alimParRoot = <int, List<Alimentation>>{};
  for (final a in layout.alimentations) {
    final s = segmentDe(a.pos);
    if (s == null || !t.segments.containsKey(s)) continue;
    alimParRoot.putIfAbsent(uf.root(s), () => []).add(a);
  }

  // Identifiants stables : appariement par recouvrement maximal.
  final anciennes = List<Section>.of(layout.sections);
  final compList = comps.entries.toList();
  final paires = <(int, int, int)>[];
  for (var i = 0; i < compList.length; i++) {
    final set = compList[i].value.toSet();
    for (var k = 0; k < anciennes.length; k++) {
      var n = 0;
      for (final s in anciennes[k].segments) {
        if (set.contains(s)) n++;
      }
      if (n > 0) paires.add((i, k, n));
    }
  }
  paires.sort((a, b) => b.$3.compareTo(a.$3));
  final compVersAnc = <int, int>{};
  final ancUtilisee = <int>{};
  for (final p in paires) {
    if (compVersAnc.containsKey(p.$1) || ancUtilisee.contains(p.$2)) continue;
    compVersAnc[p.$1] = p.$2;
    ancUtilisee.add(p.$2);
  }
  final couleursPrises = <int>{for (final k in ancUtilisee) anciennes[k].couleur};
  final nouvelles = <Section>[];
  for (var i = 0; i < compList.length; i++) {
    final segs = compList[i].value..sort();
    final alims = alimParRoot[compList[i].key] ?? const <Alimentation>[];
    final railsIds = <String>{for (final s in segs) t.segments[s]!.rail}.toList()
      ..sort(compareIds);
    final alimIds = alims.map((a) => a.id).toList()..sort(compareIds);
    final ia = compVersAnc[i];
    Section sec;
    if (ia != null) {
      final a = anciennes[ia];
      sec = Section(id: a.id, nom: a.nom, couleur: a.couleur);
    } else {
      final n = (layout.compteurs['section'] ?? 0) + 1;
      layout.compteurs['section'] = n;
      var coul = 0;
      while (couleursPrises.contains(coul)) {
        coul++;
      }
      couleursPrises.add(coul);
      sec = Section(id: 'S$n', nom: 'S$n', couleur: coul);
    }
    sec.segments = segs;
    sec.rails = railsIds;
    sec.alimentations = alimIds;
    nouvelles.add(sec);
    for (final s in segs) {
      t.sectionParSegment[s] = sec.id;
    }
    for (final a in alims) {
      t.sectionParAlim[a.id] = sec.id;
    }
    if (alims.isNotEmpty) t.sectionsAlimentees.add(sec.id);
  }
  for (final x in t.segments.values) {
    final kc = cleChemin(x.rail, x.chemin);
    final section = t.sectionParSegment[x.cle];
    final bouts = t.extremites[kc];
    if (section == null || bouts == null) continue;
    void au(int conn) {
      if (conn >= 0) t.sectionsAuConnecteur.putIfAbsent(cleConn(x.rail, conn), () => {}).add(section);
    }

    if (x.index == 0) au(bouts.$1);
    if (x.index == (t.coupuresParChemin[kc]?.length ?? 0)) au(bouts.$2);
  }
  nouvelles.sort((a, b) => compareIds(a.id, b.id));
  layout.sections
    ..clear()
    ..addAll(nouvelles);

  // 5. Avertissements.
  for (final s in nouvelles) {
    final av = <String>[];
    final alims =
        layout.alimentations.where((a) => t.sectionParAlim[a.id] == s.id).toList();
    if (alims.isEmpty) av.add('non alimentée');
    final canaux = alims
        .where((a) => a.interfaceId != null && a.sortie != null)
        .map((a) => '${a.interfaceId}:${a.sortie}')
        .toSet();
    if (canaux.length > 1) {
      av.add('alimentations sur des canaux différents (${canaux.join(', ')})');
    }
    if (av.isNotEmpty) {
      t.avertissementsSection[s.id] = av;
      for (final x in av) {
        final texte = 'Section ${s.nom} : $x';
        t.avertissements.add(texte);
        t.alertes.add(Alerte(x == 'non alimentée' ? Gravite.avertissement : Gravite.erreur, GroupeAlerte.sections, texte,
            rails: [...s.rails]));
      }
    }
  }
  void signaler(Gravite g, GroupeAlerte groupe, String texte, List<String> rails) {
    t.avertissements.add(texte);
    t.alertes.add(Alerte(g, groupe, texte, rails: rails));
  }

  for (final r in layout.rails) {
    final d = def(r.defId);
    if (d.inconnu) {
      signaler(Gravite.erreur, GroupeAlerte.voie, '${r.id} : type de rail « ${r.defId} » introuvable', [r.id]);
    }
    if (d.estAiguillage && coeurEffectif(r, d) == 'metal') {
      signaler(Gravite.info, GroupeAlerte.aiguillages,
          '${r.id} : cœur métallique, l\'alimentation des branches dépend de la position (vérifier les coupures)', [r.id]);
    }
  }
  for (final j in t.jonctions) {
    final ra = railsParId[j.a.rail]!, rb = railsParId[j.b.rail]!;
    final za = altitudeConnecteur(layout, ra, j.a.conn);
    final zb = altitudeConnecteur(layout, rb, j.b.conn);
    if ((za - zb).abs() > 1.0) {
      signaler(Gravite.avertissement, GroupeAlerte.voie,
          'Jonction ${ra.id}/${rb.id} : écart d\'altitude ${(za - zb).abs().toStringAsFixed(0)} mm', [ra.id, rb.id]);
    }
    final sa = def(ra.defId).connecteur, sb = def(rb.defId).connecteur;
    if (sa != sb && sa != 'Universel' && sb != 'Universel') {
      signaler(Gravite.info, GroupeAlerte.voie,
          'Jonction ${ra.id}/${rb.id} : $sa ↔ $sb (éclisse adaptatrice ?)', [ra.id, rb.id]);
    }
  }

  // Boucles de retournement.
  final pu = _UFParite();
  final boucles = <String>{};
  for (final r in layout.rails) {
    final d = def(r.defId);
    final actifs = cheminsActifs(r, d);
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final ch = d.chemins[pi];
      if (d.selonEtat && !actifs.contains(pi)) continue;
      if (ch.vers < 0 || coupDoubleChemin.contains(cleChemin(r.id, pi))) continue;
      if (!pu.unir(cleConn(r.id, ch.de), cleConn(r.id, ch.vers), 1)) {
        boucles.add(r.id);
      }
    }
  }
  for (final j in t.jonctions) {
    if (coupJonction[j.a.cle] == 'double') continue;
    if (!pu.unir(j.a.cle, j.b.cle, 1)) boucles.add(j.a.rail);
  }
  if (boucles.isNotEmpty) {
    final l = boucles.toList()..sort(compareIds);
    signaler(Gravite.erreur, GroupeAlerte.voie,
        'Boucle de retournement (court-circuit) près de ${l.take(6).join(', ')} : isoler la boucle par des coupures doubles',
        l.take(6).toList());
  }
  return t;
}

double _r(double v) => (v * 100).round() / 100;

/// Graphe de voies exploitable par la simulation.
Map<String, dynamic> exporterGraphe(Layout l, DefResolver def, Topologie t) {
  final noeuds = <Map<String, dynamic>>[];
  final aretes = <Map<String, dynamic>>[];
  final coupJonction = <String, String>{};
  for (final c in l.coupures) {
    if (c.pos.connecteur == null) continue;
    final k = cleConn(c.pos.rail, c.pos.connecteur!);
    coupJonction[k] = c.id;
    final p = t.partenaire[k];
    if (p != null) coupJonction[p.cle] = c.id;
  }
  for (final r in l.rails) {
    final d = def(r.defId);
    final rp = r.pose;
    for (final c in d.connecteurs) {
      final w = c.pose.toWorld(rp);
      final k = cleConn(r.id, c.id);
      noeuds.add({
        'id': k,
        'rail': r.id,
        'connecteur': c.id,
        'x': _r(w.x),
        'y': _r(w.y),
        'z': _r(altitudeConnecteur(l, r, c.id)),
        'cap': _r(w.cap),
        'relie_a': t.partenaire[k]?.cle,
      });
    }
    final etat = d.etats.isEmpty ? 0 : r.etat.clamp(0, d.etats.length - 1).toInt();
    for (var pi = 0; pi < d.chemins.length; pi++) {
      final ch = d.chemins[pi];
      final len = ch.geom.length;
      final zde = altitudeConnecteur(l, r, ch.de);
      final zvers = ch.vers >= 0 ? altitudeConnecteur(l, r, ch.vers) : zde;
      final segs = <Map<String, dynamic>>[];
      for (var k = 0;; k++) {
        final s = t.segments[cleSegment(r.id, pi, k)];
        if (s == null) break;
        segs.add({
          't0': _r(s.t0),
          't1': _r(s.t1),
          'section': t.sectionParSegment[s.cle],
        });
      }
      aretes.add({
        'id': '${r.id}.p$pi',
        'rail': r.id,
        'chemin': pi,
        'de': cleConn(r.id, ch.de),
        'vers': ch.vers >= 0 ? cleConn(r.id, ch.vers) : null,
        'type': ch.geom.kind == PathKind.droit ? 'droit' : 'courbe',
        'longueur': _r(len),
        if (ch.geom.kind == PathKind.courbe) 'rayon': _r(ch.geom.rayon),
        'pente_pourcent': len > 0 ? _r((zvers - zde) / len * 100) : 0,
        'ouvrage': r.ouvrage,
        'etats_actifs': [
          for (var e = 0; e < d.etats.length; e++)
            if (d.etats[e].contains(pi)) e
        ],
        'actif': d.etats.isEmpty || d.etats[etat].contains(pi),
        'segments': segs,
      });
    }
  }
  return {
    'noeuds': noeuds,
    'aretes': aretes,
    'connexions': [
      for (final j in t.jonctions)
        {
          'a': j.a.cle,
          'b': j.b.cle,
          'coupure': coupJonction[j.a.cle] ?? coupJonction[j.b.cle],
        }
    ],
  };
}
