// Bibliothèque des extensions. Installer ou retirer une extension = installer
// la même application compilée avec ou sans elle (même mécanisme que les mises
// à jour) ; les plans ne sont pas touchés.
import 'dart:io';

import 'package:flutter/material.dart';

import '../addons/api.dart';
import '../addons/bibliotheque.dart';
import '../addons/registre.dart';
import '../editor/dialogs.dart';
import '../services/mise_a_jour.dart';
import '../theme/theme.dart';

class BibliothequeScreen extends StatefulWidget {
  const BibliothequeScreen({super.key, this.charger = chargerCatalogueAddons});
  final Future<(List<EntreeAddon>, bool)> Function() charger;

  @override
  State<BibliothequeScreen> createState() => _BibliothequeScreenState();
}

class _BibliothequeScreenState extends State<BibliothequeScreen> {
  List<EntreeAddon>? _entrees;
  bool _enLigne = true;
  String? _erreur, _enCours;

  @override
  void initState() {
    super.initState();
    widget.charger().then((r) {
      if (mounted) {
        setState(() {
          _entrees = r.$1;
          _enLigne = r.$2;
        });
      }
    }).catchError((Object e) {
      if (mounted) setState(() => _erreur = '$e');
    });
  }

  Future<void> _changer(EntreeAddon e, {required bool installer}) async {
    final ids = Registre.ids.toSet();
    installer ? ids.add(e.id) : ids.remove(e.id);
    final suite = Platform.isAndroid
        ? 'Le navigateur télécharge l\'application : ouvre le fichier reçu pour l\'installer.'
        : 'L\'application est téléchargée puis redémarre.';
    if (!await confirmer(context,
        '${installer ? 'Installer' : 'Retirer'} « ${e.nom} » ?\n$suite\nTes réseaux sont conservés.')) {
      return;
    }
    setState(() => _enCours = e.id);
    try {
      await installerMiseAJour(await chercherVariante(ids));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    if (mounted) setState(() => _enCours = null);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final entrees = _entrees;
    return Scaffold(
      backgroundColor: p.fond,
      appBar: AppBar(title: const Text('Bibliothèque')),
      body: _erreur != null
          ? Center(child: Text('Erreur : $_erreur', style: TextStyle(color: p.danger)))
          : entrees == null
              ? const Center(child: CircularProgressIndicator(strokeWidth: 1.5))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(padding: const EdgeInsets.all(24), children: [
                      if (!_enLigne)
                        Text('Hors ligne : liste livrée avec l\'application.',
                            style: TextStyle(color: p.attention)),
                      if (entrees.isEmpty) Text('Aucune extension.', style: TextStyle(color: p.texteDoux)),
                      for (final e in entrees) _carte(e, p),
                    ]),
                  ),
                ),
    );
  }

  Widget _carte(EntreeAddon e, Pal p) {
    final installe = Registre.addon(e.id);
    final compatible = e.api == kApiAddons;
    return Card(
      key: ValueKey('addon-${e.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.nom, style: TextStyle(fontSize: 16, color: p.texte)),
              const SizedBox(height: 4),
              Text(e.description, style: TextStyle(color: p.texteDoux)),
              const SizedBox(height: 4),
              Text(
                  installe != null
                      ? 'Installée (v${installe.version})'
                      : compatible
                          ? 'v${e.version}'
                          : 'Mets d\'abord à jour l\'application',
                  style: TextStyle(fontSize: 12, color: p.texteFaible)),
            ]),
          ),
          const SizedBox(width: 12),
          if (_enCours == e.id)
            const Text('Téléchargement…')
          else if (installe != null)
            OutlinedButton(
                onPressed: _enCours == null ? () => _changer(e, installer: false) : null,
                child: const Text('Retirer'))
          else
            FilledButton(
                onPressed: compatible && _enCours == null ? () => _changer(e, installer: true) : null,
                child: const Text('Installer')),
        ]),
      ),
    );
  }
}
