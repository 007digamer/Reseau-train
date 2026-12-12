// V4.0.2 : fenêtre de débogage de la liaison — tout ce qui est envoyé à la
// carte (TX) ou reçu d'elle (RX), les alertes (commande non envoyée, erreur,
// redémarrage) et une ligne pour envoyer une commande à la main.
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/liaison.dart';
import '../services/trace.dart';
import '../theme/theme.dart';

class DebugLiaison extends StatefulWidget {
  const DebugLiaison(
      {super.key, required this.liaison, required this.onFermer, this.remplir = false, this.onGlisser, this.onReduire});
  final Liaison liaison;
  final VoidCallback onFermer;

  /// Fenêtre flottante : occupe la place donnée, en-tête déplaçable.
  final bool remplir;
  final ValueChanged<Offset>? onGlisser;
  final VoidCallback? onReduire;

  @override
  State<DebugLiaison> createState() => _DebugLiaisonState();
}

class _DebugLiaisonState extends State<DebugLiaison> {
  final _defil = ScrollController();
  final _saisie = TextEditingController();
  bool _suivre = true;
  bool _sansBruit = false; // masque PING / OK
  bool _tx = true, _rx = true, _info = true;

  Trace get _trace => widget.liaison.trace;

  @override
  void dispose() {
    _defil.dispose();
    _saisie.dispose();
    super.dispose();
  }

  Color _couleur(Pal p, SensTrace s) => switch (s) {
        SensTrace.tx => p.accent,
        SensTrace.rx => p.succes,
        SensTrace.info => p.texteFaible,
        SensTrace.alerte => p.danger,
      };

  void _envoyer() {
    final ok = widget.liaison.envoyerBrut(_saisie.text);
    if (ok) _saisie.clear();
  }

  Widget _puce(Pal p, String t, bool on, ValueChanged<bool> f, {Key? cle}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: FilterChip(
          key: cle,
          label: Text(t, style: const TextStyle(fontSize: 12)),
          selected: on,
          visualDensity: VisualDensity.compact,
          onSelected: (v) => setState(() => f(v)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final haut = (MediaQuery.sizeOf(context).height * 0.5).clamp(220.0, 420.0);
    return Material(
      key: const ValueKey('debug-liaison'),
      color: p.surface.withAlpha(0xF2),
      elevation: 8,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: p.bordureForte),
          borderRadius: widget.remplir ? BorderRadius.circular(12) : const BorderRadius.vertical(top: Radius.circular(12))),
      child: SizedBox(
        height: widget.remplir ? null : haut,
        child: Column(children: [
          // En-tête : état de la liaison + actions.
          ListenableBuilder(
            listenable: widget.liaison,
            builder: (context, _) {
              final l = widget.liaison;
              final etat = switch (l.etat) {
                EtatLiaison.prete => 'PRÊTE',
                EtatLiaison.connexion => l.muette ? 'MUETTE' : 'CONNEXION',
                EtatLiaison.coupee => 'COUPÉE',
              };
              return GestureDetector(
                key: const ValueKey('debug-entete'),
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down, // suit le doigt dès le contact
                onPanUpdate: widget.onGlisser == null ? null : (d) => widget.onGlisser!(d.delta),
                child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
                child: Row(children: [
                  Icon(Icons.circle, size: 10, color: l.prete ? p.succes : (l.muette ? p.danger : p.attention)),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Text('Liaison $etat — ${l.message}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.texte))),
                  IconButton(
                      key: const ValueKey('debug-copier'),
                      tooltip: 'Copier le journal',
                      onPressed: () => Clipboard.setData(ClipboardData(text: _trace.exporter(sansBruit: _sansBruit))),
                      icon: const Icon(Icons.copy, size: 18)),
                  IconButton(
                      key: const ValueKey('debug-vider'),
                      tooltip: 'Effacer',
                      onPressed: _trace.vider,
                      icon: const Icon(Icons.delete_outline, size: 20)),
                  if (widget.onReduire != null)
                    IconButton(
                        key: const ValueKey('debug-reduire'),
                        tooltip: 'Réduire',
                        onPressed: widget.onReduire,
                        icon: const Icon(Icons.minimize, size: 20)),
                  IconButton(
                      key: const ValueKey('debug-fermer'),
                      tooltip: 'Fermer',
                      onPressed: widget.onFermer,
                      icon: const Icon(Icons.close, size: 20)),
                ]),
              ));
            },
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              _puce(p, 'Envoyé (TX)', _tx, (v) => _tx = v, cle: const ValueKey('debug-f-tx')),
              _puce(p, 'Reçu (RX)', _rx, (v) => _rx = v, cle: const ValueKey('debug-f-rx')),
              _puce(p, 'Liaison', _info, (v) => _info = v),
              _puce(p, 'Sans PING / OK', _sansBruit, (v) => _sansBruit = v, cle: const ValueKey('debug-f-bruit')),
              _puce(p, 'Suivre', _suivre, (v) => _suivre = v),
            ]),
          ),
          const Divider(height: 8),
          Expanded(
            child: ListenableBuilder(
              listenable: _trace,
              builder: (context, _) {
                final liste = [
                  for (final e in _trace.entrees)
                    if (e.sens == SensTrace.alerte ||
                        ((e.sens == SensTrace.tx && _tx) ||
                                (e.sens == SensTrace.rx && _rx) ||
                                (e.sens == SensTrace.info && _info)) &&
                            !(_sansBruit && e.bruit))
                      e
                ];
                if (_suivre) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (_defil.hasClients) _defil.jumpTo(_defil.position.maxScrollExtent);
                  });
                }
                if (liste.isEmpty) {
                  return Center(
                      child: Text('Rien à afficher (${_trace.total} échanges depuis l\'ouverture).',
                          style: TextStyle(fontSize: 12.5, color: p.texteFaible)));
                }
                return ListView.builder(
                  controller: _defil,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: liste.length,
                  itemExtent: 20,
                  itemBuilder: (context, i) {
                    final e = liste[i];
                    final c = _couleur(p, e.sens);
                    return Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${e.heure}  ', style: TextStyle(color: p.texteFaible)),
                        TextSpan(text: '${e.marque.padRight(4)}  ', style: TextStyle(color: c, fontWeight: FontWeight.w700)),
                        TextSpan(text: e.texte, style: TextStyle(color: e.sens == SensTrace.alerte ? c : p.texte)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.2),
                    );
                  },
                );
              },
            ),
          ),
          // Envoi manuel : ex. « AIG R1 1 », « PING », « SEC S1 40 F », « STOP ».
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('debug-saisie'),
                  controller: _saisie,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                      isDense: true, hintText: 'Commande à envoyer : AIG R1 1', border: OutlineInputBorder()),
                  onSubmitted: (_) => _envoyer(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(key: const ValueKey('debug-envoyer'), onPressed: _envoyer, child: const Text('Envoyer')),
            ]),
          ),
        ]),
      ),
    );
  }
}
