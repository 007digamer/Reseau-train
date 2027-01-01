// Catalogue des extensions proposées (addons/catalogue.json du dépôt).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import '../services/mise_a_jour.dart' show kDepot;
import 'api.dart';

const String kCatalogueAddons = 'addons/catalogue.json';

class EntreeAddon {
  const EntreeAddon(
      {required this.id, required this.nom, required this.description, required this.version, required this.api});
  final String id, nom, description, version;
  final int api;
}

/// Lit le catalogue ; les entrées incomplètes sont ignorées.
List<EntreeAddon> lireCatalogueAddons(String contenu) {
  final j = jsonDecode(contenu);
  if (j is! Map || j['addons'] is! List) throw const FormatException('Catalogue d\'extensions illisible');
  return [
    for (final e in j['addons'] as List)
      if (e is Map && e['id'] is String && kIdAddon.hasMatch(e['id'] as String) && e['api'] is int)
        EntreeAddon(
          id: e['id'] as String,
          nom: '${e['nom'] ?? e['id']}',
          description: '${e['description'] ?? ''}',
          version: '${e['version'] ?? ''}',
          api: e['api'] as int,
        )
  ];
}

/// Catalogue en ligne, sinon celui livré avec l'application.
Future<(List<EntreeAddon>, bool enLigne)> chargerCatalogueAddons() async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await http.getUrl(Uri.https('raw.githubusercontent.com', '/$kDepot/main/$kCatalogueAddons'));
    req.headers.set(HttpHeaders.userAgentHeader, 'Reseaux');
    final rep = await req.close().timeout(const Duration(seconds: 15));
    if (rep.statusCode == 200) {
      return (lireCatalogueAddons(await utf8.decoder.bind(rep).join().timeout(const Duration(seconds: 15))), true);
    }
  } catch (_) {
    // hors ligne : catalogue embarqué
  } finally {
    http.close(force: true);
  }
  return (lireCatalogueAddons(await rootBundle.loadString(kCatalogueAddons)), false);
}
