// V5.2 : sons de la tablette ou du PC. Klaxons et carillon synthétisés (aucun
// fichier à fournir), annonces lues par la voix de l'appareil en français, et
// fichiers audio importés par l'utilisateur.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../model/horaires.dart';
import 'storage.dart';

/// Demande de son, indépendante des bibliothèques (testable).
class Son {
  final String? texte; // annonce lue
  final String? fichier; // fichier importé (nom dans le dossier « sons »)
  final String? synthese; // klaxon intégré ou « carillon »
  final double hauteur, duree;
  const Son.annonce(String t)
      : texte = t,
        fichier = null,
        synthese = null,
        hauteur = 1,
        duree = 1;
  const Son.fichier(String f)
      : texte = null,
        fichier = f,
        synthese = null,
        hauteur = 1,
        duree = 1;
  const Son.synthese(String s, {this.hauteur = 1, this.duree = 1})
      : texte = null,
        fichier = null,
        synthese = s;
}

abstract class Sonneur {
  /// Ajoute les sons à la file (joués l'un après l'autre).
  void jouer(List<Son> sons, ReglagesSons r);
  void taire();
  void dispose() {}
}

/// Fichier WAV (mono, 16 bits) d'un klaxon ou du carillon.
Uint8List synthetiser(String type, {double hauteur = 1, double duree = 1}) {
  const hz = 22050;
  // (fréquences simultanées, début, durée) en secondes.
  final notes = switch (type) {
    'carillon' => [
        ([659.0], 0.0, 0.35),
        ([523.0], 0.35, 0.6)
      ],
    'electrique' => [
        ([740.0, 932.0], 0.0, 0.8)
      ],
    'vapeur' => [
        ([523.0, 622.0, 784.0], 0.0, 1.3)
      ],
    'bip' => [
        ([880.0], 0.0, 0.18),
        ([880.0], 0.3, 0.18)
      ],
    _ => [
        ([311.0, 370.0], 0.0, 1.1)
      ],
  };
  final k = duree.clamp(0.3, 3.0).toDouble();
  final total = notes.map((n) => n.$2 + n.$3).reduce(math.max) * k;
  final n = (total * hz).round();
  final ech = Float64List(n);
  final rnd = math.Random(1);
  for (final (freqs, debut, long) in notes) {
    final a = (debut * k * hz).round(), b = math.min(n, ((debut + long) * k * hz).round());
    for (var i = a; i < b; i++) {
      final t = (i - a) / hz;
      final env = math.min(1.0, math.min(t / 0.03, (b - i) / hz / 0.08));
      var v = 0.0;
      for (final f in freqs) {
        final w = 2 * math.pi * f * hauteur * t;
        v += type == 'carillon'
            ? math.sin(w) * math.exp(-3 * t)
            : math.sin(w) + 0.35 * math.sin(2 * w) + 0.18 * math.sin(3 * w);
      }
      v /= freqs.length * 1.5;
      if (type == 'vapeur') v += (rnd.nextDouble() - 0.5) * 0.12;
      ech[i] += v * env * 0.8;
    }
  }
  final o = ByteData(44 + n * 2);
  void txt(int p, String s) {
    for (var i = 0; i < s.length; i++) {
      o.setUint8(p + i, s.codeUnitAt(i));
    }
  }

  txt(0, 'RIFF');
  o.setUint32(4, 36 + n * 2, Endian.little);
  txt(8, 'WAVEfmt ');
  o.setUint32(16, 16, Endian.little);
  o.setUint16(20, 1, Endian.little);
  o.setUint16(22, 1, Endian.little);
  o.setUint32(24, hz, Endian.little);
  o.setUint32(28, hz * 2, Endian.little);
  o.setUint16(32, 2, Endian.little);
  o.setUint16(34, 16, Endian.little);
  txt(36, 'data');
  o.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    o.setInt16(44 + i * 2, (ech[i].clamp(-1.0, 1.0) * 32000).round(), Endian.little);
  }
  return o.buffer.asUint8List();
}

/// Choisit un fichier audio et le copie dans l'application ; son nom, ou null.
Future<String?> importerSon() async {
  final r = await FilePicker.platform.pickFiles(type: FileType.audio);
  final chemin = r?.files.single.path;
  if (chemin == null) return null;
  final nom = r!.files.single.name;
  final d = await Storage.dossier('sons');
  await File(chemin).copy('${d.path}${Platform.pathSeparator}$nom');
  return nom;
}

class SonneurAppareil implements Sonneur {
  AudioPlayer? _lecteur;
  FlutterTts? _voix;
  final List<(Son, ReglagesSons)> _file = [];
  bool _enCours = false;

  /// Dernier problème rencontré (affiché dans les réglages des sons).
  static final ValueNotifier<String?> erreur = ValueNotifier(null);

  @override
  void jouer(List<Son> sons, ReglagesSons r) {
    if (!r.actif) return;
    // File bornée : des annonces en retard n'ont plus d'intérêt.
    if (_file.length > 12) return;
    _file.addAll([for (final s in sons) (s, r)]);
    unawaited(_vider());
  }

  Future<void> _vider() async {
    if (_enCours) return;
    _enCours = true;
    while (_file.isNotEmpty) {
      final (s, r) = _file.removeAt(0);
      try {
        await _jouerUn(s, r);
      } catch (e) {
        erreur.value = 'Son impossible : $e';
      }
    }
    _enCours = false;
  }

  Future<void> _jouerUn(Son s, ReglagesSons r) async {
    if (s.texte != null) {
      var v = _voix;
      if (v == null) {
        v = _voix = FlutterTts();
        await v.awaitSpeakCompletion(true);
        await v.setLanguage('fr-FR');
      }
      await v.setVolume(r.volume);
      await v.setSpeechRate(r.debit);
      await v.setPitch(r.ton);
      await v.speak(s.texte!).timeout(const Duration(seconds: 30), onTimeout: () {});
      return;
    }
    final d = await Storage.dossier('sons');
    final String chemin;
    if (s.fichier != null) {
      chemin = '${d.path}${Platform.pathSeparator}${s.fichier}';
      if (!await File(chemin).exists()) {
        erreur.value = 'Fichier audio absent : ${s.fichier}';
        return;
      }
    } else {
      chemin =
          '${d.path}${Platform.pathSeparator}_${s.synthese}_${(s.hauteur * 100).round()}_${(s.duree * 100).round()}.wav';
      final f = File(chemin);
      if (!await f.exists()) await f.writeAsBytes(synthetiser(s.synthese!, hauteur: s.hauteur, duree: s.duree));
    }
    final l = _lecteur ??= AudioPlayer();
    final fin = l.onPlayerComplete.first;
    await l.play(DeviceFileSource(chemin), volume: r.volume);
    await fin.timeout(const Duration(seconds: 30), onTimeout: () {});
  }

  @override
  void taire() {
    _file.clear();
    _lecteur?.stop().catchError((_) {});
    _voix?.stop().catchError((_) => null);
  }

  @override
  void dispose() {
    taire();
    _lecteur?.dispose().catchError((_) {});
  }
}
