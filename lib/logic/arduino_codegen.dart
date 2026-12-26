// V2 — Export Arduino : génère un croquis .ino à partir d'un programme par
// blocs et du câblage. Chaque script devient une « protothread » (machine à
// états non bloquante par switch/__LINE__) : tous les scripts avancent en
// parallèle dans loop(), les détecteurs déclenchent les scripts sur front.
import 'firmware.dart' show kPauseRelaisMs;
import '../model/layout.dart';
import '../model/programme.dart';
import 'extensions.dart';
import 'reseau_electrique.dart';
import 'topology.dart';

class CodeArduino {
  final String code;
  final List<String> avertissements;

  /// V3.2 : raisons pour lesquelles le croquis est inadapté à la carte cible
  /// (broche inexistante, PWM absente…). Vide = compatible.
  final List<String> incompatibilites;
  const CodeArduino(this.code, this.avertissements, [this.incompatibilites = const []]);
  bool get adapte => incompatibilites.isEmpty;
}

String _id(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');

String _pin(PinCarte p) => p.broche.startsWith('A') ? p.broche : '${p.numero}';

/// Nom d'une broche dans un croquis.
String nomBrocheArduino(PinCarte p) => _pin(p);

/// Niveau logique à écrire sur l'entrée d'un module relais.
String niveauRelaisArduino(Sortie s, bool actif) => actif != s.actifBas ? 'HIGH' : 'LOW';

/// Instructions C++ qui mettent une sortie à l'état « actif » ou « repos ».
List<String> instructionsSortie(Sortie s, bool actif) {
  switch (s.type) {
    case TypeSortie.gpio:
      return ['digitalWrite(${_pin(s.pin!)}, ${actif ? 'HIGH' : 'LOW'});'];
    case TypeSortie.relais:
      return ['digitalWrite(${_pin(s.pin!)}, ${niveauRelaisArduino(s, s.inverse ? !actif : actif)});'];
    case TypeSortie.l298n:
      if (s.pin == null || s.pin2 == null) return ['// sortie L298N non reliée'];
      final h = s.sortieHaute;
      return [
        if (actif) ...[
          'digitalWrite(${_pin(s.pin!)}, ${h ? 'HIGH' : 'LOW'});',
          'digitalWrite(${_pin(s.pin2!)}, ${h ? 'LOW' : 'HIGH'});',
          if (s.en != null) 'digitalWrite(${_pin(s.en!)}, HIGH);',
        ] else ...[
          'digitalWrite(${_pin(s.pin!)}, LOW);',
          'digitalWrite(${_pin(s.pin2!)}, LOW);',
          if (s.en != null) 'digitalWrite(${_pin(s.en!)}, LOW);',
        ],
      ];
  }
}

String _num(double v) {
  final s = v.toStringAsFixed(3);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _Gen {
  _Gen(this.l, this.def, this.topo, this.prog, this.m);
  final Layout l;
  final DefResolver def;
  final Topologie topo;
  final Programme prog;
  final Materiel m;
  final List<String> warn = [];
  final List<String> detecteurs = [];
  final List<String> aigs = [];
  final List<String> plaquesUtilisees = [];
  final List<String> compteurs = [];
  final Set<String> sectionsUtilisees = {};

  /// Cibles « rel:K/1 » ou « lum:K » basculées par un bouton physique : les
  /// blocs tiennent leur état à jour.
  final Set<String> basculables = {};

  int idxDet(String rail) {
    final i = detecteurs.indexOf(rail);
    if (i >= 0) return i;
    detecteurs.add(rail);
    if (!m.detecteurs.containsKey(rail)) {
      warn.add('Détecteur $rail non câblé : toujours libre.');
    }
    return detecteurs.length - 1;
  }

  int idxAig(String rail) {
    final i = aigs.indexOf(rail);
    if (i >= 0) return i;
    aigs.add(rail);
    return aigs.length - 1;
  }

  String cond(Bloc? c) {
    if (c == null) return 'false';
    switch (c.type) {
      case 'c_detecteur':
        return 'det[${idxDet('${c['det']}')}]';
      case 'c_detecteur_libre':
        return '!det[${idxDet('${c['det']}')}]';
      case 'c_aiguillage':
        return 'aigEtat[${idxAig('${c['aig']}')}] == ${(c['etat'] as num?)?.toInt() ?? 0}';
      case 'c_variable':
        final op = const {'<', '>', '<=', '>=', '!='}.contains('${c['op']}') ? '${c['op']}' : '==';
        return 'v_${_id('${c['var']}')} $op ${_num(c.nombre('val'))}';
    }
    return 'false';
  }

  void emet(StringBuffer o, List<Bloc> blocs, int ind) {
    final sp = '  ' * ind;
    void w(String s) => o.writeln('$sp$s');
    for (final b in blocs) {
      switch (b.type) {
        case 'section_tension':
          final s = '${b['section']}';
          sectionsUtilisees.add(s);
          w('secAvant_${_id(s)} = ${'${b['sens']}' != 'arriere'};');
          w('section_${_id(s)}(${b.nombre('pct').round().clamp(0, 100)});');
        case 'section_rampe':
          final s = '${b['section']}';
          sectionsUtilisees.add(s);
          final n = compteurs.length;
          compteurs.add('cnt$n');
          final steps = (b.nombre('duree') * 10).round().clamp(1, 36000);
          final de = b.nombre('de'), a = b.nombre('a');
          w('cnt$n = 0;');
          w('while (cnt$n < $steps) {');
          w('  cnt$n++;');
          w('  section_${_id(s)}((int)(${_num(de)} + (${_num(a - de)}) * cnt$n / $steps));');
          w('  PT_WAIT_MS(pt, 100);');
          w('}');
        case 'section_arret':
          final s = '${b['section']}';
          sectionsUtilisees.add(s);
          w('section_${_id(s)}(0);');
        case 'tout_arreter':
          w('toutArreter();');
        case 'aiguillage':
          final r = '${b['aig']}';
          final e = (b['etat'] as num?)?.toInt() ?? 0;
          final k = idxAig(r);
          if (!m.aiguillages.containsKey(r) || e >= m.aiguillages[r]!.length || m.aiguillages[r]![e] == null) {
            warn.add('Aiguillage $r position $e : bobine non câblée (ignoré).');
            w('aigEtat[$k] = $e; // bobine non câblée');
          } else {
            w('aigOn_${_id(r)}($e);');
            w('PT_WAIT_MS(pt, 150);');
            w('aigOff_${_id(r)}($e);');
            w('aigEtat[$k] = $e;');
          }
        case 'plaque':
          final r = '${b['plaque']}';
          final v = (b['voie'] as num?)?.toInt() ?? 0;
          if (!m.plaques.containsKey(r)) {
            warn.add('Plaque $r : moteur non câblé (ignoré).');
            w('// plaque $r non câblée');
          } else {
            if (!plaquesUtilisees.contains(r)) plaquesUtilisees.add(r);
            w('PT_WAIT_MS(pt, plaqueVers_${_id(r)}($v));');
            w('plaqueStop_${_id(r)}();');
          }
        case 'relais':
          final c = '${b['relais']}';
          final n = (b['canal'] as num?)?.toInt() ?? 1;
          final s = m.relais[c]?[n];
          if (m.voiesAiguillage.contains('$c/$n')) {
            // Un relais d'aiguillage maintenu collé ferait chauffer la bobine.
            warn.add('Relais $c voie $n : commande une bobine d\'aiguillage, utilisez le bloc '
                '« Aiguillage » (impulsion automatique) — bloc ignoré.');
            w('// relais $c voie $n : voie d\'aiguillage, ignoré');
          } else if (s == null) {
            warn.add('Relais $c voie $n non câblé (ignoré).');
            w('// relais $c voie $n non câblé');
          } else {
            if (l.croquis.unSeulRelais && b['etat'] == true) w('libererRelais(${_pin(s.pin!)});');
            w('digitalWrite(${_pin(s.pin!)}, ${niveauRelaisArduino(s, b['etat'] == true)});');
            if (basculables.contains('rel:$c/$n')) w('etatBtn_${_id('rel:$c/$n')} = ${b['etat'] == true};');
          }
        case 'lumiere':
          final c = '${b['lum']}';
          final s = m.lumieres[c];
          if (s == null) {
            warn.add('Lumière $c non câblée (ignorée).');
            w('// lumière $c non câblée');
          } else {
            if (l.croquis.unSeulRelais && b['etat'] == true && s.type == TypeSortie.relais) {
              w('libererRelais(${_pin(s.pin!)});');
            }
            for (final x in instructionsSortie(s, b['etat'] == true)) {
              w(x);
            }
            if (basculables.contains('lum:$c')) w('etatBtn_${_id('lum:$c')} = ${b['etat'] == true};');
          }
        case 'attendre':
          w('PT_WAIT_MS(pt, ${(b.nombre('s') * 1000).round().clamp(0, 86400000)}UL);');
        case 'attendre_detecteur':
          w('PT_WAIT_UNTIL(pt, det[${idxDet('${b['det']}')}]);');
        case 'attendre_jusqua':
          w('PT_WAIT_UNTIL(pt, ${cond(b.cond)});');
        case 'repeter':
          final n = compteurs.length;
          compteurs.add('cnt$n');
          w('cnt$n = 0;');
          w('while (cnt$n < ${b.nombre('n').round().clamp(0, 100000)}) {');
          emet(o, b.corps, ind + 1);
          w('  cnt$n++;');
          w('  PT_YIELD(pt);');
          w('}');
        case 'toujours':
          w('while (true) {');
          emet(o, b.corps, ind + 1);
          w('  PT_YIELD(pt);');
          w('}');
        case 'repeter_jusqua':
          w('while (!(${cond(b.cond)})) {');
          emet(o, b.corps, ind + 1);
          w('  PT_YIELD(pt);');
          w('}');
        case 'si':
          w('if (${cond(b.cond)}) {');
          emet(o, b.corps, ind + 1);
          w('}');
        case 'si_sinon':
          w('if (${cond(b.cond)}) {');
          emet(o, b.corps, ind + 1);
          w('} else {');
          emet(o, b.sinon, ind + 1);
          w('}');
        case 'var_definir':
          w('v_${_id('${b['var']}')} = ${_num(b.nombre('val'))};');
        case 'var_ajouter':
          w('v_${_id('${b['var']}')} += ${_num(b.nombre('val'))};');
      }
    }
  }
}

/// Boutons physiques dans un programme : anti-rebond et impulsions sans delay().
void _emettreBoutons(StringBuffer o, _Gen g, Materiel m, List<(PinCarte, String, int)> boutons, bool unSeul) {
  final nb = boutons.length;
  o.writeln('\n// Boutons physiques.');
  o.writeln('const int BROCHE_BTN[$nb] = {${boutons.map((b) => _pin(b.$1)).join(', ')}};');
  o.writeln('bool btnBrut[$nb], btnStable[$nb];');
  o.writeln('uint32_t btnDepuis[$nb];');
  final aigs = {for (final b in boutons) if (b.$2.startsWith('aig:')) b.$2.substring(4)};
  for (final r in aigs) {
    o.writeln('int impPos_${_id(r)} = -1; uint32_t impDebut_${_id(r)};');
  }
  o.writeln('void appuiBouton(int i) {');
  for (var i = 0; i < nb; i++) {
    final (_, cible, etat) = boutons[i];
    final cle = cible.substring(4);
    if (cible.startsWith('aig:')) {
      final n = _id(cle);
      o.writeln('  if (i == $i && impPos_$n < 0) {');
      o.writeln('    impPos_$n = $etat; impDebut_$n = millis();');
      o.writeln('    aigEtat[${g.aigs.indexOf(cle)}] = $etat; aigOn_$n($etat);');
      o.writeln('  }');
      continue;
    }
    final Sortie s;
    if (cible.startsWith('rel:')) {
      final v = cle.split('/');
      s = m.relais[v[0]]![int.parse(v[1])]!;
    } else {
      s = m.lumieres[cle]!;
    }
    List<String> instr(bool on) =>
        cible.startsWith('rel:') ? ['digitalWrite(${_pin(s.pin!)}, ${niveauRelaisArduino(s, on)});'] : instructionsSortie(s, on);
    final x = 'etatBtn_${_id(cible)}';
    o.writeln('  if (i == $i) {');
    o.writeln('    $x = !$x;');
    for (final on in [true, false]) {
      o.writeln('    if (${on ? '' : '!'}$x) {');
      if (on && unSeul && s.type == TypeSortie.relais) o.writeln('      libererRelais(${_pin(s.pin!)});');
      for (final ligne in instr(on)) {
        o.writeln('      $ligne');
      }
      o.writeln('    }');
    }
    o.writeln('  }');
  }
  o.writeln('}');
  o.writeln('void gererBoutons() {');
  o.writeln('  for (int i = 0; i < $nb; i++) {');
  o.writeln('    bool appuye = digitalRead(BROCHE_BTN[i]) == LOW;');
  o.writeln('    if (appuye != btnBrut[i]) { btnBrut[i] = appuye; btnDepuis[i] = millis(); }');
  o.writeln('    if (btnBrut[i] != btnStable[i] && millis() - btnDepuis[i] >= 30) {');
  o.writeln('      btnStable[i] = btnBrut[i];');
  o.writeln('      if (btnStable[i]) appuiBouton(i);');
  o.writeln('    }');
  o.writeln('  }');
  for (final r in aigs) {
    final n = _id(r);
    o.writeln('  if (impPos_$n >= 0 && millis() - impDebut_$n >= 150) { aigOff_$n(impPos_$n); impPos_$n = -1; }');
  }
  o.writeln('}');
}

CodeArduino genererArduino(Layout l, DefResolver def, Topologie topo, Programme prog) {
  String? carteId = prog.carte;
  if (carteId == null || l.cablage.composant(carteId) == null) {
    carteId = carteMaitre(l)?.id;
    for (final c in l.cablage.composants) {
      if (carteId == null && (c.def?.estCarte ?? false)) carteId = c.id;
    }
  }
  final m = deduireMateriel(l, def, topo, carte: carteId);
  final g = _Gen(l, def, topo, prog, m);
  if (carteId == null) {
    g.warn.add('Aucune carte dans le câblage : les broches sont à relier à la main.');
  }
  final carte = carteId == null ? null : l.cablage.composant(carteId);

  // Boutons physiques : broche et action.
  final boutons = <(PinCarte, String, int)>[]; // (broche, cible, position)
  for (final e in m.boutons.entries) {
    final c = l.cablage.composant(e.key);
    final cible = '${c?.params['cible'] ?? ''}';
    final etat = (c?.params['etat'] as num?)?.toInt() ?? 0;
    final cle = cible.length > 4 ? cible.substring(4) : '';
    final voie = cle.split('/');
    final ok = switch (cible.split(':').first) {
      'aig' => etat >= 0 && etat < (m.aiguillages[cle]?.length ?? 0) && m.aiguillages[cle]![etat] != null,
      'rel' => voie.length == 2 && m.relais[voie[0]]?[int.tryParse(voie[1])] != null,
      'lum' => m.lumieres[cle] != null,
      _ => false,
    };
    if (!ok) {
      g.warn.add('Bouton ${c?.nom ?? e.key} : action absente ou non câblée (ignoré).');
      continue;
    }
    boutons.add((e.value, cible, etat));
    if (cible.startsWith('aig:')) {
      if (!g.aigs.contains(cle)) g.aigs.add(cle);
    } else {
      g.basculables.add(cible);
    }
  }

  // Corps des scripts d'abord (collecte détecteurs, compteurs, sections…).
  final scripts = [for (final s in prog.scripts) if (s.executable) s];
  final corps = <StringBuffer>[];
  for (final s in scripts) {
    final o = StringBuffer();
    g.emet(o, s.blocs.skip(1).toList(), 1);
    corps.add(o);
  }
  // Détecteurs déclencheurs.
  for (final s in scripts) {
    final h = s.blocs.first;
    if (h.type != 'demarrage') g.idxDet('${h['det']}');
  }
  // Toutes les sections câblées doivent pouvoir être arrêtées.
  for (final s in m.sections.keys) {
    g.sectionsUtilisees.add(s);
  }

  final o = StringBuffer();
  o.writeln('// Généré par Réseaux V3 — programme « ${prog.nom} »');
  o.writeln('// Carte : ${carte?.nom ?? '(non définie)'} (${carte?.type ?? '?'})');
  o.writeln('// Les scripts sont des protothreads : aucun delay() bloquant.');
  for (final w in g.warn) {
    o.writeln('// ⚠ $w');
  }
  o.writeln('''

typedef struct { uint16_t lc; uint32_t t; uint32_t d; } PT;
#define PT_BEGIN(pt) switch ((pt)->lc) { case 0:
#define PT_END(pt) } (pt)->lc = 0; return 0
#define PT_YIELD(pt) do { (pt)->lc = __LINE__; return 1; case __LINE__:; } while (0)
#define PT_WAIT_UNTIL(pt, c) do { (pt)->lc = __LINE__; case __LINE__:; if (!(c)) return 1; } while (0)
#define PT_WAIT_MS(pt, ms) do { (pt)->t = millis(); (pt)->d = (ms); (pt)->lc = __LINE__; case __LINE__:; if (millis() - (pt)->t < (pt)->d) return 1; } while (0)
''');

  // Détecteurs.
  final nd = g.detecteurs.isEmpty ? 1 : g.detecteurs.length;
  o.writeln('// Détecteurs : ${g.detecteurs.isEmpty ? '(aucun)' : g.detecteurs.join(', ')}');
  o.writeln('bool det[$nd], detPrev[$nd], detMont[$nd], detDesc[$nd];');
  o.writeln('const int8_t DET_PIN[$nd] = {${g.detecteurs.isEmpty ? '-1' : [
      for (final r in g.detecteurs) m.detecteurs[r] == null ? '-1' : _pin(m.detecteurs[r]!)
    ].join(', ')}};');
  final na = g.aigs.isEmpty ? 1 : g.aigs.length;
  o.writeln('int aigEtat[$na];');
  for (var i = 0; i < g.compteurs.length; i++) {
    o.writeln('int cnt$i;');
  }
  for (final v in prog.variables) {
    o.writeln('float v_${_id(v)} = 0;');
  }
  for (final x in g.basculables) {
    o.writeln('bool etatBtn_${_id(x)} = false;');
  }

  // V6.4 : un seul relais collé à la fois (lecture de l'état sur la broche).
  final unSeul = l.croquis.unSeulRelais;
  if (unSeul) {
    final sorties = <String, (String, String?)>{}; // broche -> (niveau collé, bouton à remettre à zéro)
    void ajoute(PinCarte? p, bool actifBas, [String? cible]) {
      if (p == null) return;
      sorties[_pin(p)] = (actifBas ? 'LOW' : 'HIGH', g.basculables.contains(cible) ? cible : sorties[_pin(p)]?.$2);
    }

    void ajouteSortie(Sortie? s, [String? cible]) {
      if (s?.type == TypeSortie.relais) ajoute(s!.pin, s.actifBas != s.inverse, cible);
    }

    for (final liste in m.aiguillages.values) {
      liste.forEach(ajouteSortie);
    }
    for (final s in m.sections.values) {
      if (s.type == TypeSortie.relais) ajoute(s.relais, s.relaisActifBas);
    }
    for (final k in m.relais.entries) {
      for (final v in k.value.entries) {
        ajoute(v.value.pin, v.value.actifBas, 'rel:${k.key}/${v.key}');
      }
    }
    for (final e in m.lumieres.entries) {
      ajouteSortie(e.value, 'lum:${e.key}');
    }
    o.writeln('void libererRelais(int garde) {  // garde : broche à conserver (-1 = aucune)');
    o.writeln('  bool coupe = false;');
    for (final e in sorties.entries) {
      final (on, cible) = e.value;
      final raz = cible == null ? '' : ' etatBtn_${_id(cible)} = false;';
      o.writeln('  if (garde != ${e.key} && digitalRead(${e.key}) == $on) { digitalWrite(${e.key}, ${on == 'LOW' ? 'HIGH' : 'LOW'}); coupe = true;$raz }');
    }
    o.writeln('  if (coupe) delay($kPauseRelaisMs);');
    o.writeln('}');
  }

  // Sections.
  for (final sid in g.sectionsUtilisees) {
    final s = m.sections[sid];
    final n = _id(sid);
    o.writeln('bool secAvant_$n = true;');
    if (s == null) {
      g.warn.add('Section $sid non câblée (ignorée).');
      o.writeln('void section_$n(int pct) { /* section $sid non câblée */ }');
    } else if (s.type == TypeSortie.l298n) {
      final h = s.avantIn1;
      o.writeln('void section_$n(int pct) {');
      final bas = pctMinSection(s, g.l.tensionRailMaxV, g.l.tensionDemarrageV);
      final haut = pctMaxSection(s, g.l.tensionRailMaxV);
      o.writeln('  pct = constrain(pct, 0, 100);');
      o.writeln(bas > 0 ? '  if (pct > 0) pct = map(pct, 1, 100, $bas, $haut);' : '  pct = min(pct, $haut);');
      o.writeln('  bool a = secAvant_$n == ${h ? 'true' : 'false'};  // sens "avant" = IN1 haut : $h');
      if (s.en != null) {
        o.writeln('  digitalWrite(${_pin(s.in1!)}, a ? HIGH : LOW);');
        o.writeln('  digitalWrite(${_pin(s.in2!)}, a ? LOW : HIGH);');
        o.writeln('  if (pct <= 0) digitalWrite(${_pin(s.en!)}, LOW); else analogWrite(${_pin(s.en!)}, pct * 255 / 100);');
      } else {
        o.writeln('  // Pas de broche EN : la vitesse passe en PWM sur IN1/IN2 (broches PWM requises).');
        o.writeln('  int v = pct * 255 / 100;');
        o.writeln('  analogWrite(${_pin(s.in1!)}, a ? v : 0);');
        o.writeln('  analogWrite(${_pin(s.in2!)}, a ? 0 : v);');
      }
      o.writeln('}');
    } else {
      final r = s.relais!;
      final on = s.relaisActifBas ? 'LOW' : 'HIGH', off = s.relaisActifBas ? 'HIGH' : 'LOW';
      final avant = unSeul ? 'if (pct > 0) libererRelais(${_pin(r)}); ' : '';
      o.writeln('void section_$n(int pct) { ${avant}digitalWrite(${_pin(r)}, pct > 0 ? $on : $off); } // relais : tout ou rien');
    }
  }
  o.writeln('void toutArreter() {');
  for (final sid in g.sectionsUtilisees) {
    o.writeln('  section_${_id(sid)}(0);');
  }
  o.writeln('}');

  // Aiguillages.
  for (final r in g.aigs) {
    final liste = m.aiguillages[r];
    if (liste == null) continue;
    for (final actif in [true, false]) {
      o.writeln('void aig${actif ? 'On' : 'Off'}_${_id(r)}(int e) {');
      for (var e = 0; e < liste.length; e++) {
        final s = liste[e];
        if (s == null) continue;
        o.writeln('  if (e == $e) {');
        if (actif && unSeul && s.type == TypeSortie.relais) o.writeln('    libererRelais(${_pin(s.pin!)});');
        for (final x in instructionsSortie(s, actif)) {
          o.writeln('    $x');
        }
        o.writeln('  }');
      }
      o.writeln('}');
    }
  }

  // Plaques.
  for (final r in g.plaquesUtilisees) {
    final p = m.plaques[r]!;
    final n = _id(r);
    o.writeln('int plaqueEtat_$n = 0;');
    o.writeln('uint32_t plaqueVers_$n(int voie) {  // retourne la durée de rotation (ms)');
    o.writeln('  int pas = voie - plaqueEtat_$n; plaqueEtat_$n = voie;');
    o.writeln('  if (pas == 0) return 0;');
    if (p.in1 != null && p.in2 != null) {
      o.writeln('  digitalWrite(${_pin(p.in1!)}, pas > 0 ? HIGH : LOW);');
      o.writeln('  digitalWrite(${_pin(p.in2!)}, pas > 0 ? LOW : HIGH);');
      if (p.en != null) o.writeln('  digitalWrite(${_pin(p.en!)}, HIGH);');
    }
    o.writeln('  return (uint32_t)abs(pas) * ${p.msParPas}UL;');
    o.writeln('}');
    o.writeln('void plaqueStop_$n() {');
    if (p.in1 != null && p.in2 != null) {
      o.writeln('  digitalWrite(${_pin(p.in1!)}, LOW); digitalWrite(${_pin(p.in2!)}, LOW);');
      if (p.en != null) o.writeln('  digitalWrite(${_pin(p.en!)}, LOW);');
    }
    o.writeln('}');
  }

  if (boutons.isNotEmpty) _emettreBoutons(o, g, m, boutons, unSeul);

  // Scripts.
  for (var i = 0; i < scripts.length; i++) {
    o.writeln('PT pt$i; bool run$i = false;');
    o.writeln('char script$i(PT* pt) {  // ${scripts[i].blocs.first.def?.libelle ?? ''}');
    o.writeln('  PT_BEGIN(pt);');
    o.write(corps[i].toString());
    o.writeln('  PT_END(pt);');
    o.writeln('}');
  }

  // setup / loop.
  o.writeln('\nvoid setup() {');
  o.writeln('  Serial.begin(115200);');
  final sortiesInit = <String>{};
  void out(PinCarte? p, String niveau) {
    if (p == null) return;
    sortiesInit.add('  pinMode(${_pin(p)}, OUTPUT); digitalWrite(${_pin(p)}, $niveau);');
  }

  for (final s in m.sections.values) {
    if (s.type == TypeSortie.l298n) {
      out(s.in1, 'LOW');
      out(s.in2, 'LOW');
      out(s.en, 'LOW');
    } else {
      out(s.relais, s.relaisActifBas ? 'HIGH' : 'LOW');
    }
  }
  for (final liste in m.aiguillages.values) {
    for (final s in liste) {
      if (s == null) continue;
      out(s.pin, s.type == TypeSortie.relais ? (s.actifBas != s.inverse ? 'HIGH' : 'LOW') : 'LOW');
      out(s.pin2, 'LOW');
      out(s.en, 'LOW');
    }
  }
  for (final p in m.plaques.values) {
    out(p.in1, 'LOW');
    out(p.in2, 'LOW');
    out(p.en, 'LOW');
  }
  for (final v in m.relais.values) {
    for (final s in v.values) {
      out(s.pin, s.actifBas ? 'HIGH' : 'LOW');
    }
  }
  for (final s in m.lumieres.values) {
    out(s.pin, 'LOW');
    out(s.pin2, 'LOW');
    out(s.en, 'LOW');
  }
  for (final x in sortiesInit) {
    o.writeln(x);
  }
  for (final r in g.detecteurs) {
    final p = m.detecteurs[r];
    if (p != null) o.writeln('  pinMode(${_pin(p)}, INPUT_PULLUP);  // détecteur $r (actif bas)');
  }
  for (final b in boutons) {
    o.writeln('  pinMode(${_pin(b.$1)}, INPUT_PULLUP);  // bouton (vers GND)');
  }
  for (var i = 0; i < scripts.length; i++) {
    if (scripts[i].blocs.first.type == 'demarrage') o.writeln('  run$i = true;');
  }
  o.writeln('}');

  o.writeln('\nvoid loop() {');
  if (boutons.isNotEmpty) o.writeln('  gererBoutons();');
  o.writeln('  for (int i = 0; i < $nd; i++) {');
  o.writeln('    bool now = DET_PIN[i] >= 0 && digitalRead(DET_PIN[i]) == LOW;');
  o.writeln('    detMont[i] = now && !detPrev[i];');
  o.writeln('    detDesc[i] = !now && detPrev[i];');
  o.writeln('    if (detMont[i] || detDesc[i]) { Serial.print("DET "); Serial.print(i); Serial.println(now ? " 1" : " 0"); }');
  o.writeln('    det[i] = now; detPrev[i] = now;');
  o.writeln('  }');
  for (var i = 0; i < scripts.length; i++) {
    final h = scripts[i].blocs.first;
    if (h.type != 'demarrage') {
      final k = g.idxDet('${h['det']}');
      final ev = h.type == 'quand_detecteur' ? 'detMont' : 'detDesc';
      o.writeln('  if ($ev[$k] && !run$i) { run$i = true; pt$i.lc = 0; }');
    }
    o.writeln('  if (run$i) run$i = script$i(&pt$i);');
  }
  o.writeln('}');
  return CodeArduino(o.toString(), g.warn);
}
