import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../model/trains.dart';
import '../services/nfc.dart';
import '../services/serie.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';

/// Onglet Infos : lecteur NFC (PN532 sur Arduino, liaison série USB), tags
/// enregistrés, association tag ↔ train. Configurateur primitif de test.
class InfosView extends StatefulWidget {
  const InfosView({super.key, required this.c});
  final EditorController c;

  @override
  State<InfosView> createState() => _InfosViewState();
}

class _InfosViewState extends State<InfosView> {
  final TransportSerie _serie = creerTransportSerie();
  final DecoupeurLignes _decoupeur = DecoupeurLignes();
  StreamSubscription<String>? _abo;
  List<PortSerie> _ports = [];
  PortSerie? _port;
  bool _connecte = false;
  String _etat = 'Non connecté';
  String? _dernierUid;
  DateTime? _dernierLe;
  final List<String> _journal = [];
  final TextEditingController _manuel = TextEditingController();
  int _baud = 115200;

  EditorController get c => widget.c;

  @override
  void initState() {
    super.initState();
    _abo = _serie.texte.listen(_surTexte);
    _actualiser();
  }

  @override
  void dispose() {
    _abo?.cancel();
    _serie.fermer();
    _manuel.dispose();
    super.dispose();
  }

  Future<void> _actualiser() async {
    try {
      final l = await _serie.lister();
      if (!mounted) return;
      setState(() {
        _ports = l;
        if (_port != null && !l.any((x) => x.id == _port!.id)) _port = null;
        _port ??= l.isEmpty ? null : l.first;
      });
    } catch (e) {
      if (mounted) setState(() => _etat = 'Liste des ports impossible : $e');
    }
  }

  Future<void> _connecter() async {
    final p = _port;
    if (p == null) return;
    try {
      await _serie.ouvrir(p, _baud);
      setState(() {
        _connecte = true;
        _etat = 'Connecté à ${p.nom} — en attente du lecteur…';
      });
    } catch (e) {
      setState(() => _etat = '$e');
    }
  }

  Future<void> _deconnecter() async {
    await _serie.fermer();
    if (mounted) {
      setState(() {
        _connecte = false;
        _etat = 'Non connecté';
      });
    }
  }

  void _surTexte(String morceau) {
    for (final ligne in _decoupeur.ajouter(morceau)) {
      final l = analyserLigneNfc(ligne);
      if (!mounted) return;
      setState(() {
        _journal.insert(0, ligne.trim());
        if (_journal.length > 40) _journal.removeLast();
        switch (l.type) {
          case TypeLigneNfc.uid:
            _dernierUid = l.valeur;
            _dernierLe = DateTime.now();
            _etat = 'Tag lu';
          case TypeLigneNfc.ok:
            _etat = 'Lecteur prêt (${l.valeur})';
          case TypeLigneNfc.erreur:
            _etat = 'Erreur : ${l.valeur}';
          case TypeLigneNfc.autre:
            break;
        }
      });
    }
  }

  TagNfc? _tag(String uid) {
    for (final t in c.layout.tags) {
      if (t.uid == uid) return t;
    }
    return null;
  }

  TrainSimple? _train(String? id) {
    for (final t in c.layout.trains) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _enregistrer(String uid) async {
    final existant = _tag(uid);
    final nom = await demanderTexte(context, 'Nom du tag / du train', existant?.nom ?? '');
    if (nom == null) return;
    c.appliquer(() {
      var tag = _tag(uid);
      if (tag == null) {
        tag = TagNfc(uid);
        c.layout.tags.add(tag);
      }
      tag.nom = nom.trim();
      if (tag.trainId == null) {
        var n = 1;
        while (c.layout.trains.any((t) => t.id == 'T$n')) {
          n++;
        }
        final tr = TrainSimple('T$n', nom: nom.trim().isEmpty ? 'Train $n' : nom.trim(), tagNfc: uid);
        c.layout.trains.add(tr);
        tag.trainId = tr.id;
      } else {
        final tr = _train(tag.trainId);
        if (tr != null && nom.trim().isNotEmpty) tr.nom = nom.trim();
      }
    });
    setState(() {});
  }

  void _supprimerTag(TagNfc t) {
    c.appliquer(() {
      c.layout.tags.removeWhere((x) => x.uid == t.uid);
      for (final tr in c.layout.trains) {
        if (tr.tagNfc == t.uid) tr.tagNfc = null;
      }
    });
    setState(() {});
  }

  void _afficherCroquis() {
    final code = croquisNfc();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Croquis de test — PN532 (I2C)'),
        content: SizedBox(
          width: 640,
          height: 440,
          child: SingleChildScrollView(
            child: SelectableText(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Copier')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final uid = _dernierUid;
    final tag = uid == null ? null : _tag(uid);
    final train = _train(tag?.trainId);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconeFine(Ic.nfc, taille: 26, couleur: p.texteDoux),
              const SizedBox(width: 10),
              Text('Lecteur NFC', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontFamily: kPoliceTitres)),
            ]),
            const SizedBox(height: 4),
            Text(
                'Lecteur PN532 relié à un Arduino (USB) : l\'appli lit les UID envoyés sur le port série. '
                'La tablette n\'a pas de NFC intégré.',
                style: TextStyle(color: p.texteDoux, fontSize: 13)),
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DropdownButton<String>(
                value: _port?.id,
                hint: const Text('Aucun port'),
                items: [for (final x in _ports) DropdownMenuItem(value: x.id, child: Text(x.nom))],
                onChanged: _connecte
                    ? null
                    : (v) => setState(() => _port = _ports.firstWhere((x) => x.id == v)),
              ),
              DropdownButton<int>(
                value: _baud,
                items: const [
                  DropdownMenuItem(value: 9600, child: Text('9600 bauds')),
                  DropdownMenuItem(value: 115200, child: Text('115200 bauds')),
                ],
                onChanged: _connecte ? null : (v) => setState(() => _baud = v ?? 115200),
              ),
              IconButton(tooltip: 'Actualiser les ports', onPressed: _connecte ? null : _actualiser, icon: const Icon(Icons.refresh)),
              _connecte
                  ? FilledButton(onPressed: _deconnecter, child: const Text('Déconnecter'))
                  : FilledButton(onPressed: _port == null ? null : _connecter, child: const Text('Connecter')),
              TextButton(onPressed: _afficherCroquis, child: const Text('Croquis Arduino de test')),
            ]),
            const SizedBox(height: 8),
            Text(_etat, style: TextStyle(color: p.texteDoux, fontSize: 13)),
            const SizedBox(height: 16),
            // Dernier tag lu.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.bordure),
              ),
              child: uid == null
                  ? Text('Approchez un tag du lecteur…', style: TextStyle(color: p.texteFaible))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('UID', style: TextStyle(fontSize: 11, color: p.texteFaible)),
                      SelectableText(uid, style: const TextStyle(fontFamily: 'monospace', fontSize: 22)),
                      if (_dernierLe != null)
                        Text('lu à ${_dernierLe!.hour.toString().padLeft(2, '0')}:'
                            '${_dernierLe!.minute.toString().padLeft(2, '0')}:'
                            '${_dernierLe!.second.toString().padLeft(2, '0')}',
                            style: TextStyle(fontSize: 11, color: p.texteFaible)),
                      const SizedBox(height: 10),
                      if (tag != null)
                        Text('Tag connu : ${tag.nom.isEmpty ? '(sans nom)' : tag.nom}'
                            '${train == null ? '' : ' → train ${train.id} « ${train.nom} »'}',
                            style: TextStyle(color: p.succes, fontSize: 14))
                      else
                        Text('Tag inconnu', style: TextStyle(color: p.attention, fontSize: 14)),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                          onPressed: () => _enregistrer(uid),
                          child: Text(tag == null ? 'Enregistrer ce tag (nouveau train)' : 'Renommer')),
                    ]),
            ),
            const SizedBox(height: 14),
            Row(children: [
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _manuel,
                  decoration: decoChamp(context, label: 'Saisir un UID à la main'),
                  onSubmitted: (_) => _saisieManuelle(),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _saisieManuelle, child: const Text('Simuler la lecture')),
            ]),
            const SizedBox(height: 20),
            Text('Tags enregistrés (${c.layout.tags.length})',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            if (c.layout.tags.isEmpty)
              Text('Aucun tag.', style: TextStyle(color: p.texteFaible))
            else
              for (final t in c.layout.tags)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${t.nom.isEmpty ? '(sans nom)' : t.nom}   ·   ${t.uid}'),
                  subtitle: Text(_train(t.trainId) == null ? 'Aucun train' : 'Train ${_train(t.trainId)!.nom}'),
                  trailing: IconButton(
                      onPressed: () => _supprimerTag(t), icon: IconeFine(Ic.poubelle, couleur: p.danger)),
                  onTap: () => setState(() {
                    _dernierUid = t.uid;
                    _dernierLe = null;
                  }),
                ),
            const SizedBox(height: 16),
            if (_journal.isNotEmpty) ...[
              Text('Journal série', style: TextStyle(fontSize: 12, color: p.texteFaible)),
              for (final l in _journal.take(12))
                Text(l, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
            ],
          ]),
        ),
      ),
    ]);
  }

  void _saisieManuelle() {
    final u = normaliserUid(_manuel.text);
    if (u.length < 8 || u.length.isOdd) return;
    setState(() {
      _dernierUid = u;
      _dernierLe = DateTime.now();
      _etat = 'UID saisi à la main';
    });
  }
}
