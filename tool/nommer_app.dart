// Donne le nom affiché « Réseaux » aux dossiers générés par `flutter create`
// (android/, windows/). Identifiant : fr.antoine.reseaux (depuis la V3, distinct
// des anciennes installations). Lancer après flutter create :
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
  // Android : accès réseau (liaison Wi-Fi avec l'ESP32).
  final manifeste = File('android/app/src/main/AndroidManifest.xml');
  if (manifeste.existsSync() && !manifeste.readAsStringSync().contains('android.permission.INTERNET')) {
    remplacer(manifeste.path, RegExp(r'<application'),
        '<uses-permission android:name="android.permission.INTERNET"/>\n    <application');
  }
  // Android : autorise aussi le HTTP en clair (images par adresse http://,
  // liaison locale avec l'ESP32) ; sans cela Android 9+ refuse ces connexions.
  if (manifeste.existsSync() && !manifeste.readAsStringSync().contains('usesCleartextTraffic')) {
    remplacer(manifeste.path, RegExp(r'<application'), '<application android:usesCleartextTraffic="true"');
  }
  // Android 11+ : visibilité du moteur de synthèse vocale (annonces).
  if (manifeste.existsSync() && !manifeste.readAsStringSync().contains('TTS_SERVICE')) {
    remplacer(manifeste.path, RegExp(r'<application'),
        '<queries><intent><action android:name="android.intent.action.TTS_SERVICE"/></intent></queries>\n    <application');
  }
  // V7.1 : la sauvegarde automatique d'Android n'emporte ni les clés d'API ni
  // les connexions aux comptes (dossier privé « files »).
  if (manifeste.existsSync() && !manifeste.readAsStringSync().contains('fullBackupContent')) {
    const exclusions = '<exclude domain="file" path="secrets.json"/><exclude domain="file" path="cloud.json"/>';
    Directory('android/app/src/main/res/xml').createSync(recursive: true);
    File('android/app/src/main/res/xml/regles_sauvegarde.xml')
        .writeAsStringSync('<?xml version="1.0" encoding="utf-8"?>\n<full-backup-content>$exclusions</full-backup-content>\n');
    File('android/app/src/main/res/xml/regles_extraction.xml').writeAsStringSync(
        '<?xml version="1.0" encoding="utf-8"?>\n<data-extraction-rules>'
        '<cloud-backup>$exclusions</cloud-backup><device-transfer>$exclusions</device-transfer>'
        '</data-extraction-rules>\n');
    remplacer(
        manifeste.path,
        RegExp(r'<application'),
        '<application android:fullBackupContent="@xml/regles_sauvegarde" '
        'android:dataExtractionRules="@xml/regles_extraction"');
  }
  // V6.7 : ML Kit (lecture de texte) ne livre que l'écriture latine ; sans ces
  // règles, la réduction du code s'arrête sur les autres classes absentes.
  final regles = File('android/app/proguard-rules.pro');
  if (regles.parent.existsSync()) {
    final avant = regles.existsSync() ? regles.readAsStringSync() : '';
    if (!avant.contains('com.google.mlkit.vision.text')) {
      regles.writeAsStringSync('$avant\n${[
        for (final e in ['chinese', 'devanagari', 'japanese', 'korean'])
          '-dontwarn com.google.mlkit.vision.text.$e.**'
      ].join('\n')}\n');
    }
  }
  // Windows : titre de la fenêtre (échappement é pour le source C++).
  remplacer('windows/runner/main.cpp', RegExp(r'L"reseaux"'), r'L"Réseaux"');
  // Windows : description du fichier .exe.
  remplacer('windows/runner/Runner.rc', RegExp(r'"FileDescription", "[^"]*"'),
      r'"FileDescription", "R\351seaux"');
  remplacer('windows/runner/Runner.rc', RegExp(r'"ProductName", "[^"]*"'),
      r'"ProductName", "R\351seaux"');
}
