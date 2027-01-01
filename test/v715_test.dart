// V7.1.5 — Prompt « rails avec une IA ».
import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/model/catalogue.dart';
import 'package:reseaux/model/prompt_rails.dart';
import 'package:reseaux/model/track_def.dart';

void main() {
  const vide = '{"rails": []}';

  test('le prompt contient l\'exemple et tous les gabarits', () {
    expect(kPromptRails, contains(kExemplePromptRails));
    for (final g in kGabarits) {
      expect(kPromptRails, contains(g));
    }
  });

  test('une réponse entourée de texte donne des rails valides', () {
    final json = extraireJson('Voici :\n```json\n$kExemplePromptRails\n```\nBonne pose !');
    final c = Catalogue.construire(json, null);
    expect(c.erreurs, isEmpty);
    expect(c.rails.length, 3);
  });

  test('sans JSON : erreur', () {
    expect(() => extraireJson('désolé'), throwsFormatException);
  });

  test('un identifiant déjà pris est signalé', () {
    final c = Catalogue.construire(kExemplePromptRails, null);
    expect(c.idsRemplaces(kExemplePromptRails), isEmpty);
    expect(c.idsRemplaces(kExemplePromptRails.replaceFirst('200', '210')),
        ['perso_marque_droit_1']);
    expect(Catalogue.construire(vide, null).idsRemplaces(kExemplePromptRails), isEmpty);
  });
}
