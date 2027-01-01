// V6.8 — Écran « Sauvegarde cloud » : ce qui est sauvegardé, où, restauration.
import 'dart:convert';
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

/// Étapes de l'inscription : (texte, page à ouvrir).
const Map<Service, List<(String, String)>> _etapes = {
  Service.google: [
    ('Créer un projet (gratuit, sans carte).', 'https://console.cloud.google.com/projectcreate'),
    ('Activer « Google Drive API » (bouton Activer).',
        'https://console.cloud.google.com/apis/library/drive.googleapis.com'),
    ('« Premiers pas » : nom de l\'appli, ton adresse, audience « Externe ».',
        'https://console.cloud.google.com/auth/overview'),
    ('« Audience » → « Publier l\'application » (sinon la connexion est perdue au bout de 7 jours).',
        'https://console.cloud.google.com/auth/audience'),
    ('Créer un client de type « TV et appareils à saisie limitée », puis « Télécharger le fichier JSON ».',
        'https://console.cloud.google.com/auth/clients/create'),
  ],
  Service.microsoft: [
    ('Nouvelle inscription « Reseaux », comptes Microsoft personnels inclus. Sans annuaire, Microsoft demande '
        'un compte Azure gratuit (carte demandée, non débitée) : le dossier OneDrive du PC l\'évite.',
        'https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade'),
    ('« Authentification » → « Autoriser les flux de clients publics » : Oui, puis copier l\'ID d\'application.',
        'https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade'),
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
  final List<DossierSync> _detectes = dossiersSynchronises();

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

  Future<void> _connecter(Compte compte, {bool configurer = false}) async {
    if (configurer || compte.idClient.isEmpty) {
      final ids = await showDialog<bool>(context: context, builder: (_) => _DialogueIdentifiants(compte));
      if (ids != true) return;
      await cloud.enregistrer();
      if (compte.idClient.isEmpty) return;
    }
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

  Future<Uint8List> _archive() async => encoderZipHorsFil(await collecter(await Storage.racine(), c!.parties));

  String get _nomArchive => nomZip(nomAppareil(), c!.idAppareil, DateTime.now(), '');

  Future<void> _enregistrerFichier() => _faire(() async {
        final octets = await _archive();
        final chemin = await FilePicker.platform
            .saveFile(dialogTitle: 'Enregistrer la sauvegarde', fileName: _nomArchive, bytes: octets);
        if (chemin == null) return;
        if (!Platform.isAndroid) await File(chemin).writeAsBytes(octets, flush: true);
        _msg('Sauvegarde enregistrée.');
      });

  Future<void> _envoyer() => _faire(() async {
        final f = File('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$_nomArchive');
        await f.writeAsBytes(await _archive(), flush: true);
        final r = await Share.shareXFiles([XFile(f.path, mimeType: 'application/zip')], subject: _nomArchive);
        if (r.status == ShareResultStatus.success) await _changer(() => c!.dernierEnvoi = DateTime.now());
      });

  Future<void> _ouvrirFichier() => _faire(() async {
        final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
        if (r == null || r.files.isEmpty) return;
        final f = r.files.first;
        final octets = f.bytes ?? await File(f.path!).readAsBytes();
        final fichiers = decoderSauvegarde(octets);
        if (!await _confirmer()) return;
        await _appliquer(fichiers);
      });

  // ---------------------------------------------------------- dossiers (PC)

  Future<void> _restaurerDossier(String chemin) => _faire(() async {
        final d = Directory(chemin);
        final zips = await listerZips(d);
        // Dossier rempli par la V7.0 : ancien format.
        final depot = DepotDossier(d);
        final anciennes = await listerSauvegardes(depot);
        if (!mounted) return;
        if (zips.isEmpty && anciennes.isEmpty) return _msg('Aucune sauvegarde dans ce dossier.');
        final choix = await showDialog<Object>(
            context: context,
            builder: (ctx) => SimpleDialog(title: const Text('Sauvegardes du dossier'), children: [
                  for (final z in zips.take(20))
                    SimpleDialogOption(
                        onPressed: () => Navigator.pop(ctx, z),
                        child: Text('${_date(lireNomZip(z.uri.pathSegments.last)!.$2)} · '
                            '${lireNomZip(z.uri.pathSegments.last)!.$1}')),
                  for (final m in anciennes)
                    SimpleDialogOption(
                        onPressed: () => Navigator.pop(ctx, m),
                        child: Text('${_date(m.date)} · ${m.appareil} (V7)')),
                ]));
        if (choix == null || !await _confirmer()) return;
        await _appliquer(
            choix is File ? decoderZip(await choix.readAsBytes()) : await telecharger(depot, choix as Manifeste));
      });

  List<Widget> _dossiers(ConfigCloud c) {
    final noms = {for (final d in _detectes) d.chemin: d.nom};
    final chemins = {..._detectes.map((d) => d.chemin), ...c.dossiers};
    return [
      for (final chemin in chemins)
        SwitchListTile(
          key: ValueKey('cloud-dossier-$chemin'),
          contentPadding: EdgeInsets.zero,
          title: Text(noms[chemin] ?? 'Dossier choisi'),
          subtitle: Text(chemin),
          secondary: IconButton(
              tooltip: 'Restaurer depuis ce dossier',
              onPressed: () => _restaurerDossier(chemin),
              icon: const Icon(Icons.restore)),
          value: c.dossiers.contains(chemin),
          onChanged: (v) async {
            await _changer(() => v ? c.dossiers.add(chemin) : c.dossiers.remove(chemin));
            if (v) await _faire(() async => _msg(await cloud.sauvegarder()));
          },
        ),
      if (chemins.isEmpty)
        const Text('Ni OneDrive ni Google Drive pour ordinateur trouvés : installe l\'un des deux, '
            'ou choisis un dossier.'),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
            onPressed: () async {
              final d = await FilePicker.platform.getDirectoryPath();
              if (d != null && !c.dossiers.contains(d)) await _changer(() => c.dossiers.add(d));
            },
            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('Choisir un autre dossier…')),
      ),
    ];
  }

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
        subtitle: Text(compte.connecte
            ? 'Connecté'
            : (compte.idClient.isEmpty ? 'Inscription à faire une fois' : 'Prêt : un code à saisir')),
        trailing: Wrap(spacing: 4, children: [
          if (compte.connecte) ...[
            TextButton(onPressed: () => _restaurerDepuis(depot()), child: const Text('Restaurer…')),
            TextButton(onPressed: () => _changer(() => compte.jeton = ''), child: const Text('Déconnecter')),
          ] else ...[
            if (compte.idClient.isNotEmpty)
              IconButton(
                  tooltip: 'Utiliser mes propres identifiants',
                  onPressed: () => _connecter(compte, configurer: true),
                  icon: const Icon(Icons.settings_outlined)),
            FilledButton(
                onPressed: () => _connecter(compte),
                child: Text(compte.idClient.isEmpty ? 'Configurer…' : 'Connecter')),
          ],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = this.c;
    final tablette = Platform.isAndroid;
    return Scaffold(
      appBar: AppBar(title: const Text('Sauvegarde cloud')),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  if (_travail || cloud.occupe) const LinearProgressIndicator(),
                  _titre('Sans compte à configurer'),
                  if (tablette) ...[
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                          key: const ValueKey('cloud-envoyer'),
                          onPressed: _envoyer,
                          icon: const Icon(Icons.send_outlined),
                          label: const Text('Envoyer vers Drive / OneDrive…')),
                      OutlinedButton(
                          onPressed: _ouvrirFichier, child: const Text('Restaurer depuis Drive / OneDrive…')),
                    ]),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(c.dernierEnvoi == null
                          ? 'Choisis Drive ou OneDrive dans la liste qui s\'ouvre.'
                          : 'Dernier envoi : ${_date(c.dernierEnvoi!)}'),
                    ),
                  ] else ...[
                    const Text('Active un dossier : les copies partent ensuite toutes seules.'),
                    ..._dossiers(c),
                  ],
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    TextButton(onPressed: _enregistrerFichier, child: const Text('Enregistrer un fichier .zip…')),
                    if (!tablette) ...[
                      TextButton(onPressed: _ouvrirFichier, child: const Text('Restaurer un fichier…')),
                      TextButton(onPressed: _envoyer, child: const Text('Partager…')),
                    ],
                  ]),
                  _titre('Connexion directe (automatique, aussi sur tablette)'),
                  _compte(c.google, 'Google Drive', () => DepotDrive(c.google, surJeton: cloud.enregistrer)),
                  _compte(c.microsoft, 'OneDrive', () => DepotOneDrive(c.microsoft, surJeton: cloud.enregistrer)),
                  _titre('Automatique'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sauvegarde automatique'),
                    subtitle: const Text('Dossiers et comptes activés : à l\'ouverture et en quittant un réseau.'),
                    value: c.auto,
                    onChanged: (v) => _changer(() => c.auto = v),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                        key: const ValueKey('cloud-maintenant'),
                        onPressed: c.aUneDestination && !cloud.occupe
                            ? () => _faire(() async => _msg(await cloud.sauvegarder()))
                            : null,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: const Text('Sauvegarder maintenant')),
                  ),
                  if (cloud.etat.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(cloud.etat)),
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
  String? _erreur;

  @override
  void dispose() {
    _client.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _importer() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    if (r == null || r.files.isEmpty) return;
    final f = r.files.first;
    final ids = lireJsonGoogle(
        utf8.decode(f.bytes ?? await File(f.path!).readAsBytes(), allowMalformed: true));
    if (!mounted) return;
    setState(() {
      _erreur = ids == null ? 'Ce n\'est pas le fichier JSON d\'un client Google.' : null;
      if (ids != null) {
        _client.text = ids.client;
        _secret.text = ids.secret;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final google = widget.compte.service == Service.google;
    return AlertDialog(
      title: Text(google ? 'Google Drive : une seule fois' : 'OneDrive : une seule fois'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, (texte, page)) in _etapes[widget.compte.service]!.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text('${i + 1}'),
                title: Text(texte, style: const TextStyle(fontSize: 13)),
                trailing: TextButton(
                    onPressed: () => launchUrl(Uri.parse(page), mode: LaunchMode.externalApplication),
                    child: const Text('Ouvrir')),
              ),
            if (google)
              OutlinedButton.icon(
                  key: const ValueKey('cloud-json'),
                  onPressed: _importer,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Importer le fichier JSON téléchargé')),
            if (_erreur != null) Text(_erreur!),
            TextField(
                key: const ValueKey('cloud-client'),
                controller: _client,
                decoration: const InputDecoration(labelText: 'ID client')),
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
