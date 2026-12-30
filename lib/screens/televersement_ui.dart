// V6.8 — Envoi d'un croquis compilé (.hex) au Mega par le pont Wi-Fi.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/liaison.dart';
import '../services/televersement.dart';

Future<void> dialogueTeleversement(BuildContext context, {required int port}) => showDialog<void>(
    context: context, barrierDismissible: false, builder: (_) => _DialogueTeleversement(port: port));

const List<String> _etapes = [
  '1. Une seule fois : téléverse le croquis du pont sur l\'ESP32 (câble USB) et ajoute les 3 fils indiqués dans « Câblage ».',
  '2. Sur le PC, dans l\'IDE Arduino : ouvre le croquis de l\'Arduino, carte « Mega 2560 », puis '
      '« Croquis › Exporter les binaires compilés ».',
  '3. Prends le fichier « .ino.hex » (pas celui « with_bootloader ») du dossier « build ».',
  'Le pont n\'accepte une mise à jour que dans les 10 minutes après son allumage : débranche et rebranche l\'ESP32 juste avant.',
  '4. Coupe l\'alimentation de la voie et des bobines : pendant le redémarrage, les sorties du Mega flottent.',
];

class _DialogueTeleversement extends StatefulWidget {
  const _DialogueTeleversement({required this.port});
  final int port;
  @override
  State<_DialogueTeleversement> createState() => _DialogueTeleversementState();
}

class _DialogueTeleversementState extends State<_DialogueTeleversement> {
  late final _hote = TextEditingController(text: Liaison.instance.hote);
  Uint8List? _image;
  String _nom = '';
  bool _coupe = false, _envoi = false;
  double _progres = 0;
  String _etat = '';

  @override
  void dispose() {
    _hote.dispose();
    super.dispose();
  }

  void _dire(String t, [double? p]) {
    if (!mounted) return;
    setState(() {
      _etat = t;
      if (p != null) _progres = p;
    });
  }

  Future<void> _choisir() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (r == null || r.files.isEmpty) return;
      final f = r.files.first;
      final image = lireHex(latin1.decode(f.bytes ?? await File(f.path!).readAsBytes()));
      if (!compilePourMega(image)) throw ErreurTeleversement('Ce fichier n\'est pas compilé pour un Mega 2560.');
      setState(() {
        _image = image;
        _nom = f.name;
        _etat = '';
        _progres = 0;
      });
    } catch (e) {
      setState(() => _image = null);
      _dire('$e');
    }
  }

  Future<void> _envoyer() async {
    setState(() => _envoi = true);
    final liaison = Liaison.instance;
    final rebrancher = liaison.mode == ModeLiaison.wifi && liaison.etat != EtatLiaison.coupee;
    try {
      if (rebrancher) await liaison.deconnecter(); // envoie STOP
      await televerserParWifi(_hote.text.trim(), widget.port, _image!, progres: (p, t) => _dire(t, p));
      if (rebrancher) await liaison.connecter();
    } catch (e) {
      _dire('$e');
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Envoyer le croquis au Mega par Wi-Fi'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in _etapes) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(e)),
            TextField(controller: _hote, enabled: !_envoi, decoration: const InputDecoration(labelText: 'Adresse du pont')),
            const SizedBox(height: 8),
            OutlinedButton(
                onPressed: _envoi ? null : _choisir,
                child: Text(_image == null ? 'Choisir le fichier .hex…' : '$_nom (${(_image!.length / 1024).round()} Ko)')),
            CheckboxListTile(
              key: const ValueKey('maj-coupe'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Voie et bobines hors tension'),
              value: _coupe,
              onChanged: _envoi ? null : (v) => setState(() => _coupe = v ?? false),
            ),
            if (_envoi) LinearProgressIndicator(value: _progres),
            if (_etat.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_etat)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _envoi ? null : () => Navigator.pop(context), child: const Text('Fermer')),
        FilledButton(
            key: const ValueKey('maj-envoyer'),
            onPressed: _image != null && _coupe && !_envoi ? _envoyer : null,
            child: const Text('Envoyer')),
      ],
    );
  }
}
