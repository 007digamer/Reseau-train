// V7.1 — « Mes données » : où tout est rangé, comment le récupérer, et ce qui
// quitte l'appareil.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/cloud/cloud.dart';
import '../services/cloud/sauvegarde_totale.dart';
import '../services/donnees.dart';
import '../services/storage.dart';
import '../theme/theme.dart';

/// Ce qui sort de l'appareil : (quand, quoi).
const List<(String, String)> _sorties = [
  ('Au démarrage', 'une question à GitHub : « quelle est la dernière version ? » (désactivable ci-dessous).'),
  ('« Relire en ligne (IA) »', 'la page choisie part chez Google ou Anthropic, avec ta clé, sans sa position GPS. '
      'Avec la clé gratuite, Google peut s\'en servir pour améliorer ses produits.'),
  ('Sauvegarde cloud', 'les éléments cochés vont dans ton Drive ou OneDrive. Jamais les clés.'),
  ('Synchroniser et ESP32', 'sur ton Wi-Fi seulement, sans chiffrement.'),
  ('Image d\'une fiche par adresse web', 'le site de l\'image voit ton adresse IP.'),
  ('Lecture hors ligne (Android)', 'l\'image reste sur la tablette ; la bibliothèque de Google (ML Kit) '
      'envoie des statistiques d\'utilisation.'),
];

class DonneesScreen extends StatefulWidget {
  const DonneesScreen({super.key});
  @override
  State<DonneesScreen> createState() => _DonneesScreenState();
}

class _DonneesScreenState extends State<DonneesScreen> {
  List<Emplacement>? _lieux;
  ConfigCloud? _cloud;
  String? _racine;
  bool _verif = true, _travail = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      final lieux = await inventaire();
      final racine = (await Storage.racine()).path;
      final cloud = await Cloud.instance.config();
      final verif = (await Storage.lireParametres())['verif_maj'] != false;
      if (mounted) {
        setState(() {
          _lieux = lieux;
          _racine = racine;
          _cloud = cloud;
          _verif = verif;
        });
      }
    } catch (e) {
      _msg('$e');
    }
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _copier(String chemin) async {
    await Clipboard.setData(ClipboardData(text: chemin));
    _msg('Chemin copié.');
  }

  /// Windows : ouvre le dossier dans l'Explorateur (fichier : le sélectionne).
  Future<void> _ouvrir(String chemin) async {
    try {
      await Process.start(
          'explorer', [if (await FileSystemEntity.isFile(chemin)) '/select,$chemin' else chemin]);
    } catch (e) {
      _msg('Impossible d\'ouvrir : $e');
    }
  }

  Future<void> _exporter({required bool partager}) async {
    if (_travail) return;
    setState(() => _travail = true);
    try {
      final octets = await encoderZipHorsFil(await collecter(await Storage.racine(), kParties.keys.toSet()));
      final nom = nomZip(nomAppareil(), _cloud?.idAppareil ?? 'export', DateTime.now(), '');
      if (partager) {
        final f = File('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$nom');
        await f.writeAsBytes(octets, flush: true);
        await Share.shareXFiles([XFile(f.path, mimeType: 'application/zip')], subject: nom);
      } else {
        final chemin =
            await FilePicker.platform.saveFile(dialogTitle: 'Tout exporter', fileName: nom, bytes: octets);
        if (chemin != null) {
          if (!Platform.isAndroid) await File(chemin).writeAsBytes(octets, flush: true);
          _msg('Exporté : $chemin');
        }
      }
    } catch (e) {
      _msg('Export impossible : $e');
    }
    if (mounted) setState(() => _travail = false);
  }

  Widget _titre(String t) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(t, style: Theme.of(context).textTheme.titleMedium));

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final lieux = _lieux;
    final tablette = Platform.isAndroid;
    final c = _cloud;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes données')),
      body: lieux == null
          ? const Padding(padding: EdgeInsets.all(20), child: LinearProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  Text(tablette
                      ? 'Tout est dans l\'espace privé de l\'application : aucun gestionnaire de fichiers ne le montre, '
                          'et désinstaller l\'application l\'efface. Pour récupérer tes données, exporte-les.'
                      : 'Tout est sur ce PC, dans les dossiers ci-dessous. Désinstaller l\'application ne les efface pas.'),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                        key: const ValueKey('donnees-exporter'),
                        onPressed: _travail ? null : () => _exporter(partager: false),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Tout exporter (.zip)…')),
                    OutlinedButton(
                        onPressed: _travail ? null : () => _exporter(partager: true), child: const Text('Partager…')),
                    if (!tablette && _racine != null)
                      OutlinedButton(onPressed: () => _ouvrir(_racine!), child: const Text('Ouvrir le dossier')),
                  ]),
                  if (_travail) const LinearProgressIndicator(),
                  _titre('Sur cet appareil'),
                  for (final l in lieux)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${l.titre} · ${l.resume}'),
                      subtitle: Text('${l.detail}\n${l.chemin}', style: TextStyle(fontSize: 12, color: p.texteDoux)),
                      trailing: Wrap(children: [
                        IconButton(
                            tooltip: 'Copier le chemin',
                            onPressed: () => _copier(l.chemin),
                            icon: const Icon(Icons.copy, size: 18)),
                        if (!tablette && l.fichiers > 0)
                          IconButton(
                              tooltip: 'Afficher dans l\'Explorateur',
                              onPressed: () => _ouvrir(l.chemin),
                              icon: const Icon(Icons.folder_open, size: 18)),
                      ]),
                    ),
                  _titre('Copies ailleurs'),
                  if (c != null) ...[
                    for (final d in c.dossiers) Text('Dossier : $d (fichiers Reseaux_….zip)'),
                    if (c.google.connecte) const Text('Google Drive : dossier « Reseaux-sauvegarde »'),
                    if (c.microsoft.connecte) const Text('OneDrive : dossier « Applications » > nom de ton inscription'),
                    if (c.dernierEnvoi != null)
                      Text('Dernier envoi manuel : ${c.dernierEnvoi!.toLocal().toString().substring(0, 16)}'),
                    if (!c.aUneDestination && c.dernierEnvoi == null)
                      const Text('Aucune : configure le bouton « Cloud » de l\'accueil.'),
                  ],
                  _titre('Ce qui quitte l\'appareil'),
                  for (final (quand, quoi) in _sorties)
                    Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('$quand : $quoi')),
                  SwitchListTile(
                    key: const ValueKey('donnees-verif-maj'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Chercher les mises à jour au démarrage'),
                    value: _verif,
                    onChanged: (v) async {
                      setState(() => _verif = v);
                      final params = await Storage.lireParametres();
                      params['verif_maj'] = v;
                      await Storage.sauverParametres(params);
                    },
                  ),
                ]),
              ),
            ),
    );
  }
}
