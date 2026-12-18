// V5.8 : synchronisation PC ↔ tablette par le Wi-Fi local.
import 'package:flutter/material.dart';

import '../services/storage.dart';
import '../services/synchro.dart';
import '../theme/theme.dart';

/// [surChange] : des réseaux ont été reçus (rafraîchir la liste).
Future<void> dialogueSynchro(BuildContext context, {required VoidCallback surChange}) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogueSynchro(surChange: surChange),
    );

class _DialogueSynchro extends StatefulWidget {
  const _DialogueSynchro({required this.surChange});
  final VoidCallback surChange;
  @override
  State<_DialogueSynchro> createState() => _DialogueSynchroState();
}

class _DialogueSynchroState extends State<_DialogueSynchro> {
  bool _attendre = true;
  late final ServeurSynchro _serveur = ServeurSynchro(surRecu: (id, nom) {
    if (!mounted) return;
    setState(() => _journal.insert(0, 'Reçu : $nom'));
    widget.surChange();
  });
  List<String> _adresses = [];
  final List<String> _journal = [];
  final _hote = TextEditingController();
  final _code = TextEditingController();
  String? _erreur;
  bool _occupe = false;
  List<ActionSynchro>? _actions;
  final Set<String> _coches = {};
  String? _resultat;

  @override
  void initState() {
    super.initState();
    Storage.lireParametres().then((p) {
      final h = (p['synchro'] is Map ? (p['synchro'] as Map)['hote'] : null) as String?;
      if (h != null && mounted) _hote.text = h;
    });
  }

  @override
  void dispose() {
    _serveur.arreter();
    _hote.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _demarrer() async {
    setState(() => _erreur = null);
    try {
      await _serveur.demarrer();
      _adresses = await adressesLocales();
    } catch (e) {
      _erreur = 'Impossible d\'attendre : $e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _arreter() async {
    await _serveur.arreter();
    if (mounted) setState(() {});
  }

  Future<void> _comparer() async {
    setState(() {
      _occupe = true;
      _erreur = null;
      _resultat = null;
      _actions = null;
    });
    try {
      final client = ClientSynchro(_hote.text, _code.text);
      final distants = await client.lister();
      final locaux = [for (final p in await Storage.listerProjets()) (p.id, p.nom, p.modifie)];
      final actions = planifierSynchro(locaux, distants);
      final p = await Storage.lireParametres();
      p['synchro'] = {'hote': _hote.text.trim()};
      await Storage.sauverParametres(p);
      _actions = actions;
      _coches
        ..clear()
        ..addAll([for (final a in actions) if (a.sens != SensSynchro.identique) a.id]);
    } catch (e) {
      _erreur = '$e';
    }
    if (mounted) setState(() => _occupe = false);
  }

  Future<void> _synchroniser() async {
    final actions = [for (final a in _actions ?? <ActionSynchro>[]) if (_coches.contains(a.id)) a];
    setState(() {
      _occupe = true;
      _erreur = null;
    });
    try {
      final n = await ClientSynchro(_hote.text, _code.text).appliquer(actions);
      _resultat = n == 0 ? 'Rien à échanger.' : '$n réseau(x) échangé(s). Les versions écrasées sont dans les sauvegardes.';
      _actions = null;
      widget.surChange();
    } catch (e) {
      _erreur = '$e';
    }
    if (mounted) setState(() => _occupe = false);
  }

  String _libelle(ActionSynchro a) => switch (a.sens) {
        SensSynchro.envoyer => '→ envoyer (cet appareil est plus récent)',
        SensSynchro.recevoir => '← recevoir (l\'autre appareil est plus récent)',
        SensSynchro.identique => '= identique',
      };

  Widget _attente(Pal p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Lance « Se connecter » sur l\'autre appareil (même Wi-Fi) et saisis l\'adresse et le code ci-dessous.',
            style: TextStyle(fontSize: 13, color: p.texteDoux)),
        const SizedBox(height: 12),
        if (!_serveur.actif)
          FilledButton(key: const ValueKey('synchro-attendre'), onPressed: _demarrer, child: const Text('Attendre l\'autre appareil'))
        else ...[
          for (final a in _adresses)
            SelectableText('$a  (port ${_serveur.port})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          if (_adresses.isEmpty) const Text('Aucune adresse Wi-Fi trouvée : connecte-toi à un réseau.'),
          const SizedBox(height: 8),
          Text('Code : ${_serveur.code}',
              key: const ValueKey('synchro-code'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 4)),
          const SizedBox(height: 8),
          for (final l in _journal.take(6)) Text(l, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          TextButton(onPressed: _arreter, child: const Text('Arrêter l\'attente')),
        ],
      ]);

  Widget _connexion(Pal p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
            key: const ValueKey('synchro-hote'),
            controller: _hote,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Adresse de l\'autre appareil (ex. 192.168.1.20)')),
        TextField(
            key: const ValueKey('synchro-code-saisie'),
            controller: _code,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Code affiché sur l\'autre appareil')),
        const SizedBox(height: 12),
        FilledButton(
            key: const ValueKey('synchro-comparer'), onPressed: _occupe ? null : _comparer, child: const Text('Comparer les réseaux')),
        if (_actions != null) ...[
          const SizedBox(height: 12),
          if (_actions!.isEmpty) const Text('Aucun réseau des deux côtés.'),
          for (final a in _actions!)
            CheckboxListTile(
              key: ValueKey('synchro-${a.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _coches.contains(a.id),
              onChanged: a.sens == SensSynchro.identique
                  ? null
                  : (v) => setState(() => v == true ? _coches.add(a.id) : _coches.remove(a.id)),
              title: Text(a.nom),
              subtitle: Text(_libelle(a), style: const TextStyle(fontSize: 12)),
            ),
          if (_coches.isNotEmpty)
            FilledButton(
                key: const ValueKey('synchro-appliquer'),
                onPressed: _occupe ? null : _synchroniser,
                child: Text('Échanger ${_coches.length} réseau(x)')),
        ],
      ]);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return AlertDialog(
      title: const Text('Synchronisation Wi-Fi'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Attendre')),
                ButtonSegment(value: false, label: Text('Se connecter')),
              ],
              selected: {_attendre},
              onSelectionChanged: (v) => setState(() => _attendre = v.first),
            ),
            const SizedBox(height: 14),
            if (_attendre) _attente(p) else _connexion(p),
            if (_occupe) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
            if (_resultat != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_resultat!)),
            if (_erreur != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_erreur!, style: TextStyle(color: p.danger))),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
    );
  }
}
