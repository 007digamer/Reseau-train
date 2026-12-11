// V4.6 : test du matériel élément par élément, avec résultat mémorisé.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/firmware.dart';
import '../logic/protocole.dart';
import '../logic/reseau_electrique.dart';
import '../logic/sim_session.dart';
import '../theme/theme.dart';

class ElementTest {
  final String cle, nom, broches, aide;
  final VoidCallback? tester; // null : lecture seule (détecteur)
  const ElementTest(this.cle, this.nom, this.broches, this.aide, this.tester);
}

const _aideRelais = 'Vérifier : VCC et GND du module, cavalier JD-VCC, fil INx sur la bonne broche, '
    'LED du module (allumée = la carte commande bien), 16 V ~ sur COM, commun du moteur.';

class TestMateriel extends StatefulWidget {
  const TestMateriel({super.key, required this.session, this.duree = const Duration(seconds: 2)});
  final SimSession session;
  final Duration duree;

  @override
  State<TestMateriel> createState() => _TestMaterielState();
}

class _TestMaterielState extends State<TestMateriel> {
  SimSession get s => widget.session;
  final Map<Timer, VoidCallback> _retours = {};

  @override
  void dispose() {
    // Rien ne reste sous tension en fermant.
    for (final e in _retours.entries) {
      e.key.cancel();
      e.value();
    }
    super.dispose();
  }

  void _puis(VoidCallback f, [int pas = 1]) {
    late final Timer t;
    t = Timer(widget.duree * pas, () {
      _retours.remove(t);
      f();
    });
    _retours[t] = f;
  }

  List<ElementTest> _elements() {
    final m = materielDe(s.c);
    String pin(PinCarte? p) => p?.broche ?? '?';
    return [
      for (final e in m.aiguillages.entries)
        for (var i = 0; i < e.value.length; i++)
          if (e.value[i] != null)
            ElementTest('aig:${e.key}:$i', 'Aiguillage ${e.key} · position ${i + 1}', pin(e.value[i]!.pin), _aideRelais,
                () => s.commanderAiguillage(e.key, i)),
      for (final e in m.sections.entries)
        ElementTest(
            'sec:${e.key}',
            'Section ${s.c.section(e.key)?.nom ?? e.key} (40 %, 2 s)',
            [e.value.in1, e.value.in2, e.value.en, e.value.relais].whereType<PinCarte>().map(pin).join(', '),
            'Vérifier : alimentation 12 V du L298N, masse commune, cavalier ENA/ENB retiré, fils OUT sur les rails.', () {
          s.commanderSection(e.key, pct: 40);
          _puis(() => s.commanderSection(e.key, pct: 0));
        }),
      for (final e in lumieresLibres(m).entries)
        ElementTest('lum:${e.key}', 'Lampe ${s.c.layout.cablage.composant(e.key)?.nom ?? e.key}', pin(e.value.pin),
            'Vérifier : sens de la LED, résistance, masse ; ampoule : relais et 12 V.', () {
          s.commanderLumiere(e.key, true);
          _puis(() => s.commanderLumiere(e.key, false));
        }),
      for (final e in relaisLibres(m).entries)
        ElementTest('rel:${e.key}', 'Relais ${e.key}', pin(e.value.pin), _aideRelais, () {
          final v = e.key.split('/');
          s.commanderRelais(v[0], int.parse(v[1]), true);
          _puis(() => s.commanderRelais(v[0], int.parse(v[1]), false));
        }),
      for (final e in m.plaques.entries)
        ElementTest('plq:${e.key}', 'Plaque ${e.key} (voie suivante)', '${pin(e.value.in1)}, ${pin(e.value.in2)}',
            'Vérifier : L298N alimenté, moteur sur OUT.', () {
          s.commanderPlaque(e.key, (s.etatRail(e.key) + 1) % e.value.nbEtats);
        }),
      for (final e in m.feux.entries)
        ElementTest(
            'feu:${e.key}',
            '${s.c.layout.automatismes.feu(e.key)?.nom ?? e.key} (rouge, orange, vert)',
            [for (final x in e.value) x == null ? '?' : (x.pin?.broche ?? '595 n°${x.registre + 1} Q${x.bit}')].join(', '),
            'Vérifier : résistances, commun à la masse ; 74HC595 : OE à la masse, MR au 5 V.', () {
          for (final (i, couleur) in ['R', 'O', 'V'].indexed) {
            if (i == 0) {
              s.liaison.envoyer(cmdFeu(e.key, couleur));
            } else {
              _puis(() => s.liaison.envoyer(cmdFeu(e.key, couleur)), i);
            }
          }
        }),
      for (final e in m.detecteurs.entries)
        ElementTest('det:${e.key}', 'Détecteur ${e.key} : passer un wagon', e.value.broche,
            'Vérifier : signal sur la broche, commun à la masse, roues et contact propres.', null),
    ];
  }

  void _noter(String cle, String v) => s.c.noter(() {
        final t = s.c.layout.automatismes.tests;
        t[cle] == v ? t.remove(cle) : t[cle] = v;
      });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s, s.liaison, s.c]),
      builder: (context, _) {
        final liste = _elements();
        final r = s.c.layout.automatismes.tests;
        final ok = liste.where((e) => r[e.cle] == 'ok').length;
        final ko = liste.where((e) => r[e.cle] == 'ko').length;
        return AlertDialog(
          title: Text('Test du matériel — $ok OK, $ko en panne, ${liste.length - ok - ko} à faire'),
          content: SizedBox(
            width: 620,
            height: 440,
            child: Column(children: [
              if (!s.liaison.prete)
                Text('Carte non connectée : connectez-la dans le pilotage pour tester.',
                    style: TextStyle(color: p.danger)),
              Expanded(
                child: liste.isEmpty
                    ? const Center(child: Text('Rien à tester : câblez d\'abord le réseau.'))
                    : ListView(children: [
                        for (final e in liste)
                          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text('${e.nom}  (${e.broches})', style: const TextStyle(fontSize: 13))),
                              if (e.tester != null)
                                TextButton(
                                    key: ValueKey('tester-${e.cle}'),
                                    onPressed: s.liaison.prete ? e.tester : null,
                                    child: const Text('Tester'))
                              else
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(s.c.occupation.detecteurs.contains(e.cle.substring(4)) ? 'ACTIF' : 'libre'),
                                ),
                              ChoiceChip(
                                  key: ValueKey('ok-${e.cle}'),
                                  label: const Text('OK'),
                                  selected: r[e.cle] == 'ok',
                                  onSelected: (_) => _noter(e.cle, 'ok')),
                              const SizedBox(width: 6),
                              ChoiceChip(
                                  key: ValueKey('ko-${e.cle}'),
                                  label: const Text('Ne marche pas'),
                                  selected: r[e.cle] == 'ko',
                                  onSelected: (_) => _noter(e.cle, 'ko')),
                            ]),
                            if (r[e.cle] == 'ko') Text(e.aide, style: TextStyle(fontSize: 12, color: p.attention)),
                          ]),
                      ]),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Clipboard.setData(ClipboardData(
                    text: [for (final e in liste) '${r[e.cle] ?? '-'}\t${e.nom} (${e.broches})'].join('\n'))),
                child: const Text('Copier le rapport')),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
          ],
        );
      },
    );
  }
}

Future<void> dialogueTestMateriel(BuildContext context, SimSession s) =>
    showDialog<void>(context: context, builder: (_) => TestMateriel(session: s));
