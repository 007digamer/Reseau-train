// Compose l'application avec des extensions, avant « flutter pub get ».
//
//   dart tool/composer.dart faller              version épinglée au catalogue
//   dart tool/composer.dart --local faller=../Reseaux-FallerCarSystem-addon
//   dart tool/composer.dart                     application de base (remise à zéro)
//   dart tool/composer.dart --matrice           combinaisons à publier (CI)
import 'dart:convert';
import 'dart:io';

const String kMarque = '# extension';

Never echec(String m) {
  stderr.writeln('composer : $m');
  exit(1);
}

Map<String, dynamic> lireJson(String chemin) => jsonDecode(File(chemin).readAsStringSync()) as Map<String, dynamic>;

/// Toutes les combinaisons d'extensions, identifiants triés (« » = base).
List<String> combinaisons(List<String> ids) {
  var res = <List<String>>[[]];
  for (final id in ids..sort()) {
    res = [...res, for (final c in res) [...c, id]];
  }
  return [for (final c in res) c.join(' ')];
}

void copier(Directory source, Directory cible) {
  if (!source.existsSync()) return;
  cible.createSync(recursive: true);
  for (final e in source.listSync(followLinks: false)) {
    final nom = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (e is Directory) copier(e, Directory('${cible.path}/$nom'));
    if (e is File) e.copySync('${cible.path}/$nom');
  }
}

void git(List<String> args, String dossier) {
  final r = Process.runSync('git', args, workingDirectory: dossier);
  if (r.exitCode != 0) echec('git ${args.join(' ')} : ${r.stderr}');
}

/// Récupère exactement le commit épinglé.
Directory telecharger(String id, Map<String, dynamic> e) {
  final depot = '${e['depot']}', commit = '${e['commit']}';
  if (!depot.startsWith('https://github.com/')) echec('$id : dépôt refusé ($depot)');
  if (!RegExp(r'^([0-9a-f]{40}|[0-9a-f]{64})$').hasMatch(commit)) echec('$id : « commit » doit être un SHA complet');
  final d = Directory('build/addons/$id');
  if (d.existsSync()) d.deleteSync(recursive: true);
  d.createSync(recursive: true);
  // Un dépôt peut être au format SHA-256 (empreintes de 64 caractères).
  git(['init', '-q', if (commit.length == 64) '--object-format=sha256'], d.path);
  git(['fetch', '-q', '--depth', '1', depot, commit], d.path);
  git(['checkout', '-q', 'FETCH_HEAD'], d.path);
  return d;
}

void main(List<String> args) {
  final catalogue = {
    for (final e in lireJson('addons/catalogue.json')['addons'] as List) '${e['id']}': e as Map<String, dynamic>
  };
  if (args.contains('--matrice')) {
    stdout.writeln(jsonEncode(combinaisons(catalogue.keys.toList())));
    return;
  }
  final locaux = <String, String>{};
  final ids = <String>{};
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--local') {
      if (i + 1 >= args.length || !args[i + 1].contains('=')) echec('usage : --local id=chemin');
      final v = args[++i];
      final n = v.indexOf('=');
      locaux[v.substring(0, n)] = v.substring(n + 1);
      ids.add(v.substring(0, n));
    } else {
      ids.addAll(args[i].split(' ').where((s) => s.isNotEmpty));
    }
  }

  // Remise à zéro.
  for (final d in ['lib/addons/installes', 'test/addons', 'assets/addons']) {
    final dir = Directory(d);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
  final pubspec = File('pubspec.yaml');
  final lignes = pubspec.readAsStringSync().split('\n').where((l) => !l.trimRight().endsWith(kMarque)).toList();

  final api = int.parse(RegExp(r'const int kApiAddons = (\d+);')
      .firstMatch(File('lib/addons/api.dart').readAsStringSync())!
      .group(1)!);
  final tries = ids.toList()..sort();
  final dependances = <String, String>{};
  final assets = <String>[];
  for (final id in tries) {
    if (!RegExp(r'^[a-z][a-z0-9_]{1,23}$').hasMatch(id)) echec('identifiant invalide : $id');
    final entree = catalogue[id];
    final local = locaux[id];
    if (local == null && entree == null) echec('extension inconnue : $id');
    final source = local != null ? Directory(local) : telecharger(id, entree!);
    final m = lireJson('${source.path}/addon.json');
    if (m['id'] != id) echec('$id : addon.json annonce « ${m['id']} »');
    if (m['api'] != api) echec('$id : écrite pour l\'interface ${m['api']}, application en $api');
    if (local == null && m['version'] != entree!['version']) {
      echec('$id : version ${m['version']} ≠ catalogue ${entree['version']}');
    }
    copier(Directory('${source.path}/lib'), Directory('lib/addons/installes/$id'));
    copier(Directory('${source.path}/test'), Directory('test/addons/$id'));
    copier(Directory('${source.path}/assets'), Directory('assets/addons/$id'));
    if (Directory('assets/addons/$id').existsSync()) {
      assets.add('assets/addons/$id/');
      for (final f in Directory('assets/addons/$id').listSync(recursive: true).whereType<Directory>()) {
        assets.add('${f.path.replaceAll('\\', '/')}/');
      }
    }
    (m['dependances'] as Map? ?? const {}).forEach((k, v) => dependances['$k'] = '$v');
  }

  // pubspec.yaml : dépendances et fichiers demandés par les extensions.
  void inserer(String apres, List<String> nouvelles) {
    final i = lignes.indexWhere((l) => l.trimRight() == apres);
    if (i < 0) echec('pubspec.yaml : « $apres » introuvable');
    lignes.insertAll(i + 1, nouvelles);
  }

  inserer('dependencies:', [
    for (final d in dependances.entries)
      if (!lignes.any((l) => l.startsWith('  ${d.key}:'))) '  ${d.key}: ${d.value} $kMarque'
  ]);
  inserer('  assets:', [for (final a in assets) '    - $a $kMarque']);
  pubspec.writeAsStringSync(lignes.join('\n'));

  File('lib/addons/installes.dart').writeAsStringSync([
    '// Extensions compilées dans cette version de l\'application.',
    '// RÉÉCRIT par « dart tool/composer.dart » : ne pas modifier à la main, et ne',
    '// valider que la version vide (application de base).',
    "import 'api.dart';",
    for (final id in tries) "import 'installes/$id/addon.dart' as $id;",
    '',
    'final List<Addon> kAddonsInstalles = [${tries.map((id) => '$id.creerAddon()').join(', ')}];',
    '',
  ].join('\n'));
  stdout.writeln('composé : ${tries.isEmpty ? 'application de base' : tries.join(', ')}');
}
