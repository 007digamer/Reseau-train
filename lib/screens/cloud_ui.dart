// V6.8 — Écran « Sauvegarde cloud » : ce qui est sauvegardé, où, restauration.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/cloud/cloud.dart';
import '../services/cloud/comptes.dart';
import '../services/cloud/depot.dart';
import '../services/cloud/sauvegarde_totale.dart';
import '../services/storage.dart';

const Map<Service, List<String>> _etapes = {
  Service.google: [
    '1. Sur console.cloud.google.com, crée un projet (gratuit, sans carte bancaire).',
    '2. « API et services » → Bibliothèque → active « Google Drive API ».',
    '3. « Google Auth Platform » : nom de l\'appli, audience « Externe », puis « Publier l\'application » '
        '(en mode « Test » la connexion est perdue au bout de 7 jours).',
    '4. « Clients » → Créer → type « TV et appareils à saisie limitée ». Copie l\'ID client et le code secret ci-dessous.',
  ],
  Service.microsoft: [
    '1. Sur entra.microsoft.com → « Inscriptions d\'applications » → « Nouvelle inscription » : nom « Reseaux », '
        'types de comptes incluant les comptes Microsoft personnels.',
    '   Si Microsoft demande un annuaire, il faut créer un compte Azure gratuit : une carte est demandée, non débitée.',
    '2. « Authentification » → « Autoriser les flux de clients publics » : Oui.',
    '3. Copie l\'« ID d\'application (client) » ci-dessous.',
  ],
};

class CloudScreen extends StatefulWidget {
  const CloudScreen({super.key, this.surRestauration});
  final Future<void> Function()? surRestauration;
  @override
  State<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends State<CloudScreen> {
  final cloud = Cloud.instance;
  ConfigCloud? c;
  bool _travail = false;

  @override
  void initState() {
    super.initState();
    cloud.addListener(_maj);
    cloud.config().then((v) {
      if (mounted) setState(() => c = v);
    }).catchError((Object e) => _msg('Configuration : $e'));
  }

  @override
  void dispose() {
    cloud.removeListener(_maj);
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(() {});
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _changer(void Function() f) async {
    setState(f);
    await cloud.enregistrer();
  }

  /// Exécute une opération longue en affichant les erreurs.
  Future<void> _faire(Future<void> Function() f) async {
    if (_travail) return;
    setState(() => _travail = true);
    try {
      await f();
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => _travail = false);
    }
  }

  // ---------------------------------------------------------- comptes

  Future<void> _connecter(Compte compte) async {
    final ids = await showDialog<bool>(context: context, builder: (_) => _DialogueIdentifiants(compte));
    if (ids != true) return;
    await cloud.enregistrer();
    await _faire(() async {
      final code = await demanderCode(compte);
      if (!mounted) return;
      var annule = false, ouvert = true;
      showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
                title: const Text('Autoriser l\'application'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Ouvre ${code.adresse} (sur n\'importe quel appareil) et saisis ce code :'),
                  const SizedBox(height: 12),
                  SelectableText(code.code, style: Theme.of(ctx).textTheme.headlineMedium),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Clipboard.setData(ClipboardData(text: code.code)),
                      child: const Text('Copier le code')),
                  TextButton(
                      onPressed: () => launchUrl(Uri.parse(code.adresse), mode: LaunchMode.externalApplication),
                      child: const Text('Ouvrir la page')),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
                ],
              )).then((_) {
        annule = true;
        ouvert = false;
      });
      try {
        await attendreValidation(compte, code, annule: () => annule);
      } finally {
        if (ouvert && mounted) Navigator.of(context).pop();
      }
      if (compte.connecte) {
        await cloud.enregistrer();
        _msg('Compte connecté.');
      }
    });
  }

  // ---------------------------------------------------------- restauration

  Future<void> _restaurerDepuis(DepotCloud depot) => _faire(() async {
        final liste = await listerSauvegardes(depot);
        if (!mounted) return;
        if (liste.isEmpty) return _msg('${depot.nom} : aucune sauvegarde.');
        final m = await showDialog<Manifeste>(
            context: context,
            builder: (ctx) => SimpleDialog(title: Text('Sauvegardes — ${depot.nom}'), children: [
                  for (final m in liste)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, m),
                      child: Text('${_date(m.date)} · ${m.appareil} · ${m.reseaux} réseau(x) · '
                          '${(m.taille / 1e6).toStringAsFixed(1)} Mo'),
                    )
                ]));
        if (m == null) return;
        if (!await _confirmer()) return;
        await _appliquer(await telecharger(depot, m));
      });

  Future<bool> _confirmer() async {
    if (!mounted) return false;
    return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('Restaurer ?'),
                  content: const Text('Les éléments cochés sont remplacés par ceux de la sauvegarde. Rien n\'est supprimé, '
                      'et une copie des réseaux remplacés est gardée dans « Sauvegardes ».'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurer')),
                  ],
                )) ??
        false;
  }

  Future<void> _appliquer(Map<String, Uint8List> fichiers) async {
    final n = await cloud.restaurer(fichiers, c!.parties);
    await widget.surRestauration?.call();
    _msg('$n fichier(s) restauré(s). Redémarre l\'application pour tout recharger.');
  }

  // ---------------------------------------------------------- fichier unique

  Future<Uint8List> _archive() async => encoderFichier(await collecter(await Storage.racine(), c!.parties));

  String get _nomArchive {
    final d = DateTime.now();
    return 'reseaux-sauvegarde-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.bin';
  }

  Future<void> _enregistrerFichier() => _faire(() async {
        final octets = await _archive();
        final chemin = await FilePicker.platform
            .saveFile(dialogTitle: 'Enregistrer la sauvegarde', fileName: _nomArchive, bytes: octets);
        if (chemin == null) return;
        if (!Platform.isAndroid) await File(chemin).writeAsBytes(octets, flush: true);
        _msg('Sauvegarde enregistrée.');
      });

  Future<void> _partagerFichier() => _faire(() async {
        final f = File('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$_nomArchive');
        await f.writeAsBytes(await _archive(), flush: true);
        await Share.shareXFiles([XFile(f.path)], subject: _nomArchive);
      });

  Future<void> _ouvrirFichier() => _faire(() async {
        final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
        if (r == null || r.files.isEmpty) return;
        final f = r.files.first;
        final octets = f.bytes ?? await File(f.path!).readAsBytes();
        final fichiers = decoderFichier(octets);
        if (!await _confirmer()) return;
        await _appliquer(fichiers);
      });

  // ---------------------------------------------------------- écran

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour}h${d.minute.toString().padLeft(2, '0')}';

  Widget _titre(String t) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(t, style: Theme.of(context).textTheme.titleMedium));

  Widget _compte(Compte compte, String nom, DepotCloud Function() depot) => ListTile(
        key: ValueKey('cloud-${compte.service.name}'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(compte.connecte ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
        title: Text(nom),
        subtitle: Text(compte.connecte ? 'Connecté' : 'Non connecté'),
        trailing: Wrap(spacing: 4, children: [
          if (compte.connecte) ...[
            TextButton(onPressed: () => _restaurerDepuis(depot()), child: const Text('Restaurer…')),
            TextButton(onPressed: () => _changer(() => compte.jeton = ''), child: const Text('Déconnecter')),
          ] else
            FilledButton(onPressed: () => _connecter(compte), child: const Text('Connecter…')),
        ]),
      );

  Widget _dossierLocal(ConfigCloud c) {
    final detecte = dossierOneDrive();
    final chemin = c.dossier.isNotEmpty ? c.dossier : (detecte?.path ?? '');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SwitchListTile(
        key: const ValueKey('cloud-dossier'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Dossier OneDrive de ce PC (aucun réglage)'),
        subtitle: Text(chemin.isEmpty ? 'OneDrive non détecté : choisis un dossier.' : chemin),
        value: c.dossierActif,
        onChanged: chemin.isEmpty
            ? null
            : (v) => _changer(() {
                  c.dossier = chemin;
                  c.dossierActif = v;
                }),
      ),
      Wrap(spacing: 4, children: [
        TextButton(
            onPressed: () async {
              final d = await FilePicker.platform.getDirectoryPath();
              if (d != null) await _changer(() => c.dossier = d);
            },
            child: const Text('Choisir un dossier…')),
        if (c.dossierActif)
          TextButton(
              onPressed: () => _restaurerDepuis(DepotDossier(Directory(c.dossier))), child: const Text('Restaurer…')),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = this.c;
    return Scaffold(
      appBar: AppBar(title: const Text('Sauvegarde cloud')),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  if (_travail || cloud.occupe) const LinearProgressIndicator(),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                        key: const ValueKey('cloud-maintenant'),
                        onPressed: c.aUneDestination && !cloud.occupe
                            ? () => _faire(() async => _msg(await cloud.sauvegarder()))
                            : null,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: const Text('Sauvegarder maintenant')),
                  ),
                  if (cloud.etat.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(cloud.etat)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sauvegarde automatique'),
                    subtitle: const Text('À l\'ouverture, en quittant un réseau et en quittant l\'application.'),
                    value: c.auto,
                    onChanged: (v) => _changer(() => c.auto = v),
                  ),
                  _titre('Destinations'),
                  _compte(c.google, 'Google Drive (dossier « Reseaux-sauvegarde »)',
                      () => DepotDrive(c.google, surJeton: cloud.enregistrer)),
                  _compte(c.microsoft, 'OneDrive (en ligne)',
                      () => DepotOneDrive(c.microsoft, surJeton: cloud.enregistrer)),
                  if (!Platform.isAndroid) _dossierLocal(c),
                  const Text('Pour passer d\'un appareil à l\'autre, utilise la même destination (et le même ID client) '
                      'sur les deux.'),
                  _titre('Sauvegarde dans un fichier (sans compte)'),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton(onPressed: _enregistrerFichier, child: const Text('Enregistrer…')),
                    OutlinedButton(onPressed: _partagerFichier, child: const Text('Partager (OneDrive…)')),
                    OutlinedButton(onPressed: _ouvrirFichier, child: const Text('Restaurer un fichier…')),
                  ]),
                  _titre('Contenu'),
                  for (final e in kParties.entries)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      title: Text(e.value),
                      value: c.parties.contains(e.key),
                      onChanged: (v) => _changer(() => v! ? c.parties.add(e.key) : c.parties.remove(e.key)),
                    ),
                  const Text('Les clés API et les connexions aux comptes restent sur cet appareil.'),
                ]),
              ),
            ),
    );
  }
}

class _DialogueIdentifiants extends StatefulWidget {
  const _DialogueIdentifiants(this.compte);
  final Compte compte;
  @override
  State<_DialogueIdentifiants> createState() => _DialogueIdentifiantsState();
}

class _DialogueIdentifiantsState extends State<_DialogueIdentifiants> {
  late final _client = TextEditingController(text: widget.compte.client);
  late final _secret = TextEditingController(text: widget.compte.secret);

  @override
  void dispose() {
    _client.dispose();
    _secret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final google = widget.compte.service == Service.google;
    return AlertDialog(
      title: Text(google ? 'Google Drive : à faire une seule fois' : 'OneDrive : à faire une seule fois'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in _etapes[widget.compte.service]!)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: SelectableText(e)),
            TextField(key: const ValueKey('cloud-client'), controller: _client, decoration: const InputDecoration(labelText: 'ID client')),
            if (google)
              TextField(controller: _secret, decoration: const InputDecoration(labelText: 'Code secret du client')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
            onPressed: () {
              widget.compte.client = _client.text.trim();
              widget.compte.secret = _secret.text.trim();
              Navigator.pop(context, true);
            },
            child: const Text('Continuer')),
      ],
    );
  }
}
