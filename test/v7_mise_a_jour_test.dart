// V7 : mises à jour depuis les publications GitHub.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/services/mise_a_jour.dart';
import 'package:reseaux/version.dart';

Map<String, Object> _publication(String version, {String? url, String? digest}) => {
      'tag_name': version,
      'assets': [
        {
          'name': kFichierWindows,
          'browser_download_url': url ?? 'https://github.com/$kDepot/releases/download/$version/$kFichierWindows',
          'digest': digest ?? 'sha256:${'a' * 64}',
        }
      ],
    };

MiseAJour? _lire(Object j) => lirePublication(j, actuelle: '7.0.0', fichier: kFichierWindows);

void main() {
  test('même numéro dans pubspec.yaml et version.dart', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $kVersionNumero+'));
  });

  test('seule une version plus récente est proposée', () {
    expect(_lire(_publication('v7.0.1'))?.version, '7.0.1');
    expect(_lire(_publication('v7.0.0')), isNull);
    expect(_lire(_publication('v6.9')), isNull);
    expect(_lire(_publication('V6-windows')), isNull);
  });

  test('adresse étrangère ou empreinte absente : refusé', () {
    expect(_lire(_publication('v8', url: 'https://exemple.test/x.exe')), isNull);
    expect(_lire(_publication('v8', url: 'http://github.com/$kDepot/releases/download/v8/x.exe')), isNull);
    expect(_lire(_publication('v8', digest: 'null')), isNull);
  });
}
