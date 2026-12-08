// Fiche d'un tag NFC : page de type encyclopédie, enregistrée par UID.
import 'trains.dart';

class InfoFiche {
  String libelle;
  String valeur;
  InfoFiche([this.libelle = '', this.valeur = '']);
  bool get vide => libelle.trim().isEmpty && valeur.trim().isEmpty;
}

class LienFiche {
  String titre;
  String url;
  LienFiche([this.titre = '', this.url = '']);
  bool get vide => titre.trim().isEmpty && url.trim().isEmpty;
}

/// V3.2 : section libre de la fiche (façon wiki), en plus de « Histoire ».
class SectionFiche {
  String titre;
  String texte;
  SectionFiche([this.titre = '', this.texte = '']);
  bool get vide => titre.trim().isEmpty && texte.trim().isEmpty;
}

class FicheTag {
  final String uid;
  String titre;
  String histoire;
  final List<InfoFiche> infos;

  /// Sections libres, dans l'ordre d'affichage (après « Histoire »).
  final List<SectionFiche> sections;

  /// Adresse http(s), ou « fichier:<nom> » pour une image copiée dans l'appli.
  final List<String> images;
  final List<LienFiche> liens;
  DateTime? modifie;

  FicheTag(String uid,
      {this.titre = '',
      this.histoire = '',
      List<InfoFiche>? infos,
      List<SectionFiche>? sections,
      List<String>? images,
      List<LienFiche>? liens,
      this.modifie})
      : uid = normaliserUid(uid),
        infos = infos ?? [],
        sections = sections ?? [],
        images = images ?? [],
        liens = liens ?? [];

  bool get vide =>
      titre.trim().isEmpty &&
      histoire.trim().isEmpty &&
      infos.every((e) => e.vide) &&
      sections.every((e) => e.vide) &&
      images.isEmpty &&
      liens.every((e) => e.vide);

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'titre': titre,
        'histoire': histoire,
        'infos': [
          for (final i in infos)
            if (!i.vide) {'libelle': i.libelle, 'valeur': i.valeur}
        ],
        if (sections.any((s) => !s.vide))
          'sections': [
            for (final s in sections)
              if (!s.vide) {'titre': s.titre, 'texte': s.texte}
          ],
        'images': images,
        'liens': [
          for (final l in liens)
            if (!l.vide) {'titre': l.titre, 'url': l.url}
        ],
        'modifie': modifie?.toIso8601String(),
      };

  factory FicheTag.fromJson(Map<String, dynamic> j) {
    List<Map> objets(dynamic v) => [if (v is List) ...v.whereType<Map>()];
    return FicheTag('${j['uid']}',
        titre: '${j['titre'] ?? ''}',
        histoire: '${j['histoire'] ?? ''}',
        infos: [for (final e in objets(j['infos'])) InfoFiche('${e['libelle'] ?? ''}', '${e['valeur'] ?? ''}')],
        sections: [for (final e in objets(j['sections'])) SectionFiche('${e['titre'] ?? ''}', '${e['texte'] ?? ''}')],
        images: [if (j['images'] is List) for (final e in j['images'] as List) '$e'],
        liens: [for (final e in objets(j['liens'])) LienFiche('${e['titre'] ?? ''}', '${e['url'] ?? ''}')],
        modifie: DateTime.tryParse('${j['modifie']}'));
  }
}

/// Adresse ouvrable : ajoute https:// si le schéma manque ; null si refusée.
Uri? adresseLien(String saisie) {
  var s = saisie.trim();
  if (s.isEmpty || s.contains(' ')) return null;
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:').hasMatch(s)) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null || !const {'http', 'https', 'mailto'}.contains(u.scheme)) return null;
  if (u.scheme != 'mailto' && u.host.isEmpty) return null;
  return u;
}
