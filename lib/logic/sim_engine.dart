// V2 — Moteur de simulation : exécute un programme par blocs. Chaque script
// est une coroutine (générateur Dart) qui cède la main quand il attend ; le
// moteur la reprend à chaque pas de temps. Même sémantique que le code Arduino
// généré (un script déclenché par un événement n'est relancé que lorsqu'il est
// terminé).
import '../model/layout.dart';
import '../model/programme.dart';
import 'topology.dart';

sealed class Attente {
  const Attente();
}

class AttenteDelai extends Attente {
  final double secondes;
  const AttenteDelai(this.secondes);
}

class AttenteDetecteur extends Attente {
  final String rail;
  const AttenteDetecteur(this.rail);
}

class AttenteCondition extends Attente {
  final Bloc cond;
  const AttenteCondition(this.cond);
}

class TensionSection {
  double pct; // 0..100
  bool avant;
  TensionSection(this.pct, this.avant);
}

class _Tache {
  final Script script;
  final String? declencheur; // rail détecteur
  final bool libere; // événement « libéré »
  Iterator<Attente>? it;
  Attente? attente;
  double reste = 0;
  bool actif = false;
  _Tache(this.script, this.declencheur, this.libere);
}

class SimEngine {
  SimEngine(this.layout, this.def, this.topo, this.programme) {
    for (final r in layout.rails) {
      if (def(r.defId).estAiguillage) aiguillages[r.id] = r.etat;
      if (def(r.defId).estPlaque) plaques[r.id] = r.etat;
    }
    for (final s in topo.sectionParSegment.values) {
      sections.putIfAbsent(s, () => TensionSection(0, true));
    }
    for (final s in programme.scripts) {
      if (!s.executable) continue;
      final h = s.blocs.first;
      switch (h.type) {
        case 'demarrage':
          _taches.add(_Tache(s, null, false));
        case 'quand_detecteur':
          _taches.add(_Tache(s, '${h['det']}', false));
        case 'quand_detecteur_libre':
          _taches.add(_Tache(s, '${h['det']}', true));
      }
    }
  }

  final Layout layout;
  final DefResolver def;
  final Topologie topo;
  final Programme programme;

  final Map<String, TensionSection> sections = {};
  final Map<String, int> aiguillages = {};
  final Map<String, int> plaques = {};
  final Map<String, bool> relais = {}; // « K1/2 »
  final Map<String, bool> lumieres = {};
  final Set<String> detecteursActifs = {};
  final Map<String, double> variables = {};
  final List<String> journal = [];
  final List<void Function(String rail, bool actif, double t)> ecouteurs = [];
  double temps = 0;
  bool demarre = false;
  final List<_Tache> _taches = [];

  int get nbTachesActives => _taches.where((t) => t.actif).length;

  void _log(String s) {
    journal.add('${temps.toStringAsFixed(1)} s  $s');
    if (journal.length > 200) journal.removeRange(0, journal.length - 200);
  }

  void demarrer() {
    demarre = true;
    for (final t in _taches) {
      if (t.declencheur == null) _lancer(t);
    }
  }

  void _lancer(_Tache t) {
    if (t.actif) return;
    t.it = _executer(t.script.blocs.skip(1).toList()).iterator;
    t.actif = true;
    t.attente = null;
    _avancerTache(t);
  }

  /// Un train entre sur (ou quitte) un rail détecteur.
  void basculerDetecteur(String rail, [bool? valeur]) {
    final v = valeur ?? !detecteursActifs.contains(rail);
    final avant = detecteursActifs.contains(rail);
    if (v == avant) return;
    if (v) {
      detecteursActifs.add(rail);
    } else {
      detecteursActifs.remove(rail);
    }
    _log('Détecteur $rail ${v ? 'activé' : 'libéré'}');
    for (final e in ecouteurs) {
      e(rail, v, temps);
    }
    if (!demarre) return;
    for (final t in _taches) {
      if (t.declencheur == rail && t.libere == !v) _lancer(t);
    }
  }

  void avancer(double dt) {
    if (!demarre) return;
    temps += dt;
    for (final t in _taches) {
      if (t.actif) _reprendre(t, dt);
    }
  }

  void _reprendre(_Tache t, double dt) {
    final a = t.attente;
    if (a is AttenteDelai) {
      t.reste -= dt;
      if (t.reste > 0) return;
    } else if (a is AttenteDetecteur) {
      if (!detecteursActifs.contains(a.rail)) return;
    } else if (a is AttenteCondition) {
      if (!_evaluer(a.cond)) return;
    }
    _avancerTache(t);
  }

  void _avancerTache(_Tache t) {
    final it = t.it;
    if (it == null) return;
    if (it.moveNext()) {
      final a = it.current;
      t.attente = a;
      if (a is AttenteDelai) t.reste = a.secondes;
    } else {
      t.actif = false;
      t.it = null;
      t.attente = null;
    }
  }

  bool _evaluer(Bloc? c) {
    if (c == null) return false;
    switch (c.type) {
      case 'c_detecteur':
        return detecteursActifs.contains('${c['det']}');
      case 'c_detecteur_libre':
        return !detecteursActifs.contains('${c['det']}');
      case 'c_aiguillage':
        return aiguillages['${c['aig']}'] == (c['etat'] as num?)?.toInt();
      case 'c_variable':
        final v = variables['${c['var']}'] ?? 0;
        final x = c.nombre('val');
        return switch ('${c['op']}') {
          '<' => v < x,
          '>' => v > x,
          '<=' => v <= x,
          '>=' => v >= x,
          '!=' => v != x,
          _ => v == x,
        };
    }
    return false;
  }

  Iterable<Attente> _executer(List<Bloc> blocs) sync* {
    for (final b in blocs) {
      switch (b.type) {
        case 'section_tension':
          final s = sections.putIfAbsent('${b['section']}', () => TensionSection(0, true));
          s.pct = b.nombre('pct').clamp(0, 100).toDouble();
          s.avant = '${b['sens']}' != 'arriere';
          _log('Section ${b['section']} → ${s.pct.round()} % ${s.avant ? 'avant' : 'arrière'}');
        case 'section_rampe':
          final s = sections.putIfAbsent('${b['section']}', () => TensionSection(0, true));
          final de = b.nombre('de'), a = b.nombre('a');
          final duree = b.nombre('duree').clamp(0.1, 3600).toDouble();
          final pas = (duree / 0.1).ceil();
          for (var i = 1; i <= pas; i++) {
            s.pct = (de + (a - de) * i / pas).clamp(0, 100).toDouble();
            yield const AttenteDelai(0.1);
          }
        case 'section_arret':
          sections.putIfAbsent('${b['section']}', () => TensionSection(0, true)).pct = 0;
          _log('Section ${b['section']} arrêtée');
        case 'tout_arreter':
          for (final s in sections.values) {
            s.pct = 0;
          }
        case 'aiguillage':
          aiguillages['${b['aig']}'] = (b['etat'] as num?)?.toInt() ?? 0;
          _log('Aiguillage ${b['aig']} → ${b['etat']}');
        case 'plaque':
          plaques['${b['plaque']}'] = (b['voie'] as num?)?.toInt() ?? 0;
          _log('Plaque ${b['plaque']} → voie ${b['voie']}');
          yield const AttenteDelai(1.5);
        case 'relais':
          relais['${b['relais']}/${(b['canal'] as num?)?.toInt() ?? 1}'] = b['etat'] == true;
        case 'lumiere':
          lumieres['${b['lum']}'] = b['etat'] == true;
        case 'attendre':
          yield AttenteDelai(b.nombre('s').clamp(0, 86400).toDouble());
        case 'attendre_detecteur':
          yield AttenteDetecteur('${b['det']}');
        case 'attendre_jusqua':
          yield AttenteCondition(b.cond ?? Bloc('c_detecteur'));
        case 'repeter':
          final n = b.nombre('n').round().clamp(0, 100000);
          for (var i = 0; i < n; i++) {
            yield* _executer(b.corps);
            yield const AttenteDelai(0.01);
          }
        case 'toujours':
          while (true) {
            yield* _executer(b.corps);
            yield const AttenteDelai(0.01);
          }
        case 'repeter_jusqua':
          while (!_evaluer(b.cond)) {
            yield* _executer(b.corps);
            yield const AttenteDelai(0.01);
          }
        case 'si':
          if (_evaluer(b.cond)) yield* _executer(b.corps);
        case 'si_sinon':
          yield* _executer(_evaluer(b.cond) ? b.corps : b.sinon);
        case 'var_definir':
          variables['${b['var']}'] = b.nombre('val');
        case 'var_ajouter':
          variables['${b['var']}'] = (variables['${b['var']}'] ?? 0) + b.nombre('val');
      }
    }
  }
}
