// Donne le nom affiché « Réseaux » aux dossiers générés par `flutter create`
// (android/, windows/). L'identifiant fr.antoine.reseau_jouef ne change pas :
// l'appli se met à jour sur place. Lancer après flutter create :
//   dart run tool/nommer_app.dart
import 'dart:io';

const nom = 'Réseaux';

void remplacer(String chemin, Pattern motif, String remplacement) {
  final f = File(chemin);
  if (!f.existsSync()) {
    stdout.writeln('absent : $chemin');
    return;
  }
  final avant = f.readAsStringSync();
  final apres = avant.replaceAll(motif, remplacement);
  if (apres != avant) {
    f.writeAsStringSync(apres);
    stdout.writeln('nommé : $chemin');
  } else {
    stdout.writeln('inchangé : $chemin');
  }
}

void main() {
  // Android : libellé sous l'icône.
  remplacer('android/app/src/main/AndroidManifest.xml',
      RegExp(r'android:label="[^"]*"'), 'android:label="$nom"');
  // Windows : titre de la fenêtre (échappement é pour le source C++).
  remplacer('windows/runner/main.cpp', RegExp(r'L"reseau_jouef"'), r'L"Réseaux"');
  // Windows : description du fichier .exe.
  remplacer('windows/runner/Runner.rc', RegExp(r'"FileDescription", "[^"]*"'),
      r'"FileDescription", "R\351seaux"');
  remplacer('windows/runner/Runner.rc', RegExp(r'"ProductName", "[^"]*"'),
      r'"ProductName", "R\351seaux"');
}
