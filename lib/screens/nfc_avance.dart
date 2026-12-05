// Réglages avancés du lecteur NFC : liaison, croquis, câblage du PN532,
// journal et sauvegarde des fiches.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../editor/editor_controller.dart';
import '../logic/firmware.dart';
import '../logic/guide_nfc.dart';
import '../model/trains.dart';
import '../services/fiches.dart';
import '../services/liaison.dart';
import '../services/storage.dart';
import '../theme/theme.dart';
import 'dialogue_firmware.dart';

class NfcAvance extends StatefulWidget {
  const NfcAvance({super.key, required this.c, required this.liaison, required this.depot});
  final EditorController c;
  final Liaison liaison;
  final DepotFiches depot;

  @override
  State<NfcAvance> createState() => _NfcAvanceState();
}

class _NfcAvanceState extends State<NfcAvance> {
  String _uid = '';

  Liaison get liaison => widget.liaison;

  void _message(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  void _ouvrirUid() {
    final u = normaliserUid(_uid);
    if (u.length < 8 || u.length.isOdd) return _message('UID : au moins 8 chiffres hexadécimaux');
    Navigator.of(context).pop(u);
  }

  void _croquis(String carte) {
    final code = croquisLecteurNfc(carte);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Croquis lecteur seul — ${kCartesNfc[carte]}'),
        content: SizedBox(
          width: 720,
          height: 460,
          child: SingleChildScrollView(
              child: SelectableText(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5))),
        ),
        actions: [
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: code)), child: const Text('Copier')),
          TextButton(onPressed: () => Storage.exporter('reseaux_nfc.ino', code), child: const Text('Enregistrer…')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      ),
    );
  }

  Future<void> _exporter() async {
    try {
      final chemin = await Storage.exporter('reseaux_fiches.json', await widget.depot.exporterTout());
      if (chemin != null) _message('Exporté : $chemin');
    } catch (e) {
      _message('Export impossible : $e');
    }
  }

  Future<void> _importer() async {
    try {
      final s = await Storage.importer();
      if (s == null) return;
      _message('${await widget.depot.importerTout(s)} fiche(s) importée(s)');
    } catch (e) {
      _message('Import impossible : $e');
    }
  }

  Widget _section(String titre, List<Widget> enfants) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titre, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 18, color: p.texte)),
        const SizedBox(height: 4),
        Divider(height: 1, color: p.bordure),
        const SizedBox(height: 10),
        ...enfants,
      ]),
    );
  }

  Widget _tableau(List<List<String>> lignes) {
    final p = Pal.of(context);
    return Table(
      border: TableBorder.all(color: p.bordure),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (var i = 0; i < lignes.length; i++)
          TableRow(
            decoration: BoxDecoration(color: i == 0 ? p.surfaceAlt : null),
            children: [
              for (final x in lignes[i])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Text(x,
                      style: TextStyle(fontSize: 13, color: p.texte, fontWeight: i == 0 ? FontWeight.w600 : null)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _puces(List<String> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final x in l)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('•  $x', style: const TextStyle(fontSize: 13, height: 1.4))),
      ]);

  @override
  Widget build(BuildContext context) {
    final mega = cablagePn532('arduino_mega'), uno = cablagePn532('arduino_uno'), esp = cablagePn532('esp32');
    return Scaffold(
      appBar: AppBar(title: const Text('NFC — Avancé')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _section('Liaison', [
                Wrap(spacing: 20, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  DropdownButton<int>(
                    value: const [9600, 115200].contains(liaison.baud) ? liaison.baud : 115200,
                    items: const [
                      DropdownMenuItem(value: 115200, child: Text('USB : 115200 bauds')),
                      DropdownMenuItem(value: 9600, child: Text('USB : 9600 bauds')),
                    ],
                    onChanged: (v) async {
                      await liaison.deconnecter();
                      liaison.regler(() => liaison.baud = v ?? 115200);
                      await liaison.sauver();
                      if (mounted) setState(() {});
                    },
                  ),
                  SizedBox(
                    width: 160,
                    child: TextFormField(
                      initialValue: '${liaison.port}',
                      keyboardType: TextInputType.number,
                      decoration: decoChamp(context, label: 'Port TCP (Wi-Fi)'),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n == null || n < 1 || n > 65535) return;
                        liaison.port = n;
                        liaison.sauver();
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                const Text('Wi-Fi : connectez la tablette au réseau « Reseaux » (mot de passe « trains1234 ») ; '
                    'adresse 192.168.4.1, port 3333. USB : câble OTG entre la tablette et la carte.',
                    style: TextStyle(fontSize: 13)),
              ]),
              _section('Saisir un UID à la main', [
                Row(children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                        decoration: decoChamp(context, label: 'UID (hexadécimal)'),
                        onChanged: (v) => _uid = v,
                        onSubmitted: (_) => _ouvrirUid()),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(onPressed: _ouvrirUid, child: const Text('Ouvrir la fiche')),
                ]),
              ]),
              _section('Croquis à téléverser', [
                Wrap(spacing: 10, runSpacing: 8, children: [
                  for (final e in kCartesNfc.entries)
                    OutlinedButton(onPressed: () => _croquis(e.key), child: Text('Lecteur seul : ${e.value}')),
                  FilledButton.tonal(
                      onPressed: () => dialogueFirmware(context, widget.c, nfc: true),
                      child: const Text('Pilotage du réseau + lecteur')),
                ]),
              ]),
              _section('Câblage Arduino (Mega ou Uno)', [
                _tableau([
                  ['PN532', 'Mega 2560', 'Uno R3', 'Niveau'],
                  for (var i = 0; i < mega.length; i++) [mega[i].module, mega[i].carte, uno[i].carte, mega[i].niveau],
                ]),
              ]),
              _section('Câblage ESP32', [
                _tableau([
                  ['PN532', 'ESP32 DevKit', 'Niveau'],
                  for (final l in esp) [l.module, l.carte, l.niveau],
                ]),
              ]),
              _section('Interrupteurs et tensions', [
                _tableau(const [
                  ['Mode (module rouge V3)', 'Interrupteur 1', 'Interrupteur 2'],
                  ['I2C (à choisir)', 'ON', 'OFF'],
                  ['HSU (série)', 'OFF', 'OFF'],
                  ['SPI', 'OFF', 'ON'],
                ]),
                _puces(const [
                  'Réglez les interrupteurs carte hors tension.',
                  'Ancienne carte Elechouse sans interrupteurs : pastilles HIS0 = 1 et HIS1 = 0 pour l\'I2C.',
                  'SDA, SCL, VCC et GND sont sur le connecteur 4 broches ; IRQ et RSTO sont repérées sur la sérigraphie (broches à souder si besoin).',
                  'Le module Elechouse accepte 3,3 à 5 V et intègre une adaptation de niveau.',
                  'ESP32 : ses entrées ne tolèrent pas 5 V (maximum environ 3,6 V). Alimentez le PN532 par la broche 3V3. '
                      'Si vous l\'alimentez en 5 V, mesurez SDA, SCL, IRQ et RSTO ou ajoutez un convertisseur de niveau.',
                  'Carte Adafruit PN532 : cavaliers SEL0 = ON et SEL1 = OFF ; suivez sa notice pour les tensions.',
                  'Les cartes copiées peuvent différer : la sérigraphie de votre module fait foi.',
                ]),
              ]),
              _section('Bibliothèques', [
                _puces(const [
                  'Gestionnaire de bibliothèques Arduino : « Adafruit PN532 » et « Adafruit BusIO ».',
                  'ESP32 : paquet de cartes « esp32 » d\'Espressif Systems (WiFi inclus).',
                  'Wire : fournie avec les cartes.',
                ]),
              ]),
              _section('Documentation', [
                for (final e in kSourcesNfc.entries)
                  TextButton(
                      onPressed: () => launchUrl(Uri.parse(e.value), mode: LaunchMode.externalApplication)
                          .catchError((Object _) => false),
                      child: Text(e.key)),
              ]),
              _section('Sauvegarde des fiches', [
                const Text('Exportez vos fiches avant de désinstaller l\'application.', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(spacing: 10, children: [
                  OutlinedButton(onPressed: _exporter, child: const Text('Exporter les fiches…')),
                  OutlinedButton(onPressed: _importer, child: const Text('Importer des fiches…')),
                ]),
              ]),
              _section('Journal de la liaison', [
                ListenableBuilder(
                  listenable: liaison,
                  builder: (context, _) => Text(
                      liaison.journal.isEmpty ? 'Aucun message.' : liaison.journal.take(15).join('\n'),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
