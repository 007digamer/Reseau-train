// V6.8 — Sauvegarde de toute l'application : réseaux (rails, câblage, trains),
// documents, fiches des trains, catalogue personnel, sons et réglages.
//
// Dans la destination : un « b_… » par fichier différent (nommé d'après son
// contenu : un fichier inchangé n'est envoyé qu'une fois) et un manifeste
// « m-<appareil>-<date>.json » par sauvegarde. Les clés et connexions ne
// sortent jamais de l'appareil.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'depot.dart';

/// Parties sauvegardables : identifiant -> libellé.
const Map<String, String> kParties = {
  'reseaux': 'Réseaux (rails, câblage, trains, programmes)',
  'documents': 'Documents (notices)',
  'fiches': 'Fiches des trains (tags NFC)',
  'catalogue': 'Catalogue personnel',
  'sons': 'Sons importés',
  'reglages': 'Réglages de l\'application',
};

/// Sauvegardes gardées par appareil.
const int kManifestesGardes = 15;

/// Partie à laquelle appartient un fichier (chemin relatif avec « / ») ; null :
/// jamais sauvegardé.
String? partieDe(String chemin) {
  if (chemin.endsWith('.tmp') || chemin.endsWith('.illisible') || chemin.endsWith('.bak.json')) return null;
  if (chemin == 'parametres.json') return 'reglages';
  if (chemin == 'catalogue_utilisateur.json') return 'catalogue';
  final i = chemin.indexOf('/');
  if (i < 0) return null;
  return switch (chemin.substring(0, i)) {
    'projets' => 'reseaux',
    'documents' => 'documents',
    'fiches' => 'fiches',
    'sons' => 'sons',
    _ => null,
  };
}

/// Chemin venu de l'extérieur : relatif, sans remontée.
bool cheminSur(String c) =>
    c.isNotEmpty &&
    !c.startsWith('/') &&
    !c.contains('\\') &&
    !c.contains(':') &&
    !c.split('/').any((p) => p.isEmpty || p == '.' || p == '..');

/// Empreinte FNV-1a 64 bits, en hexadécimal.
String empreinte(Uint8List o) {
  var h = 0xcbf29ce484222325;
  for (final b in o) {
    h = (h ^ b) * 0x100000001b3;
  }
  return '${(h >>> 32).toRadixString(16).padLeft(8, '0')}${(h & 0xffffffff).toRadixString(16).padLeft(8, '0')}';
}

/// Réglages sans les clés, les connexions ni ce qui est propre à l'appareil.
Map<String, dynamic> reglagesPartageables(Map<String, dynamic> p) => {
      for (final e in p.entries)
        if (!e.key.startsWith('ocr_cle') && e.key != 'liaison' && !e.key.startsWith('cloud')) e.key: e.value
    };

Map<String, dynamic> _objet(List<int> o) {
  try {
    final j = jsonDecode(utf8.decode(o));
    return j is Map ? Map<String, dynamic>.from(j) : {};
  } catch (_) {
    return {};
  }
}

/// Fichiers des parties [parties] sous [racine] : chemin relatif -> contenu.
Future<Map<String, Uint8List>> collecter(Directory racine, Set<String> parties) async {
  final res = <String, Uint8List>{};
  if (!await racine.exists()) return res;
  final base = racine.path.length + 1;
  await for (final f in racine.list(recursive: true, followLinks: false)) {
    if (f is! File) continue;
    final rel = f.path.substring(base).replaceAll('\\', '/');
    final partie = partieDe(rel);
    if (partie == null || !parties.contains(partie)) continue;
    var octets = await f.readAsBytes();
    if (rel == 'parametres.json') {
      octets = utf8.encode(jsonEncode(reglagesPartageables(_objet(octets))));
    }
    res[rel] = octets;
  }
  return res;
}

class FichierSauve {
  const FichierSauve(this.chemin, this.taille, this.empreinte);
  final String chemin;
  final int taille;
  final String empreinte;
  String get blob => 'b_${empreinte}_$taille';
  Map<String, dynamic> toJson() => {'c': chemin, 's': taille, 'h': empreinte};
}

class Manifeste {
  Manifeste(this.nom, this.date, this.appareil, this.fichiers);
  final String nom;
  final DateTime date;
  final String appareil;
  final List<FichierSauve> fichiers;

  int get reseaux => fichiers.where((f) => f.chemin.startsWith('projets/')).length;
  int get taille => fichiers.fold(0, (a, f) => a + f.taille);

  Uint8List encoder() => utf8.encode(jsonEncode({
        'format': 'reseaux-cloud',
        'date': date.toIso8601String(),
        'appareil': appareil,
        'fichiers': [for (final f in fichiers) f.toJson()],
      }));

  static Manifeste decoder(String nom, Uint8List o) {
    final j = _objet(o);
    if (j['format'] != 'reseaux-cloud') throw ErreurCloud('Sauvegarde illisible : $nom');
    return Manifeste(nom, DateTime.tryParse('${j['date']}') ?? DateTime(2000), '${j['appareil'] ?? '?'}', [
      for (final e in (j['fichiers'] as List? ?? const []))
        FichierSauve('${(e as Map)['c']}', (e['s'] as num).toInt(), '${e['h']}')
    ]);
  }
}

String _2(int n) => n.toString().padLeft(2, '0');

/// « m-<appareil>-20261229-113000.json »
String nomManifeste(String idAppareil, DateTime d) =>
    'm-$idAppareil-${d.year}${_2(d.month)}${_2(d.day)}-${_2(d.hour)}${_2(d.minute)}${_2(d.second)}.json';

final RegExp _reManifeste = RegExp(r'^m-([A-Za-z0-9]+)-(\d{8}-\d{6})\.json$');

/// Manifestes d'une destination, le plus récent d'abord.
List<String> manifestesTries(Iterable<String> noms) {
  String date(String n) => _reManifeste.firstMatch(n)!.group(2)!;
  return noms.where(_reManifeste.hasMatch).toList()..sort((a, b) => date(b).compareTo(date(a)));
}

/// Envoie les fichiers nouveaux puis le manifeste. Retourne le nombre de
/// fichiers envoyés, ou null si rien n'a changé depuis la dernière sauvegarde
/// de cet appareil (ou s'il n'y a rien à sauvegarder).
Future<int?> sauvegarderVers(DepotCloud depot, Map<String, Uint8List> fichiers,
    {required String idAppareil, required String appareil, DateTime? maintenant}) async {
  // Un appareil vierge (réglages seuls) n'écrase rien.
  if (!fichiers.keys.any((c) => c != 'parametres.json')) return null;
  final liste = [
    for (final c in fichiers.keys.toList()..sort()) FichierSauve(c, fichiers[c]!.length, empreinte(fichiers[c]!))
  ];
  final presents = await depot.lister();
  final miens = manifestesTries(presents.where((n) => n.startsWith('m-$idAppareil-')));
  if (miens.isNotEmpty) {
    final dernier = Manifeste.decoder(miens.first, await depot.lire(miens.first));
    final identique = dernier.fichiers.length == liste.length &&
        dernier.fichiers.every((f) => liste.any((x) => x.chemin == f.chemin && x.blob == f.blob)) &&
        liste.every((f) => presents.contains(f.blob));
    if (identique) return null;
  }
  var envoyes = 0;
  final la = {...presents};
  for (final f in liste) {
    if (!la.add(f.blob)) continue;
    await depot.ecrire(f.blob, fichiers[f.chemin]!);
    envoyes++;
  }
  // Le manifeste en dernier : une sauvegarde interrompue n'apparaît pas.
  final m = Manifeste(nomManifeste(idAppareil, maintenant ?? DateTime.now()), maintenant ?? DateTime.now(), appareil, liste);
  await depot.ecrire(m.nom, m.encoder());
  await _purger(depot, idAppareil);
  return envoyes;
}

/// Garde les [kManifestesGardes] dernières sauvegardes de cet appareil et
/// supprime les fichiers que plus aucune sauvegarde n'utilise.
Future<void> _purger(DepotCloud depot, String idAppareil) async {
  final presents = await depot.lister();
  final miens = manifestesTries(presents.where((n) => n.startsWith('m-$idAppareil-')));
  if (miens.length <= kManifestesGardes) return;
  final vieux = miens.sublist(kManifestesGardes);
  for (final n in vieux) {
    await depot.supprimer(n);
  }
  final utiles = <String>{};
  for (final n in manifestesTries(presents)) {
    if (vieux.contains(n)) continue;
    utiles.addAll(Manifeste.decoder(n, await depot.lire(n)).fichiers.map((f) => f.blob));
  }
  for (final n in presents) {
    if (n.startsWith('b_') && !utiles.contains(n)) await depot.supprimer(n);
  }
}

/// Toutes les sauvegardes d'une destination, la plus récente d'abord.
Future<List<Manifeste>> listerSauvegardes(DepotCloud depot, {int max = 20}) async {
  final noms = manifestesTries(await depot.lister()).take(max);
  return [for (final n in noms) Manifeste.decoder(n, await depot.lire(n))];
}

/// Contenu d'une sauvegarde, vérifié (tout est lu avant d'écrire quoi que ce soit).
Future<Map<String, Uint8List>> telecharger(DepotCloud depot, Manifeste m) async {
  final res = <String, Uint8List>{};
  for (final f in m.fichiers) {
    final o = await depot.lire(f.blob);
    if (o.length != f.taille || empreinte(o) != f.empreinte) {
      throw ErreurCloud('Fichier abîmé dans la sauvegarde : ${f.chemin}');
    }
    res[f.chemin] = o;
  }
  return res;
}

/// Écrit les fichiers restaurés sous [racine]. Rien n'est supprimé : les
/// fichiers absents de la sauvegarde restent, les documents se cumulent, les
/// clés et la liaison de l'appareil sont conservées. Retourne le nombre écrit.
Future<int> restaurerDans(Directory racine, Map<String, Uint8List> fichiers, Set<String> parties) async {
  var n = 0;
  for (final e in fichiers.entries) {
    final partie = partieDe(e.key);
    if (partie == null || !parties.contains(partie) || !cheminSur(e.key)) continue;
    final f = File('${racine.path}${Platform.pathSeparator}${e.key.replaceAll('/', Platform.pathSeparator)}');
    var octets = e.value;
    if (await f.exists()) {
      if (e.key == 'parametres.json') {
        final fusion = _objet(await f.readAsBytes())..addAll(reglagesPartageables(_objet(octets)));
        octets = utf8.encode(jsonEncode(fusion));
      } else if (e.key == 'documents/index.json') {
        octets = fusionnerDocuments(await f.readAsBytes(), octets);
      }
    }
    await f.parent.create(recursive: true);
    await f.writeAsBytes(octets, flush: true);
    n++;
  }
  return n;
}

/// Index des documents : ceux de la sauvegarde, plus ceux de l'appareil qu'elle
/// ne contient pas.
Uint8List fusionnerDocuments(Uint8List local, Uint8List sauve) {
  final a = (_objet(local)['documents'] as List?) ?? const [];
  final b = (_objet(sauve)['documents'] as List?) ?? const [];
  final ids = {for (final d in b) (d as Map)['id']};
  return utf8.encode(jsonEncode({
    'documents': [...b, for (final d in a) if (!ids.contains((d as Map)['id'])) d]
  }));
}

// ------------------------------------------------------------ fichier unique

/// Sauvegarde dans un seul fichier (à ranger où l'on veut : OneDrive, clé USB…).
Uint8List encoderFichier(Map<String, Uint8List> fichiers, {DateTime? date}) => Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode({
      'format': 'reseaux-archive',
      'date': (date ?? DateTime.now()).toIso8601String(),
      'fichiers': {for (final e in fichiers.entries) e.key: base64Encode(e.value)},
    }))));

Map<String, Uint8List> decoderFichier(Uint8List octets) {
  try {
    final j = _objet(gzip.decode(octets));
    if (j['format'] != 'reseaux-archive') throw ErreurCloud('Ce fichier n\'est pas une sauvegarde Réseaux.');
    return {for (final e in (j['fichiers'] as Map).entries) '${e.key}': base64Decode('${e.value}')};
  } on FormatException {
    throw ErreurCloud('Fichier de sauvegarde illisible.');
  }
}

// ------------------------------------------------------------ archive .zip (V7.1)
//
// Un zip ordinaire : on peut l'ouvrir sans l'application et y reprendre un
// fichier. C'est le format des dossiers synchronisés, du partage et de
// l'export ; l'ancien format « .bin » reste lu.

const String _lisezMoi = 'LISEZMOI.txt';

/// Copies gardées par appareil dans un dossier.
const int kZipGardes = 10;

String _description(Map<String, Uint8List> fichiers) {
  final b = StringBuffer('Sauvegarde de l\'application « Réseaux ».\n'
      'Pour tout remettre : Cloud > Restaurer un fichier.\n\n'
      'projets/ : réseaux (un fichier .json chacun, importable avec « Importer »)\n'
      'documents/ : notices ; fiches/ : trains ; sons/ : sons ajoutés\n\nRéseaux contenus :\n');
  for (final e in fichiers.entries) {
    if (e.key.startsWith('projets/')) b.writeln('  ${_objet(e.value)['nom'] ?? '?'}  →  ${e.key}');
  }
  return '$b';
}

Uint8List encoderZip(Map<String, Uint8List> fichiers) {
  final a = Archive();
  final notice = utf8.encode(_description(fichiers));
  a.addFile(ArchiveFile(_lisezMoi, notice.length, notice));
  for (final e in fichiers.entries) {
    a.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  final List<int>? z = ZipEncoder().encode(a);
  return Uint8List.fromList(z!);
}

/// Même chose sans figer l'écran (sons et photos peuvent peser lourd).
Future<Uint8List> encoderZipHorsFil(Map<String, Uint8List> fichiers) => Isolate.run(() => encoderZip(fichiers));

/// Contenu d'un zip, limité aux fichiers que l'application sait restaurer.
Map<String, Uint8List> decoderZip(Uint8List octets) {
  try {
    final res = <String, Uint8List>{};
    for (final f in ZipDecoder().decodeBytes(octets, verify: true).files) {
      if (!f.isFile || !cheminSur(f.name) || partieDe(f.name) == null) continue;
      res[f.name] = Uint8List.fromList(f.content as List<int>);
    }
    if (res.isEmpty) throw ErreurCloud('Ce zip ne contient rien de « Réseaux ».');
    return res;
  } on ErreurCloud {
    rethrow;
  } catch (_) {
    throw ErreurCloud('Archive illisible ou abîmée.');
  }
}

/// Zip, ou ancien fichier « .bin ».
Map<String, Uint8List> decoderSauvegarde(Uint8List o) =>
    o.length > 3 && o[0] == 0x50 && o[1] == 0x4B ? decoderZip(o) : decoderFichier(o);

String nomZip(String appareil, String id, DateTime d, String marque) =>
    'Reseaux_${appareil}_${id}_${d.year}${_2(d.month)}${_2(d.day)}-${_2(d.hour)}${_2(d.minute)}${_2(d.second)}'
    '${marque.isEmpty ? '' : '_$marque'}.zip';

final RegExp _reZip = RegExp(r'^Reseaux_([A-Za-z]+)_([A-Za-z0-9]+)_(\d{8}-\d{6})(?:_([0-9a-f]{16}))?\.zip$');

/// (appareil, date) d'après le nom ; null si ce n'est pas une de nos archives.
(String, DateTime)? lireNomZip(String nom) {
  final r = _reZip.firstMatch(nom);
  if (r == null) return null;
  final d = r.group(3)!;
  int n(int a, int b) => int.parse(d.substring(a, b));
  return (r.group(1)!, DateTime(n(0, 4), n(4, 6), n(6, 8), n(9, 11), n(11, 13), n(13, 15)));
}

/// Archives d'un dossier, la plus récente d'abord.
Future<List<File>> listerZips(Directory d) async {
  if (!await d.exists()) return [];
  final res = <File>[
    await for (final f in d.list())
      if (f is File && lireNomZip(f.uri.pathSegments.last) != null) f
  ];
  return res..sort((a, b) => lireNomZip(b.uri.pathSegments.last)!.$2.compareTo(lireNomZip(a.uri.pathSegments.last)!.$2));
}

/// Écrit une copie dans [d] si quelque chose a changé depuis la dernière de cet
/// appareil ; ne garde que les [kZipGardes] plus récentes. Faux : rien écrit.
Future<bool> sauverZip(Directory d, Map<String, Uint8List> fichiers,
    {required String idAppareil, required String appareil, DateTime? maintenant}) async {
  // Un appareil vierge (réglages seuls) n'écrase rien.
  if (!fichiers.keys.any((c) => c != 'parametres.json')) return false;
  final marque = empreinte(utf8.encode([
    for (final c in fichiers.keys.toList()..sort()) '$c:${empreinte(fichiers[c]!)}'
  ].join('\n')));
  await d.create(recursive: true);
  final miens = [
    for (final f in await listerZips(d))
      if (_reZip.firstMatch(f.uri.pathSegments.last)!.group(2) == idAppareil) f
  ];
  if (miens.isNotEmpty && _reZip.firstMatch(miens.first.uri.pathSegments.last)!.group(4) == marque) return false;
  final chemin = '${d.path}${Platform.pathSeparator}'
      '${nomZip(appareil, idAppareil, maintenant ?? DateTime.now(), marque)}';
  final tmp = File('$chemin.tmp');
  await tmp.writeAsBytes(await encoderZipHorsFil(fichiers), flush: true);
  await tmp.rename(chemin);
  for (final f in miens.skip(kZipGardes - 1)) {
    if (f.path != chemin && await f.exists()) await f.delete();
  }
  return true;
}
