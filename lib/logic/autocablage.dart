// V4.5 — Câblage automatique : ajoute les composants manquants et les fils pour
// les voies alimentées, aiguillages, plaques tournantes, détecteurs, lampes et
// boutons. Travaille sur une copie du plan : rien n'est modifié tant que
// l'appelant n'applique pas le résultat. Aucune dépendance à l'interface.
//
// Règles : un élément déjà commandé n'est pas touché ; un câblage manuel
// partiel est complété quand il suit le montage attendu, sinon laissé tel quel
// et signalé ; un élément n'est jamais câblé à moitié faute de broches.
import 'courant.dart';
import 'garage.dart';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import '../model/cablage.dart';
import '../model/composants.dart';
import '../model/layout.dart';
import '../model/automatismes.dart';
import 'extensions.dart';
import 'firmware.dart' show brochesNfc;
import 'reseau_electrique.dart';
import 'routage.dart' show aimanterValeur;
import 'topology.dart';

class ResultatAutocablage {
  final Cablage cablage; // câblage complet après ajout
  final List<ComposantInstance> ajoutes;
  final int filsAjoutes;
  final int filsRetires;
  final List<String> cables; // ce qui a été câblé (correspondance des broches)
  final List<String> impossibles; // ce qui reste à faire à la main
  final List<String> remarques;
  const ResultatAutocablage(this.cablage, this.ajoutes, this.filsAjoutes, this.filsRetires,
      this.cables, this.impossibles, this.remarques);

  bool get rienAFaire => ajoutes.isEmpty && filsAjoutes == 0 && filsRetires == 0;
}

const _cartes = ['arduino_uno', 'arduino_mega', 'esp32'];

const int _noir = 0xFF2C3E50, _rouge = 0xFFC0392B, _marron = 0xFF6E4B2E;
const List<int> _signaux = [0xFF2E86C1, 0xFF27AE60, 0xFFE67E22, 0xFF8E44AD, 0xFFF1C40F, 0xFF1ABC9C];

/// [toutRecabler] : retire d'abord tous les fils (les composants restent).
ResultatAutocablage autocabler(Layout l, DefResolver def, Topologie topo,
    {bool toutRecabler = false}) {
  // V5.9 : avec des cartes d'extension, une passe par carte (extensions d'abord).
  if (extensionsDe(l).isNotEmpty) return _autocablerMulti(l, def, topo, toutRecabler);
  final posee = l.cablage.composants.any((k) => k.def?.estCarte ?? false);
  final voulue = _cartes.contains(l.carteCible) ? l.carteCible : null;
  final premier = _Autocableur(l, def, topo, toutRecabler, voulue ?? 'arduino_uno').executer();
  // Sans carte imposée : Uno si tout y tient, sinon Mega.
  if (posee || voulue != null || !premier.$2) return premier.$1;
  return _Autocableur(l, def, topo, toutRecabler, 'arduino_mega').executer().$1;
}

/// V5.9 : une passe par carte d'extension (limitée à sa zone), puis la carte
/// principale pour tout le reste. Chaque passe part du résultat de la précédente.
ResultatAutocablage _autocablerMulti(Layout origine, DefResolver def, Topologie topo, bool toutRecabler) {
  final voulue = _cartes.contains(origine.carteCible) ? origine.carteCible : null;
  var courant = origine;
  final ajoutesIds = <String>{};
  final cables = <String>[], impossibles = <String>[];
  final remarques = <String>{};
  var fils = 0, retires = 0;
  var premiere = true;
  Cablage? cab;
  for (final id in [for (final k in extensionsDe(origine)) k.id, null]) {
    final a = _Autocableur(courant, def, topo, toutRecabler && premiere, voulue ?? 'arduino_mega',
        forcee: id, multi: true);
    final r = a.executer().$1;
    if (premiere) retires = r.filsRetires;
    premiere = false;
    // Un élément refusé par une carte puis câblé par la suivante n'est plus à faire.
    impossibles.removeWhere((m) {
      final i = m.indexOf(' : plus de broche');
      return i > 0 && r.cables.any((c) => c.startsWith('${m.substring(0, i)} :'));
    });
    ajoutesIds.addAll(r.ajoutes.map((k) => k.id));
    fils += r.filsAjoutes;
    cables.addAll(r.cables);
    for (final m in r.impossibles) {
      if (!impossibles.contains(m)) impossibles.add(m);
    }
    remarques.addAll(r.remarques);
    courant = a.l;
    cab = a.cab;
  }
  final fin = cab!;
  return ResultatAutocablage(
      fin,
      [for (final k in fin.composants) if (ajoutesIds.contains(k.id)) k],
      fils,
      retires,
      cables,
      impossibles,
      remarques.toList());
}

class _Autocableur {
  _Autocableur(Layout origine, this.def, this.topo, this.toutRecabler, this.typeCarte,
      {this.forcee, this.multi = false})
      : l = Layout.fromJson(origine.toJson()) {
    nbAvant = cab.fils.length;
    if (toutRecabler) cab.fils.clear();
  }

  final Layout l; // copie de travail
  final DefResolver def;
  final Topologie topo;
  final bool toutRecabler;
  final String typeCarte; // type à ajouter si aucune carte n'est posée

  /// V5.9 : [forcee] = carte d'extension câblée par cette passe (null = carte
  /// principale) ; [multi] = il existe des extensions (filtre par zone).
  final String? forcee;
  final bool multi;
  late final int nbAvant;
  late final bool Function(Borne) existe = existeBorne(l, def);

  final List<ComposantInstance> ajoutes = [];
  final List<String> cables = [], impossibles = [];
  final Set<String> remarques = {};
  int filsAjoutes = 0;
  bool manqueDeBroches = false;
  int _couleur = 0;
  int _relaisAttendus = 0;
  ComposantInstance? _carte;

  Cablage get cab => l.cablage;
  Reseau get reseau => Reseau(cab, existe: existe);
  Materiel get materiel => deduireMateriel(l, def, topo);

  // ------------------------------------------------------------ outils
  bool libre(Borne b) => !cab.fils.any((f) => f.touche(b));

  void fil(Borne a, Borne b, [int? couleur]) {
    if (a == b || cab.fils.any((f) => (f.a == a && f.b == b) || (f.a == b && f.b == a))) return;
    var n = 1;
    while (cab.fils.any((f) => f.id == 'W$n')) {
      n++;
    }
    cab.fils.add(Fil('W$n', a, b, couleur: couleur ?? _signaux[_couleur++ % _signaux.length]));
    filsAjoutes++;
  }

  ComposantInstance ajouter(String type) {
    final d = definitionComposant(type, {})!;
    var n = 1;
    while (cab.composant('K$n') != null) {
      n++;
    }
    final k = ComposantInstance(
      id: 'K$n',
      type: type,
      nom: '${d.nom.split(' ').first} ${cab.composants.where((c) => c.type == type).length + 1}',
      params: {...d.parametresDefaut}..removeWhere((k, v) => v == null),
    );
    cab.composants.add(k);
    ajoutes.add(k);
    return k;
  }

  /// Composant d'un nœud répondant à [test] : (composant, broche).
  (ComposantInstance, String)? surNoeud(Borne b, bool Function(ComposantInstance, String) test) {
    for (final x in reseau.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final k = cab.composant(x.element);
      if (k != null && test(k, x.broche)) return (k, x.broche);
    }
    return null;
  }

  // ------------------------------------------------------------ carte
  ComposantInstance? get cartePosee {
    if (forcee != null) return cab.composant(forcee!);
    final posees = [for (final k in cab.composants) if ((k.def?.estCarte ?? false) && !estExtension(k)) k];
    if (posees.isEmpty) return null;
    return posees.firstWhere((k) => k.type == l.carteCible, orElse: () => posees.first);
  }

  ComposantInstance get carte => _carte ??= cartePosee ?? ajouter(typeCarte);

  String get _typeEffectif => (_carte ?? cartePosee)?.type ?? typeCarte;

  /// Entrées analogiques (ESP32 : ADC1 seul, l'ADC2 est pris par le Wi-Fi).
  List<String> _analogiques() => switch (_typeEffectif) {
        'arduino_uno' => [for (var i = 0; i < 6; i++) 'A$i'],
        'arduino_mega' => [for (var i = 0; i < 16; i++) 'A$i'],
        'esp32' => const ['D32', 'D33', 'D34', 'D35', 'D36', 'D39'],
        _ => const [],
      };

  List<String> _preference(bool pwm) {
    List<String> d(Iterable<int> n) => [for (final i in n) 'D$i'];
    List<String> a(int n) => [for (var i = 0; i < n; i++) 'A$i'];
    switch (_typeEffectif) {
      case 'arduino_uno':
        return pwm
            ? d([5, 6, 11, 3, 9, 10]) // 9 et 10 en dernier : pris par les servos
            : [...d([4, 7, 8, 12]), ...a(6), ...d([11, 10, 9, 6, 5, 13])];
      case 'arduino_mega':
        const p = [5, 6, 7, 8, 9, 10, 11, 12, 44, 45, 46, 4];
        return pwm
            ? d([...p, 13])
            : [
                ...d([for (var i = 22; i <= 53; i++) if (!p.contains(i)) i, 14, 15, 16, 17, 18, 19]),
                ...a(16),
                ...d([...p.reversed, 13]),
              ];
      default: // ESP32 : sans les broches de démarrage ni les entrées seules
        return d([25, 26, 27, 32, 33, 18, 19, 23, 14, 16, 17]);
    }
  }

  /// Broches libres choisies : d'abord les [pwm], puis les autres ; null si la
  /// carte n'en a pas assez (rien n'est alors réservé).
  List<String>? broches(int normales, {int pwm = 0, bool analogique = false}) {
    final type = _typeEffectif;
    final k = _carte ?? cartePosee;
    final nfc = brochesNfc(type);
    final reservees = {
      0, 1, nfc.sda, nfc.scl, nfc.irq, nfc.reset,
      if (l.pontEsp32 && type == 'arduino_mega') ...[18, 19],
      ...liaisonsReservees(type),
    };
    final d = k?.def ?? definitionComposant(type, {})!;
    final prises = <String>{};
    bool dispo(String b) {
      final n = numeroBroche(type, b);
      return d.broche(b) != null &&
          n != null &&
          !reservees.contains(n) &&
          !prises.contains(b) &&
          (k == null || libre(Borne.composant(k.id, b)));
    }

    final res = <String>[];
    for (final (nombre, estPwm) in [(pwm, true), (normales, false)]) {
      var reste = nombre;
      for (final b in analogique ? _analogiques() : _preference(estPwm)) {
        if (reste == 0) break;
        if (!dispo(b)) continue;
        prises.add(b);
        res.add(b);
        reste--;
      }
      if (reste > 0) return null;
    }
    return res;
  }

  /// Broches prises par les liaisons avec les extensions (V5.9).
  Set<int> liaisonsReservees(String type) {
    final res = <int>{};
    if (!multi) return res;
    if (forcee == null) {
      for (final e in extensionsDe(l)) {
        if (liaisonDe(e) == LiaisonExt.uart) {
          final s = kSerieMega[serieDe(e)];
          if (s != null) res.addAll([s.$1, s.$2]);
        } else {
          res.addAll(type == 'arduino_mega' ? [20, 21] : [18, 19]);
        }
      }
    } else {
      final k = cab.composant(forcee!);
      if (k != null && liaisonDe(k) == LiaisonExt.i2c) res.addAll(type == 'arduino_mega' ? [20, 21] : [18, 19]);
    }
    return res;
  }

  void sansBroche(String quoi, {bool pwm = false}) {
    manqueDeBroches = true;
    final nom = definitionComposant(_typeEffectif, {})!.nom;
    impossibles.add('$quoi : plus de broche ${pwm ? 'PWM ' : ''}libre sur $nom');
  }

  Borne borneCarte(String broche) => Borne.composant(carte.id, broche);

  String nomBroche(String broche) => carte.def?.broche(broche)?.nom ?? broche;

  Borne get masse {
    final gnd = [
      for (final b in carte.def!.broches)
        if (b.type == 'gnd') Borne.composant(carte.id, b.id)
    ]..sort((a, b) => cab.filsDe(a).length.compareTo(cab.filsDe(b).length));
    return gnd.first;
  }

  bool surLaCarte(Borne b) => surNoeud(b, (k, _) => k.def?.estCarte ?? false) != null;

  /// La borne est reliée à une broche PWM de la carte.
  bool _surPwm(Borne b) =>
      surNoeud(b, (k, broche) => (k.def?.estCarte ?? false) && (k.def?.broche(broche)?.pwm ?? false)) != null;

  /// Masse du module commune avec la carte.
  void masseCommune(ComposantInstance m, String broche) {
    final b = Borne.composant(m.id, broche);
    if (!surLaCarte(b)) fil(b, masse, _noir);
  }

  // ------------------------------------------------------------ zones (V5.9)
  bool get _ext => multi && forcee != null;

  /// Zone de la carte câblée par cette passe.
  ZoneCablage? get _zone {
    final k = multi ? (_carte ?? cartePosee) : null;
    return k == null ? null : cab.zoneDe(k);
  }

  /// Zones qui ont une carte d'extension posée dedans.
  Set<String> get _zonesAvecExtension =>
      {for (final k in extensionsDe(l)) if (cab.zoneDe(k) != null) cab.zoneDe(k)!.id};

  /// Ce composant est-il à câbler par cette passe ?
  bool autorise(ComposantInstance k) {
    if (!multi || ajoutes.contains(k)) return true;
    final z = cab.zoneDe(k);
    if (_ext) return z != null && z.id == _zone?.id;
    return z == null || !_zonesAvecExtension.contains(z.id) || z.id == _zone?.id;
  }

  /// Cette section du plan est-elle à câbler par cette passe ?
  bool sectionAutorisee(String? sid) {
    if (!multi) return true;
    final zone = _zone;
    if (_ext) return sid != null && zone != null && zone.sections.contains(sid);
    if (sid == null) return true;
    final avec = _zonesAvecExtension;
    return !cab.zones.any((z) => z.sections.contains(sid) && avec.contains(z.id) && z.id != zone?.id);
  }

  bool railAutorise(String rail) => !multi || sectionAutorisee(sectionDuRail(topo, rail));

  bool empAutorise(String rail) => railAutorise(rail);

  // ------------------------------------------------------------ alimentations
  /// V5.3 : [hoe] = alimentation et modules propres au circuit HOe.
  ComposantInstance alimentation(String type, {bool hoe = false}) {
    for (final k in cab.composants) {
      if (k.type == type && _pourHoe(k) == hoe) return k;
    }
    final k = ajouter(type);
    return hoe ? _marquerHoe(k) : k;
  }

  static bool _pourHoe(ComposantInstance k) => k.params['ecartement'] == 'HOe';

  ComposantInstance _marquerHoe(ComposantInstance k) => k
    ..params['ecartement'] = 'HOe'
    ..nom = '${k.nom} HOe';

  // ------------------------------------------------------------ L298N
  static String _in1(int canal) => canal == 0 ? 'IN1' : 'IN3';
  static String _in2(int canal) => canal == 0 ? 'IN2' : 'IN4';
  static String _en(int canal) => canal == 0 ? 'ENA' : 'ENB';
  static String _outA(int canal) => canal == 0 ? 'OUT1' : 'OUT3';
  static String _outB(int canal) => canal == 0 ? 'OUT2' : 'OUT4';

  (ComposantInstance, int) canalLibre({bool hoe = false}) {
    bool vide(ComposantInstance k, int c) => [_in1(c), _in2(c), _en(c), _outA(c), _outB(c)]
        .every((b) => libre(Borne.composant(k.id, b)));
    for (final k in cab.composants) {
      if (k.type != 'l298n' || _pourHoe(k) != hoe || !autorise(k)) continue;
      for (var c = 0; c < 2; c++) {
        if (vide(k, c)) return (k, c);
      }
    }
    final m = ajouter('l298n');
    return (hoe ? _marquerHoe(m) : m, 0);
  }

  void alimenterL298(ComposantInstance m) {
    final puissance = Borne.composant(m.id, '12V'), gnd = Borne.composant(m.id, 'GND');
    if (libre(puissance) || libre(gnd)) {
      final a = alimentation('alim_12v', hoe: _pourHoe(m));
      if (libre(puissance)) fil(puissance, Borne.composant(a.id, 'P'), _rouge);
      if (libre(gnd)) fil(gnd, Borne.composant(a.id, 'M'), _noir);
    }
    masseCommune(m, 'GNDL');
  }

  /// Canal L298N entre les bornes [plus] et [moins] et la carte : neuf si les
  /// deux sont libres, complété s'il est déjà à moitié câblé.
  void cablerCanal(String quoi, List<Borne> plus, List<Borne> moins, {required bool vitesse, bool hoe = false}) {
    final p = plus.first, m = moins.first;
    ComposantInstance module;
    int canal;
    var croise = false;
    final sortieP = surNoeud(p, (k, b) => k.type == 'l298n' && b.startsWith('OUT'));
    final sortieM = surNoeud(m, (k, b) => k.type == 'l298n' && b.startsWith('OUT'));
    final existant = sortieP ?? sortieM;
    if (existant != null) {
      final n = int.parse(existant.$2.substring(3));
      module = existant.$1;
      canal = n <= 2 ? 0 : 1;
      final surA = existant.$2 == _outA(canal);
      croise = sortieP != null ? !surA : surA;
      final autre = sortieP != null ? m : p;
      if (!libre(autre) &&
          surNoeud(autre, (k, b) => k.id == module.id && (b == _outA(canal) || b == _outB(canal))) == null) {
        impossibles.add('$quoi : câblage manuel différent du montage attendu, laissé tel quel');
        return;
      }
    } else if (libre(p) && libre(m)) {
      (module, canal) = canalLibre(hoe: hoe);
    } else {
      impossibles.add('$quoi : câblage manuel différent du montage attendu, laissé tel quel');
      return;
    }

    final entrees = [_in1(canal), _in2(canal)];
    final manquantes = [for (final e in entrees) if (libre(Borne.composant(module.id, e))) e];
    if (entrees.any((e) => !manquantes.contains(e) && !surLaCarte(Borne.composant(module.id, e)))) {
      impossibles.add('$quoi : entrées de ${module.nom} reliées ailleurs que sur la carte');
      return;
    }
    final enLibre = libre(Borne.composant(module.id, _en(canal)));
    // V6.5.2 : vitesse en PWM sur IN1/IN2, cavalier EN en place (tension
    // proportionnelle). À défaut de broches PWM, PWM sur EN comme avant.
    final dejaPwm = entrees.every((e) =>
        manquantes.contains(e) || _surPwm(Borne.composant(module.id, e)));
    var parIn = vitesse && enLibre && dejaPwm;
    var pins = parIn ? broches(0, pwm: manquantes.length) : null;
    if (pins == null) {
      parIn = false;
      pins = broches(manquantes.length + (enLibre && !vitesse ? 1 : 0),
          pwm: enLibre && vitesse ? 1 : 0);
    }
    if (pins == null) {
      _annulerAjout(module);
      sansBroche(quoi, pwm: vitesse);
      return;
    }
    alimenterL298(module);
    final sorties = [_outA(canal), _outB(canal)];
    for (final b in plus) {
      if (libre(b)) fil(b, Borne.composant(module.id, sorties[croise ? 1 : 0]), _marron);
    }
    for (final b in moins) {
      if (libre(b)) fil(b, Borne.composant(module.id, sorties[croise ? 0 : 1]), _noir);
    }
    final cibles = [if (enLibre && vitesse && !parIn) _en(canal), ...manquantes, if (enLibre && !vitesse) _en(canal)];
    for (var i = 0; i < cibles.length; i++) {
      fil(Borne.composant(module.id, cibles[i]), borneCarte(pins[i]));
    }
    if (parIn) {
      remarques.add('L298N : laisser les cavaliers ENA / ENB en place (vitesse sur IN1/IN2).');
    } else if (enLibre) {
      remarques.add('L298N : retirer les cavaliers ENA / ENB des canaux reliés par EN.');
    }
    final liste = [for (var i = 0; i < cibles.length; i++) '${cibles[i]}→${nomBroche(pins[i])}'];
    cables.add('$quoi : ${module.nom} ${canal == 0 ? 'canal A' : 'canal B'}'
        '${liste.isEmpty ? '' : ' (${liste.join(', ')})'}');
  }

  /// Retire un module ajouté pour un élément finalement non câblé.
  void _annulerAjout(ComposantInstance m) {
    if (ajoutes.contains(m) && !cab.fils.any((f) => f.a.element == m.id || f.b.element == m.id)) {
      ajoutes.remove(m);
      cab.composants.remove(m);
    }
  }

  // ------------------------------------------------------------ voies
  bool _voieHoe(String rail) =>
      l.rails.any((r) => r.id == rail && def(r.defId).estHoe);

  void voies() {
    final parSection = <String, List<Alimentation>>{};
    for (final a in l.alimentations) {
      final sid = topo.sectionParAlim[a.id];
      if (sid == null) {
        if (!_ext) impossibles.add('Alimentation ${a.id} : hors de toute section');
        continue;
      }
      if (!sectionAutorisee(sid)) continue;
      parSection.putIfAbsent(sid, () => []).add(a);
    }
    Borne plus(Alimentation a) => Borne.alimentation(a.id, a.polarite == 'd' ? 'd' : 'g');
    Borne moins(Alimentation a) => Borne.alimentation(a.id, a.polarite == 'd' ? 'g' : 'd');

    // Les lignes d'abord : les voies de garage se branchent dessus.
    final garages = <String, String>{
      for (final sid in parSection.keys)
        if (ligneDeGarage(l, topo, sid) case final String ligne) sid: ligne
    };
    for (final e in parSection.entries) {
      if (garages.containsKey(e.key)) continue;
      final alims = [...e.value];
      final i = alims.indexWhere((a) => !libre(plus(a)) || !libre(moins(a)));
      if (i > 0) alims.insert(0, alims.removeAt(i));
      final premiere = alims.first;
      final quoi = 'Voie ${e.key} (${alims.map((a) => a.id).join(', ')})';
      final s = materiel.sections[e.key];
      if (s == null) {
        cablerCanal(quoi, [for (final a in alims) plus(a)], [for (final a in alims) moins(a)],
            vitesse: true, hoe: _voieHoe(premiere.pos.rail));
        continue;
      }
      // Déjà commandée : seuls les autres points d'alimentation sont reliés.
      for (final a in alims.skip(1)) {
        var relie = false;
        for (final (b, ref) in [(plus(a), plus(premiere)), (moins(a), moins(premiere))]) {
          if (!libre(b) || libre(ref)) continue;
          final cible = surNoeud(ref, (_, __) => true);
          fil(b, cible == null ? ref : Borne.composant(cible.$1.id, cible.$2), _marron);
          relie = true;
        }
        if (relie) cables.add('Point d\'alimentation ${a.id} : en parallèle sur ${premiere.id}');
      }
    }
    _relaisAttendus = garages.keys.where((sid) => materiel.sections[sid] == null).length;
    for (final e in garages.entries) {
      voieDeGarage(e.key, e.value, parSection[e.key]!);
    }
    if (!_ext && l.alimentations.isEmpty && l.rails.isNotEmpty) {
      impossibles.add('Voies : aucun point d\'alimentation sur le plan (à poser dans Conception)');
    }
  }

  /// V7 : voie de garage. Une file passe par le contact NO d'un relais (voie
  /// morte au repos), l'autre est reliée directement à la ligne [ligne].
  void voieDeGarage(String sid, String ligne, List<Alimentation> alims) {
    final quoi = 'Voie de garage $sid (relais depuis $ligne)';
    final deja = materiel.sections[sid];
    if (deja != null) {
      if (deja.type == TypeSortie.l298n) {
        remarques.add('$sid est encore câblée sur sa propre sortie L298N : « Tout recâbler » pour la passer sur relais.');
      }
      return;
    }
    final source = l.alimentations.where((a) => topo.sectionParAlim[a.id] == ligne).firstOrNull;
    if (source == null) return;
    /// Borne de la ligne : de préférence directement sur la sortie du module.
    Borne surLigne(String cote) {
      final b = Borne.alimentation(source.id, cote);
      final module = surNoeud(b, (k, x) => k.type == 'l298n' && x.startsWith('OUT'));
      return module == null ? b : Borne.composant(module.$1.id, module.$2);
    }

    final plusLigne = source.polarite == 'd' ? 'd' : 'g', moinsLigne = plusLigne == 'g' ? 'd' : 'g';
    final coupees = <Borne>[], communes = <Borne>[];
    for (final a in alims) {
      final meme = memePolarite(l, def, topo, a, source);
      final plus = a.polarite == 'd' ? 'd' : 'g', moins = plus == 'g' ? 'd' : 'g';
      coupees.add(Borne.alimentation(a.id, meme ? plus : moins));
      communes.add(Borne.alimentation(a.id, meme ? moins : plus));
    }
    if (!cablerRelais(quoi, coupees, () => surLigne(plusLigne), _marron)) return;
    for (final b in communes) {
      if (libre(b)) fil(b, surLigne(moinsLigne), _noir);
    }
    remarques.add('Voie de garage : couper au moins une file à l\'entrée (coupure) ; le relais (contact NO) rétablit cette file.');
  }

  // ------------------------------------------------------------ relais
  (ComposantInstance, int) voieLibre() {
    for (final k in cab.composants) {
      final d = k.def;
      if (d == null || d.categorie != 'relais' || !autorise(k)) continue;
      for (var i = 1; d.broche('IN$i') != null; i++) {
        if (['IN$i', 'COM$i', 'NO$i', 'NC$i'].every((b) => libre(Borne.composant(k.id, b)))) {
          return (k, i);
        }
      }
    }
    final n = _relaisAttendus >= 3 ? 4 : math.max(1, _relaisAttendus);
    return (ajouter('relais_$n'), 1);
  }

  void alimenterRelais(ComposantInstance m) {
    final vcc = Borne.composant(m.id, 'VCC');
    final esp = carte.type == 'esp32';
    if (libre(vcc)) fil(vcc, borneCarte(esp ? '3V3' : '5V'), _rouge);
    masseCommune(m, 'GND');
    if (esp) {
      remarques.add('ESP32 : VCC des relais sur 3V3 ; retirer le cavalier JD-VCC et alimenter JD-VCC en 5 V.');
    }
  }

  /// Voie de relais commandant [charges], contact alimenté par [source]. Gère
  /// une voie neuve ou déjà reliée à la charge par NO / NC. Vrai si commandée.
  bool cablerRelais(String quoi, List<Borne> charges, Borne Function() source, int couleur) {
    final deja = surNoeud(charges.first,
        (k, b) => k.def?.categorie == 'relais' && RegExp(r'^(NO|NC)\d+$').hasMatch(b));
    ComposantInstance module;
    int voie;
    String contact;
    final neuve = deja == null;
    if (deja != null) {
      module = deja.$1;
      voie = int.parse(deja.$2.substring(2));
      contact = deja.$2;
      if (!libre(Borne.composant(module.id, 'IN$voie'))) {
        impossibles.add('$quoi : IN$voie de ${module.nom} reliée ailleurs que sur la carte');
        return false;
      }
    } else if (charges.every(libre)) {
      (module, voie) = voieLibre();
      contact = 'NO$voie';
    } else {
      impossibles.add('$quoi : câblage manuel différent du montage attendu, laissé tel quel');
      return false;
    }
    final pins = broches(1);
    if (pins == null) {
      _annulerAjout(module);
      sansBroche(quoi);
      return false;
    }
    alimenterRelais(module);
    final com = Borne.composant(module.id, 'COM$voie');
    if (libre(com)) fil(com, source(), couleur);
    for (final c in charges) {
      if (libre(c)) fil(c, Borne.composant(module.id, contact), couleur);
    }
    fil(Borne.composant(module.id, 'IN$voie'), borneCarte(pins.first));
    if (neuve && _relaisAttendus > 0) _relaisAttendus--;
    cables.add('$quoi : ${module.nom} voie $voie (IN$voie→${nomBroche(pins.first)})');
    return true;
  }

  // ------------------------------------------------------------ aiguillages
  /// Bobines à câbler : rail -> état -> bornes.
  Map<String, Map<int, List<Borne>>> bobinesACabler() {
    final m = materiel;
    final res = <String, Map<int, List<Borne>>>{};
    for (final r in l.rails) {
      final d = def(r.defId);
      if (!d.estAiguillage || !railAutorise(r.id)) continue;
      final etats = <int, List<Borne>>{};
      for (final p in d.pointsElectriques) {
        final e = p.etat;
        if (p.role == 'moteur_pos' && e != null) {
          etats.putIfAbsent(e, () => []).add(Borne.rail(r.id, p.id));
        }
      }
      if (etats.isEmpty) {
        impossibles.add('Aiguillage ${r.id} : aucune bobine définie dans le catalogue');
        continue;
      }
      etats.removeWhere((e, _) {
        final c = m.aiguillages[r.id];
        final t = m.boitiers[r.id];
        return (c != null && e < c.length && c[e]?.pin != null) ||
            (t != null && e < t.length && t[e] != null);
      });
      res[r.id] = etats;
    }
    return res;
  }

  void aiguillages(Map<String, Map<int, List<Borne>>> bobines) {
    for (final e in bobines.entries) {
      final rail = e.key;
      final nouvelles = e.value.values.where((b) => b.every(libre)).length;
      if (nouvelles > 0 && broches(nouvelles) == null) {
        sansBroche('Aiguillage $rail');
        continue;
      }
      for (final etat in e.value.keys.toList()..sort()) {
        cablerRelais('Aiguillage $rail position ${etat + 1}', e.value[etat]!,
            () => Borne.composant(alimentation('alim_16vac').id, 'AC1'), kCouleurFilAc);
      }
      commun(rail);
    }
  }

  /// Commun du moteur : retour sur l'autre borne de la source alternative qui
  /// alimente les relais de cet aiguillage (rien si aucun relais en 16 V ~).
  void commun(String rail) {
    final r = l.rails.firstWhere((x) => x.id == rail);
    final points = def(r.defId).pointsElectriques;
    Borne? retour;
    for (final p in points) {
      if (p.role != 'moteur_pos') continue;
      final relais = surNoeud(Borne.rail(rail, p.id),
          (k, b) => k.def?.categorie == 'relais' && RegExp(r'^(NO|NC)\d+$').hasMatch(b));
      if (relais == null) continue;
      final source = surNoeud(Borne.composant(relais.$1.id, 'COM${relais.$2.substring(2)}'),
          (k, _) => k.type == 'alim_16vac');
      if (source == null) continue;
      retour = Borne.composant(source.$1.id, source.$2 == 'AC1' ? 'AC2' : 'AC1');
      break;
    }
    if (retour == null) return;
    for (final p in points) {
      if (p.role != 'moteur_commun') continue;
      final b = Borne.rail(rail, p.id);
      if (surNoeud(b, (k, _) => k.type == 'alim_16vac') != null) continue;
      if (libre(b)) {
        fil(b, retour, kCouleurFilAc);
      } else {
        impossibles.add('Aiguillage $rail : commun du moteur relié ailleurs, à vérifier');
      }
    }
  }

  // ------------------------------------------------------------ compléments
  /// Modules déjà commandés par la carte mais pas (entièrement) alimentés.
  void completerModules() {
    for (final k in [...cab.composants]) {
      final d = k.def;
      if (d == null || (d.categorie != 'relais' && k.type != 'l298n') || !autorise(k)) continue;
      final commande =
          d.broches.any((b) => b.type == 'logique' && surLaCarte(Borne.composant(k.id, b.id)));
      if (!commande) continue;
      if (k.type == 'l298n') {
        alimenterL298(k);
      } else {
        alimenterRelais(k);
      }
    }
    // Relais d'aiguillage commandés mais sans 16 V ~ sur leur commun.
    for (final r in l.rails) {
      final d = def(r.defId);
      if (!d.estAiguillage || !railAutorise(r.id)) continue;
      for (final p in d.pointsElectriques) {
        if (p.role != 'moteur_pos') continue;
        final relais = surNoeud(Borne.rail(r.id, p.id),
            (k, b) => k.def?.categorie == 'relais' && RegExp(r'^(NO|NC)\d+$').hasMatch(b));
        if (relais == null) continue;
        final voie = relais.$2.substring(2);
        final com = Borne.composant(relais.$1.id, 'COM$voie');
        if (libre(com) && surLaCarte(Borne.composant(relais.$1.id, 'IN$voie'))) {
          fil(com, Borne.composant(alimentation('alim_16vac').id, 'AC1'), kCouleurFilAc);
          commun(r.id);
        }
      }
    }
  }

  // ------------------------------------------------------------ plaques, détecteurs
  void plaques() {
    for (final r in l.rails) {
      final d = def(r.defId);
      if (!d.estPlaque || !railAutorise(r.id)) continue;
      final mo = d.pointsElectriques.where((p) => p.role == 'plaque_moteur').toList();
      if (mo.length < 2) {
        impossibles.add('Plaque ${r.id} : bornes moteur absentes du catalogue');
        continue;
      }
      final p = materiel.plaques[r.id];
      if (p?.in1 == null || p?.in2 == null) {
        cablerCanal('Plaque ${r.id} (moteur)', [Borne.rail(r.id, mo[0].id)],
            [Borne.rail(r.id, mo[1].id)],
            vitesse: false);
      }
      if (d.pointsElectriques.any((x) => x.role == 'plaque_entree')) {
        remarques.add('Contact d\'index de plaque non câblé : le croquis ne l\'utilise pas.');
      }
    }
  }

  void detecteurs() {
    for (final r in l.rails) {
      final d = def(r.defId);
      final signaux = d.pointsElectriques.where((p) => p.role == 'detecteur_signal');
      if (signaux.isEmpty || !railAutorise(r.id)) continue;
      var commande = materiel.detecteurs.containsKey(r.id);
      if (!commande) {
        final s = Borne.rail(r.id, signaux.first.id);
        if (!libre(s)) {
          impossibles.add('Détecteur ${r.id} : signal relié ailleurs, laissé tel quel');
          continue;
        }
        final pins = broches(1);
        if (pins == null) {
          sansBroche('Détecteur ${r.id}');
          continue;
        }
        fil(s, borneCarte(pins.first));
        cables.add('Détecteur ${r.id} : signal→${nomBroche(pins.first)}');
        commande = true;
      }
      for (final p in d.pointsElectriques) {
        if (p.role != 'detecteur_commun') continue;
        final b = Borne.rail(r.id, p.id);
        if (libre(b)) fil(b, masse, _noir);
      }
    }
  }

  // ------------------------------------------------------------ lampes, boutons
  void lampes() {
    for (final k in [...cab.composants]) {
      if (!autorise(k)) continue;
      if (k.type == 'led') {
        final a = Borne.composant(k.id, 'A'), c = Borne.composant(k.id, 'K');
        if (materiel.lumieres[k.id]?.pin == null) {
          if (!libre(a)) {
            impossibles.add('${k.nom} : câblage manuel, laissé tel quel');
            continue;
          }
          final pins = broches(1);
          if (pins == null) {
            sansBroche(k.nom);
            continue;
          }
          fil(a, borneCarte(pins.first));
          cables.add('${k.nom} : anode→${nomBroche(pins.first)}');
        }
        if (libre(c)) fil(c, masse, _noir);
      } else if (k.type == 'ampoule') {
        final b1 = Borne.composant(k.id, 'B1'), b2 = Borne.composant(k.id, 'B2');
        if (materiel.lumieres[k.id]?.pin == null &&
            !cablerRelais(k.nom, [b1],
                () => Borne.composant(alimentation('alim_12v').id, 'P'), _rouge)) {
          continue;
        }
        if (libre(b2)) fil(b2, Borne.composant(alimentation('alim_12v').id, 'M'), _noir);
      }
    }
  }

  void boutons() {
    for (final k in [...cab.composants]) {
      if (k.type != 'bouton' || !autorise(k)) continue;
      if (k.params['cible'] == null) {
        remarques.add('Boutons : choisir leur action dans le panneau du bouton.');
      }
      if (materiel.boutons.containsKey(k.id)) continue;
      final a = Borne.composant(k.id, 'A'), b = Borne.composant(k.id, 'B');
      bool aLaMasse(Borne x) =>
          surNoeud(x, (c, br) => c.def?.broche(br)?.type == 'gnd') != null;
      bool surE(Borne x) =>
          surNoeud(x, (c, br) => (c.def?.estCarte ?? false) && c.def?.broche(br)?.type == 'gpio') != null;
      Borne? signal, retour;
      if (libre(a) && libre(b)) {
        (signal, retour) = (a, b);
      } else if (libre(a) && aLaMasse(b)) {
        signal = a;
      } else if (libre(b) && aLaMasse(a)) {
        signal = b;
      } else if (libre(b) && surE(a)) {
        retour = b;
      } else if (libre(a) && surE(b)) {
        retour = a;
      } else {
        impossibles.add('${k.nom} : câblage manuel, laissé tel quel');
        continue;
      }
      if (signal != null) {
        final pins = broches(1);
        if (pins == null) {
          sansBroche(k.nom);
          continue;
        }
        fil(signal, borneCarte(pins.first));
        cables.add('${k.nom} : →${nomBroche(pins.first)}');
      }
      if (retour != null) fil(retour, masse, _noir);
    }
  }

  /// Détecteurs posés dans Conception : un composant chacun, câblé comme un bouton.
  void detecteursPoses() {
    for (final d in l.automatismes.points) {
      if (!empAutorise(d.pos.rail)) continue;
      if (d.hall) {
        capteurHall(d);
        continue;
      }
      var k = cab.composants.where((x) => x.type == 'detecteur_point' && x.params['detecteur'] == d.id).firstOrNull;
      if (k == null) {
        k = ajouter('detecteur_point');
        k.nom = d.nom;
        k.params['detecteur'] = d.id;
      }
      if (materiel.detecteurs.containsKey(d.id)) continue;
      final a = Borne.composant(k.id, 'A'), b = Borne.composant(k.id, 'B');
      bool aLaMasse(Borne x) => surNoeud(x, (c, br) => c.def?.broche(br)?.type == 'gnd') != null;
      Borne? signal, retour;
      if (libre(a) && libre(b)) {
        (signal, retour) = (a, b);
      } else if (libre(a) && aLaMasse(b)) {
        signal = a;
      } else if (libre(b) && aLaMasse(a)) {
        signal = b;
      } else {
        impossibles.add('${k.nom} : câblage manuel, laissé tel quel');
        continue;
      }
      if (signal != null) {
        final pins = broches(1);
        if (pins == null) {
          sansBroche(k.nom);
          continue;
        }
        fil(signal, borneCarte(pins.first));
        cables.add('${k.nom} : →${nomBroche(pins.first)}');
      }
      if (retour != null) fil(retour, masse, _noir);
    }
  }

  /// KY-035 : signal sur une entrée analogique, alimentation par la carte.
  void capteurHall(PointDetecteur d) {
    var k = cab.composants.where((x) => x.type == 'ky035' && x.params['detecteur'] == d.id).firstOrNull;
    if (k == null) {
      k = ajouter('ky035');
      k.nom = d.nom;
      k.params['detecteur'] = d.id;
    }
    final esp = carte.type == 'esp32';
    final signal = Borne.composant(k.id, 'S');
    if (!materiel.detecteurs.containsKey(d.id) && libre(signal)) {
      final pin = broches(1, analogique: true)?.first;
      if (pin == null) {
        manqueDeBroches = true;
        impossibles.add('${k.nom} : plus d\'entrée analogique libre');
        return;
      }
      fil(signal, borneCarte(pin));
      cables.add('${k.nom} : →${nomBroche(pin)}');
    }
    final vcc = Borne.composant(k.id, 'VCC'), gnd = Borne.composant(k.id, 'GND');
    if (libre(vcc)) fil(vcc, borneCarte(esp ? '3V3' : '5V'), _rouge);
    if (libre(gnd)) fil(gnd, masse, _noir);
  }

  // ------------------------------------------------------------ feux (V4.6)
  static const _couleursFeu = ['R', 'O', 'V'];

  /// Un composant par feu du plan, sur des broches directes si toutes tiennent,
  /// sinon sur des extensions 74HC595 (3 broches pour toute la chaîne).
  void feux() {
    final aCabler = <ComposantInstance>[];
    for (final f in l.automatismes.feux) {
      if (!empAutorise(f.pos.rail)) continue;
      var k = cab.composants
          .where((x) => x.type == 'feu_tricolore' && x.params['feu'] == f.id)
          .firstOrNull;
      if (k == null) {
        k = ajouter('feu_tricolore');
        k.nom = f.nom;
        k.params['feu'] = f.id;
      }
      aCabler.add(k);
    }
    if (aCabler.isEmpty) return;
    final manque = [
      for (final k in aCabler)
        for (final b in _couleursFeu)
          if (libre(Borne.composant(k.id, b))) Borne.composant(k.id, b)
    ];
    final extension = cab.composants.any((k) => k.type == 'ext_74hc595' && autorise(k)) || broches(manque.length) == null;
    for (final k in aCabler) {
      final voulues = [for (final b in _couleursFeu) if (libre(Borne.composant(k.id, b))) b];
      if (voulues.isNotEmpty) {
        final sources = extension ? sortiesRegistre(voulues.length) : brochesFeu(voulues.length);
        if (sources == null) {
          sansBroche(k.nom);
          continue;
        }
        for (var i = 0; i < voulues.length; i++) {
          fil(Borne.composant(k.id, voulues[i]), sources[i]);
        }
        cables.add('${k.nom} : ${extension ? 'sur extension 74HC595' : 'sur la carte'}');
      }
      final commun = Borne.composant(k.id, 'K');
      if (libre(commun)) fil(commun, masse, _noir);
    }
    remarques.add('Feux à LED : une résistance de 220 à 330 Ω par couleur si le feu n\'en a pas.');
  }

  List<Borne>? brochesFeu(int n) => broches(n)?.map(borneCarte).toList();

  /// [n] sorties libres de la chaîne de registres, en l'allongeant au besoin.
  List<Borne>? sortiesRegistre(int n) {
    final res = <Borne>[];
    for (var tour = 0; tour < 3; tour++) {
      res.clear();
      for (final k in cab.composants.where((k) => k.type == 'ext_74hc595' && autorise(k))) {
        for (var i = 0; i < 8 && res.length < n; i++) {
          final b = Borne.composant(k.id, 'Q$i');
          if (libre(b)) res.add(b);
        }
      }
      if (res.length >= n) return res;
      if (!ajouterRegistre()) return null;
    }
    return null;
  }

  bool ajouterRegistre() {
    final anciens = cab.composants.where((k) => k.type == 'ext_74hc595' && autorise(k)).toList();
    List<String>? pins;
    if (anciens.isEmpty) {
      pins = broches(3);
      if (pins == null) return false;
    }
    final r = ajouter('ext_74hc595');
    fil(Borne.composant(r.id, 'VCC'), borneCarte(carte.type == 'esp32' ? '3V3' : '5V'), _rouge);
    masseCommune(r, 'GND');
    final entrees = ['DATA', 'CLK', 'LATCH'];
    if (pins != null) {
      for (var i = 0; i < 3; i++) {
        fil(Borne.composant(r.id, entrees[i]), borneCarte(pins[i]));
      }
    } else {
      final prec = anciens.last;
      fil(Borne.composant(r.id, 'DATA'), Borne.composant(prec.id, 'DOUT'));
      fil(Borne.composant(r.id, 'CLK'), Borne.composant(prec.id, 'CLK'));
      fil(Borne.composant(r.id, 'LATCH'), Borne.composant(prec.id, 'LATCH'));
    }
    remarques.add('74HC595 : relier OE à la masse et MR au 5 V (non représentés).');
    return true;
  }

  // ------------------------------------------------------------ placement
  /// Range les composants ajoutés en colonnes à droite de tout l'existant.
  void placer() {
    final zone = _ext ? _zone : null;
    if (zone != null) {
      placerDansZone(zone);
      return;
    }
    var droite = 0.0, haut = double.infinity, bas = double.negativeInfinity;
    void inclure(double x, double y0, double y1) {
      droite = math.max(droite, x);
      haut = math.min(haut, y0);
      bas = math.max(bas, y1);
    }

    for (final s in l.support) {
      inclure(s.x + s.largeur, s.y, s.y + s.hauteur);
    }
    for (final r in l.rails) {
      inclure(r.x + 250, r.y, r.y);
    }
    for (final z in cab.zones) {
      inclure(z.x + z.largeur, z.y, z.y + z.hauteur);
    }
    for (final k in cab.composants) {
      if (!ajoutes.contains(k)) inclure(k.emprise.right, k.emprise.top, k.emprise.bottom);
    }
    if (!haut.isFinite) {
      haut = 0;
      bas = 0;
    }
    final hauteurMax = math.max(900.0, bas - haut);
    var x = droite + 160;
    for (final groupe in [
      ['carte', 'alimentation'],
      ['puissance'],
      ['relais', 'extension'],
      ['sortie', 'entree'],
    ]) {
      var y = haut, largeur = 0.0;
      for (final k in ajoutes.where((k) => groupe.contains(k.def!.categorie))) {
        final d = k.def!;
        if (y > haut && y + d.hauteur - haut > hauteurMax) {
          x += largeur + 130;
          y = haut;
          largeur = 0;
        }
        k.x = aimanterValeur(x);
        k.y = aimanterValeur(y);
        y += d.hauteur + 42;
        largeur = math.max(largeur, d.largeur);
      }
      if (largeur > 0) x += largeur + 130;
    }
  }

  /// V5.9 : range les composants ajoutés dans la zone [z], à la première place
  /// libre en balayant de haut en bas ; la zone s'agrandit vers le bas si elle est pleine.
  void placerDansZone(ZoneCablage z) {
    const pas = 20.0, marge = 14.0;
    final posees = <Rect>[];
    for (final k in cab.composants) {
      if (!ajoutes.contains(k)) posees.add(k.emprise.inflate(marge / 2));
    }
    for (final k in ajoutes) {
      final d = k.def;
      if (d == null) continue;
      final w = d.largeur, h = d.hauteur;
      bool libreEn(double x, double y) {
        final r = Rect.fromLTWH(x, y, w, h);
        return !posees.any((p) => p.overlaps(r));
      }

      double? px, py;
      var y = z.y + marge;
      while (px == null && y + h <= z.y + z.hauteur) {
        var x = z.x + marge;
        while (x + w <= z.x + z.largeur) {
          if (libreEn(x, y)) {
            px = x;
            py = y;
            break;
          }
          x += pas;
        }
        y += pas;
      }
      if (px == null || py == null) {
        // Zone pleine : sous tout ce qui s'y trouve, et la zone grandit.
        var bas = z.y + marge;
        for (final p in posees) {
          if (p.right > z.x && p.left < z.x + z.largeur && p.bottom > bas) bas = p.bottom;
        }
        px = z.x + marge;
        py = bas + marge;
        z.hauteur = math.max(z.hauteur, py + h + marge - z.y);
      }
      k.x = aimanterValeur(px);
      k.y = aimanterValeur(py);
      posees.add(k.emprise.inflate(marge / 2));
    }
  }

  // ------------------------------------------------------------ passages à niveau (V5.4)
  void passagesNiveau() {
    for (final p in l.automatismes.passages) {
      if (!empAutorise(p.pos.rail)) continue;
      var k = cab.composants.where((x) => x.type == 'passage_niveau' && x.params['passage'] == p.id).firstOrNull;
      if (k == null) {
        k = ajouter('passage_niveau');
        k.nom = p.nom;
        k.params['passage'] = p.id;
      }
      final manque = [for (final b in ['S', 'L1', 'L2']) if (libre(Borne.composant(k.id, b))) b];
      if (manque.isNotEmpty) {
        final pins = broches(manque.length);
        if (pins == null) {
          sansBroche(k.nom);
          continue;
        }
        for (var i = 0; i < manque.length; i++) {
          fil(Borne.composant(k.id, manque[i]), borneCarte(pins[i]));
        }
        cables.add('${k.nom} : sur la carte');
      }
      final vcc = Borne.composant(k.id, 'VP');
      if (libre(vcc)) fil(vcc, borneCarte(carte.type == 'esp32' ? 'VIN' : '5V'), _rouge);
      for (final b in ['GND', 'K']) {
        if (libre(Borne.composant(k.id, b))) fil(Borne.composant(k.id, b), masse, _noir);
      }
    }
    if (l.automatismes.passages.any((p) => empAutorise(p.pos.rail))) {
      remarques.add('Passage à niveau : une résistance de 220 à 330 Ω par LED ; '
          'avec deux servos, les alimenter par un 5 V séparé (masse commune).');
    }
  }

  // ------------------------------------------------------------ lecteur MP3 (V5.5)
  void lecteurMp3() {
    if (l.automatismes.sons.sortie == 'appareil' || _ext) return;
    var k = cab.composants.where((x) => x.type == 'dfplayer').firstOrNull;
    if (k == null) {
      k = ajouter('dfplayer');
      k.nom = 'Lecteur MP3';
    }
    // Mega : la réception logicielle n'existe que sur certaines broches.
    if (_typeEffectif == 'arduino_mega' && libre(Borne.composant(k.id, 'RX'))) {
      final d = (_carte ?? cartePosee)?.def ?? definitionComposant(_typeEffectif, {})!;
      for (final b in const ['D10', 'D11', 'D12', 'D13', 'D14', 'D15', 'D50', 'D51', 'D52', 'D53']) {
        if (d.broche(b) == null || !libre(borneCarte(b))) continue;
        fil(Borne.composant(k.id, 'RX'), borneCarte(b));
        break;
      }
    }
    final manque = [for (final b in ['TX', 'RX']) if (libre(Borne.composant(k.id, b))) b];
    if (manque.isNotEmpty) {
      final pins = broches(manque.length);
      if (pins == null) {
        sansBroche(k.nom);
        return;
      }
      for (var i = 0; i < manque.length; i++) {
        fil(Borne.composant(k.id, manque[i]), borneCarte(pins[i]));
      }
    }
    cables.add('${k.nom} : sur la carte');
    final vcc = Borne.composant(k.id, 'VCC');
    if (libre(vcc)) fil(vcc, borneCarte(carte.type == 'esp32' ? 'VIN' : '5V'), _rouge);
    if (libre(Borne.composant(k.id, 'GND'))) fil(Borne.composant(k.id, 'GND'), masse, _noir);
    remarques.add('Lecteur MP3 : 1 kΩ entre la broche TX de la carte et RX du lecteur ; écouteur entre SPK_1 et SPK_2 '
        '(ou une oreillette entre DAC_R et GND) ; carte microSD FAT32 avec le dossier MP3 (voir Conception → Sons).');
  }

  // ------------------------------------------------------------ exécution
  (ResultatAutocablage, bool) executer() {
    if (_ext && _zone == null) {
      remarques.add('${cab.composant(forcee!)?.nom ?? 'Extension'} : posée hors de toute zone, elle ne reçoit aucun composant '
          '(la placer dans une zone du câblage).');
    }
    voies();
    final bobines = bobinesACabler();
    _relaisAttendus = bobines.values.fold(0, (n, e) => n + e.values.where((b) => b.every(libre)).length) +
        cab.composants.where((k) => k.type == 'ampoule' && autorise(k) && libre(Borne.composant(k.id, 'B1'))).length;
    aiguillages(bobines);
    plaques();
    detecteurs();
    lampes();
    boutons();
    detecteursPoses();
    feux();
    passagesNiveau();
    lecteurMp3();
    completerModules();
    placer();
    if (cab.composants.any((k) => k.type == 'boitier_jouef')) {
      remarques.add('Boîtier Jouef : non câblé automatiquement (choix des inverseurs à la main).');
    }
    final k = _carte ?? cartePosee;
    if (filsAjoutes > 0 && k != null) {
      final n = brochesNfc(k.type);
      String nom(int x) => k.type == 'arduino_uno' && x >= 14 ? 'A${x - 14}' : '$x';
      if (!_ext) remarques.add('Broches du lecteur NFC laissées libres : ${[n.sda, n.scl, n.irq, n.reset].map(nom).join(', ')}.');
      remarques.add(multi ? 'Téléverser à nouveau le croquis sur ${k.nom}.' : 'Téléverser à nouveau le croquis sur la carte.');
    }
    final retires = toutRecabler ? nbAvant : 0;
    return (
      ResultatAutocablage(cab, ajoutes, filsAjoutes, retires, cables, impossibles, remarques.toList()),
      manqueDeBroches
    );
  }
}
