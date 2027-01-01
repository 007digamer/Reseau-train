// V6.8 — Sauvegarde cloud : configuration (gardée sur l'appareil, dans
// cloud.json, jamais envoyée) et envoi vers toutes les destinations actives.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../theme/theme.dart';
import '../documents.dart';
import '../reglages.dart';
import '../sauvegardes.dart';
import '../secrets.dart';
import '../storage.dart';
import 'comptes.dart';
import 'depot.dart';
import 'sauvegarde_totale.dart';

/// Intervalle minimal entre deux sauvegardes automatiques.
const Duration kIntervalleAuto = Duration(minutes: 5);

class ConfigCloud {
  ConfigCloud({
    required this.idAppareil,
    Set<String>? parties,
    this.auto = true,
    List<String>? dossiers,
    this.dernierEnvoi,
    Compte? google,
    Compte? microsoft,
  })  : parties = parties ?? kParties.keys.toSet(),
        dossiers = dossiers ?? [],
        google = google ?? Compte(Service.google),
        microsoft = microsoft ?? Compte(Service.microsoft);

  final String idAppareil;
  Set<String> parties;
  bool auto;

  /// V7.1 : dossiers synchronisés qui reçoivent une copie (PC).
  final List<String> dossiers;

  /// Dernier envoi à la main vers Drive / OneDrive (tablette).
  DateTime? dernierEnvoi;
  final Compte google, microsoft;

  bool get aUneDestination => dossiers.isNotEmpty || google.connecte || microsoft.connecte;

  Map<String, dynamic> toJson() => {
        'appareil': idAppareil,
        'parties': parties.toList(),
        'auto': auto,
        'dossiers': dossiers,
        if (dernierEnvoi != null) 'dernier_envoi': dernierEnvoi!.toIso8601String(),
        'google': google.toJson(),
        'microsoft': microsoft.toJson(),
      };

  factory ConfigCloud.fromJson(Map<String, dynamic> j) {
    final id = '${j['appareil'] ?? ''}';
    return ConfigCloud(
      idAppareil: id.isEmpty ? List.generate(8, (_) => math.Random.secure().nextInt(16).toRadixString(16)).join() : id,
      parties: j['parties'] is List ? {for (final e in j['parties'] as List) '$e'} : null,
      auto: j['auto'] != false,
      dossiers: [
        if (j['dossiers'] is List)
          for (final d in j['dossiers'] as List) '$d'
        // V7.0 : un seul dossier.
        else if (j['dossier_actif'] == true && '${j['dossier'] ?? ''}'.isNotEmpty)
          '${j['dossier']}'
      ],
      dernierEnvoi: DateTime.tryParse('${j['dernier_envoi']}'),
      google: Compte.fromJson(Service.google, j['google']),
      microsoft: Compte.fromJson(Service.microsoft, j['microsoft']),
    );
  }
}

String nomAppareil() => Platform.isAndroid ? 'Tablette' : (Platform.isWindows ? 'PC' : Platform.operatingSystem);

class Cloud extends ChangeNotifier {
  static final Cloud instance = Cloud();

  ConfigCloud? _config;
  bool occupe = false;
  String etat = '';
  DateTime? _dernierAuto;

  Future<File> _fichier() => Secrets.fichier('cloud.json');

  Future<ConfigCloud> config() async {
    if (_config != null) return _config!;
    var j = <String, dynamic>{};
    try {
      final f = await _fichier();
      if (await f.exists()) j = Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      // configuration illisible : à refaire
    }
    final c = _config = ConfigCloud.fromJson(j);
    if (j['appareil'] == null) await enregistrer();
    return c;
  }

  Future<void> enregistrer() async {
    final c = _config;
    if (c == null) return;
    await (await _fichier()).writeAsString(jsonEncode(c.toJson()), flush: true);
    notifyListeners();
  }

  /// Comptes connectés (les dossiers reçoivent des zips, voir [sauvegarder]).
  List<DepotCloud> depots(ConfigCloud c) => [
        if (c.google.connecte) DepotDrive(c.google, surJeton: enregistrer),
        if (c.microsoft.connecte) DepotOneDrive(c.microsoft, surJeton: enregistrer),
      ];

  void _dire(String t) {
    etat = t;
    notifyListeners();
  }

  /// Sauvegarde vers chaque destination ; retourne le compte rendu.
  Future<String> sauvegarder() async {
    if (occupe) return 'Sauvegarde déjà en cours.';
    final c = await config();
    final liste = depots(c);
    if (!c.aUneDestination) return 'Aucune destination configurée.';
    occupe = true;
    _dire('Sauvegarde en cours…');
    final res = <String>[];
    try {
      final fichiers = await collecter(await Storage.racine(), c.parties);
      for (final d in c.dossiers) {
        try {
          final ecrit = await sauverZip(Directory(d), fichiers, idAppareil: c.idAppareil, appareil: nomAppareil());
          res.add('$d : ${ecrit ? 'copie enregistrée' : 'déjà à jour'}');
        } catch (e) {
          res.add('$d : échec. $e');
        }
      }
      for (final d in liste) {
        try {
          final n = await sauvegarderVers(d, fichiers, idAppareil: c.idAppareil, appareil: nomAppareil());
          res.add('${d.nom} : ${n == null ? 'déjà à jour' : 'sauvegardé ($n fichier(s) envoyé(s))'}');
        } catch (e) {
          res.add('${d.nom} : échec. $e');
        }
      }
    } catch (e) {
      res.add('Échec : $e');
    } finally {
      occupe = false;
    }
    final h = DateTime.now();
    _dire('${h.hour}h${h.minute.toString().padLeft(2, '0')} — ${res.join(' · ')}');
    return res.join('\n');
  }

  /// Écrit une sauvegarde téléchargée sur l'appareil, après une copie de
  /// sécurité locale des réseaux remplacés. Retourne le nombre de fichiers.
  Future<int> restaurer(Map<String, Uint8List> fichiers, Set<String> parties) async {
    if (parties.contains('reseaux')) {
      for (final e in fichiers.entries) {
        if (!e.key.startsWith('projets/') || !e.key.endsWith('.json')) continue;
        final id = e.key.substring(8, e.key.length - 5);
        final actuel = cheminSur(e.key) ? await Storage.lireProjet(id) : null;
        if (actuel != null) await Sauvegardes.sauvegarder(id, actuel, motif: 'avant-restauration');
      }
    }
    final n = await restaurerDans(await Storage.racine(), fichiers, parties);
    if (parties.contains('documents')) await DepotDocuments.instance.recharger();
    if (parties.contains('reglages')) {
      await chargerModeTheme();
      await chargerReglages();
    }
    return n;
  }

  /// Sauvegarde automatique, silencieuse : une panne ne gêne jamais le travail.
  Future<void> auto() async {
    try {
      final maintenant = DateTime.now();
      if (_dernierAuto != null && maintenant.difference(_dernierAuto!) < kIntervalleAuto) return;
      final c = await config();
      if (!c.auto || !c.aUneDestination) return;
      _dernierAuto = maintenant;
      await sauvegarder();
    } catch (_) {
      // hors ligne, dossier absent… : on réessaiera
    }
  }
}
