// V7.1 — Choix du modèle d'IA : liste du service, test en direct (utile quand
// un modèle répond « high demand ») et modèles de secours.
import 'package:flutter/material.dart';

import '../services/transcription.dart';
import '../theme/theme.dart';

/// Rend le modèle choisi (ou rien si l'écran est quitté sans choisir).
class ModelesScreen extends StatefulWidget {
  const ModelesScreen(
      {super.key, required this.fournisseur, required this.cle, required this.actuel, this.transport = transportHttp});
  final String fournisseur, cle, actuel;
  final Transport transport;
  @override
  State<ModelesScreen> createState() => _ModelesScreenState();
}

class _ModelesScreenState extends State<ModelesScreen> {
  List<ModeleIA>? _modeles;
  String? _erreur;
  bool _secours = true;
  final Map<String, ({bool ok, String etat})> _tests = {};
  final Set<String> _enCours = {};

  bool get _gemini => widget.fournisseur == 'gemini';

  @override
  void initState() {
    super.initState();
    _charger();
    secoursActif().then((v) {
      if (mounted) setState(() => _secours = v);
    }).catchError((Object _) {});
  }

  Future<void> _charger() async {
    List<ModeleIA> liste;
    try {
      liste = await listerModeles(widget.fournisseur, widget.cle, transport: widget.transport);
    } catch (e) {
      _erreur = 'Liste du service indisponible : $e';
      liste = [
        for (final m in _gemini ? kModelesSecoursGemini : [kModelesParDefaut['anthropic']!]) ModeleIA(m, m)
      ];
    }
    // Les modèles recommandés d'abord, puis les plus récents.
    int rang(ModeleIA m) {
      final i = kModelesSecoursGemini.indexOf(m.id);
      return i < 0 ? kModelesSecoursGemini.length : i;
    }

    liste.sort((a, b) => rang(a) != rang(b) ? rang(a).compareTo(rang(b)) : b.id.compareTo(a.id));
    if (mounted) setState(() => _modeles = liste);
  }

  Future<void> _tester(String id) async {
    if (!_enCours.add(id)) return;
    setState(() {});
    final r = await testerModele(widget.fournisseur, id, widget.cle, transport: widget.transport);
    _enCours.remove(id);
    if (mounted) setState(() => _tests[id] = r);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final liste = _modeles;
    return Scaffold(
      appBar: AppBar(title: const Text('Modèle d\'IA')),
      body: liste == null
          ? const Padding(padding: EdgeInsets.all(20), child: LinearProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  if (_erreur != null) Text(_erreur!, style: TextStyle(color: p.attention)),
                  if (_gemini) ...[
                    SwitchListTile(
                      key: const ValueKey('modeles-secours'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Si le modèle est saturé, essayer les autres'),
                      value: _secours,
                      onChanged: (v) {
                        setState(() => _secours = v);
                        reglerSecours(v).catchError((Object _) {});
                      },
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
                          onPressed: () {
                            for (final m in liste.where((m) => kModelesSecoursGemini.contains(m.id))) {
                              _tester(m.id);
                            }
                          },
                          child: const Text('Tester les recommandés')),
                    ),
                  ],
                  Text('Chaque test compte pour une demande dans ton quota.',
                      style: TextStyle(fontSize: 12, color: p.texteDoux)),
                  for (final m in liste)
                    ListTile(
                      key: ValueKey('modele-${m.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(m.id == widget.actuel ? Icons.radio_button_checked : Icons.radio_button_off),
                      title: Text(m.nom + (kModelesSecoursGemini.contains(m.id) ? ' · recommandé' : '')),
                      subtitle: Text(
                          _tests[m.id]?.etat ?? m.id,
                          style: TextStyle(
                              color: _tests[m.id] == null
                                  ? p.texteFaible
                                  : (_tests[m.id]!.ok ? p.succes : p.danger))),
                      trailing: _enCours.contains(m.id)
                          ? const SizedBox(width: 60, child: LinearProgressIndicator())
                          : TextButton(onPressed: () => _tester(m.id), child: const Text('Tester')),
                      onTap: () => Navigator.pop(context, m.id),
                    ),
                ]),
              ),
            ),
    );
  }
}
