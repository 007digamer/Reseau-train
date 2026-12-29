// V6.7 — Documents (notices) : pages photographiées et leur texte, avec la
// recherche. Sans interface : testable.

class PageDocument {
  PageDocument(this.fichier, [this.texte = '']);
  final String fichier; // nom du fichier image dans le dossier des documents
  String texte;

  Map<String, dynamic> toJson() => {'fichier': fichier, 'texte': texte};
  factory PageDocument.fromJson(Map<String, dynamic> j) =>
      PageDocument('${j['fichier']}', '${j['texte'] ?? ''}');
}

class DocumentNotice {
  DocumentNotice(this.id, this.titre, {List<PageDocument>? pages}) : pages = pages ?? [];
  final String id;
  String titre;
  final List<PageDocument> pages;

  Map<String, dynamic> toJson() => {'id': id, 'titre': titre, 'pages': [for (final p in pages) p.toJson()]};
  factory DocumentNotice.fromJson(Map<String, dynamic> j) => DocumentNotice('${j['id']}', '${j['titre'] ?? ''}',
      pages: [
        for (final e in (j['pages'] as List? ?? const [])) PageDocument.fromJson(Map<String, dynamic>.from(e as Map))
      ]);
}

const Map<String, String> _sansAccent = {
  'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o', 'ö': 'o', 'ó': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u', 'ñ': 'n',
};

/// Minuscules sans accents, caractère pour caractère.
String simplifierTexte(String s) => String.fromCharCodes([
      for (final u in s.codeUnits)
        () {
          final bas = String.fromCharCode(u).toLowerCase();
          final c = _sansAccent[bas] ?? bas;
          return c.length == 1 ? c.codeUnitAt(0) : u;
        }()
    ]);

class Trouvaille {
  const Trouvaille(this.document, this.page, this.extrait);
  final DocumentNotice document;
  final int page; // -1 : trouvé dans le titre seulement
  final String extrait;
}

/// Documents contenant tous les mots de [requete] (titre ou pages).
List<Trouvaille> chercher(List<DocumentNotice> docs, String requete) {
  final mots = simplifierTexte(requete).split(RegExp(r'\s+')).where((m) => m.isNotEmpty).toList();
  if (mots.isEmpty) return [for (final d in docs) Trouvaille(d, -1, '')];
  final res = <Trouvaille>[];
  for (final d in docs) {
    final tout = simplifierTexte('${d.titre} ${d.pages.map((p) => p.texte).join(' ')}');
    if (!mots.every(tout.contains)) continue;
    // La page qui contient le plus de mots cherchés.
    var page = -1, score = 0;
    for (var i = 0; i < d.pages.length; i++) {
      final t = simplifierTexte(d.pages[i].texte);
      final n = mots.where(t.contains).length;
      if (n > score) {
        score = n;
        page = i;
      }
    }
    var extrait = '';
    if (page >= 0) {
      final texte = d.pages[page].texte;
      final simple = simplifierTexte(texte);
      final i = simple.indexOf(mots.firstWhere(simple.contains));
      final de = i > 40 ? i - 40 : 0;
      final a = i + 80 < texte.length ? i + 80 : texte.length;
      extrait = '${de > 0 ? '…' : ''}${texte.substring(de, a).replaceAll(RegExp(r'\s+'), ' ')}${a < texte.length ? '…' : ''}';
    }
    res.add(Trouvaille(d, page, extrait));
  }
  return res;
}
