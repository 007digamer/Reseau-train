// V2 — Réseau électrique déduit du câblage : nœuds (bornes reliées par des
// fils), puis « matériel » : pour chaque section, aiguillage, plaque
// tournante, détecteur, relais et lumière, quelles broches de quelle carte
// Arduino le commandent. Sert à la validation, à la simulation et à
// l'export de code Arduino.
import '../model/cablage.dart';
import '../model/electrique.dart';
import '../model/layout.dart';
import 'topology.dart';

/// Broche physique d'une carte (numéro Arduino / GPIO).
class PinCarte {
  final String carteId;
  final String broche; // « D22 », « A0 »
  final int numero;
  final bool pwm;
  const PinCarte(this.carteId, this.broche, this.numero, this.pwm);
  @override
  String toString() => '$carteId:$broche';
}

/// Numéro Arduino d'une broche « Dn » / « An » d'une carte.
int? numeroBroche(String typeCarte, String broche) {
  final m = RegExp(r'^([DA])(\d+)$').firstMatch(broche);
  if (m == null) return null;
  final n = int.parse(m.group(2)!);
  if (m.group(1) == 'D') return n;
  return switch (typeCarte) {
    'arduino_uno' => 14 + n,
    'arduino_mega' => 54 + n,
    _ => null,
  };
}

enum TypeSortie { gpio, relais, l298n }

/// Chute de tension d'un pont en H L298N (deux transistors bipolaires en série).
const double kChuteL298n = 2.0;

/// Tension d'alimentation supposée quand aucune alimentation continue n'est
/// reconnue en amont du L298N.
const double kTensionAlimDefaut = 12;

/// Façon de mettre une charge sous tension : une broche, un relais ou une
/// sortie de pont en H.
class Sortie {
  final TypeSortie type;
  final PinCarte? pin; // gpio / relais : la broche ; l298n : INa
  final PinCarte? pin2; // l298n : INb
  final PinCarte? en; // l298n : ENx (null = strap sur la carte)
  final bool actifBas; // relais : module actif à l'état bas
  final bool inverse; // relais : charge câblée sur NC (sous tension relais relâché)
  final bool sortieHaute; // l298n : la charge est sur OUT1/OUT3 (sinon OUT2/OUT4)
  const Sortie(this.type,
      {this.pin,
      this.pin2,
      this.en,
      this.actifBas = false,
      this.inverse = false,
      this.sortieHaute = true});
}

/// Alimentation d'une section par un canal L298N (vitesse + sens) ou un relais.
class SourceSection {
  final String sectionId;
  final String alimId;
  final TypeSortie type; // l298n | relais
  final PinCarte? in1, in2, en; // l298n
  final PinCarte? relais; // relais (marche/arrêt)
  final bool relaisActifBas;
  /// l298n : en marche avant (polarité dessinée), IN1/IN2 valent
  /// (avantIn1, !avantIn1).
  final bool avantIn1;

  /// Tension (V) de l'alimentation continue reliée au L298N, null si inconnue.
  final double? tensionAlim;
  const SourceSection(this.sectionId, this.alimId, this.type,
      {this.tensionAlim,
      this.in1,
      this.in2,
      this.en,
      this.relais,
      this.relaisActifBas = false,
      this.avantIn1 = true});
}

class MoteurPlaque {
  final String railId;
  final PinCarte? in1, in2, en;
  final int nbEtats;
  final int msParPas;
  const MoteurPlaque(this.railId, this.in1, this.in2, this.en, this.nbEtats, this.msParPas);
}

/// Inverseur de boîtier Jouef relié à un moteur d'aiguillage : [position] 0 = A, 1 = B.
class ToucheBoitier {
  final String boitierId;
  final int toggle; // 1..n
  final int position;
  const ToucheBoitier(this.boitierId, this.toggle, this.position);
}

/// V4.6 : sortie d'un feu — broche directe, ou bit [bit] du registre n°
/// [registre] de la chaîne 74HC595.
class SortieSignal {
  final PinCarte? pin;
  final int registre, bit;
  const SortieSignal.directe(PinCarte this.pin)
      : registre = -1,
        bit = -1;
  const SortieSignal.registre(this.registre, this.bit) : pin = null;
}

/// Chaîne de registres à décalage : trois broches de la carte, [taille] boîtiers.
class ChaineRegistres {
  final PinCarte data, clk, latch;
  final List<String> composants;
  const ChaineRegistres(this.data, this.clk, this.latch, this.composants);
}

/// V5.4 : sorties d'un passage à niveau.
class SortiePassage {
  final PinCarte? servo, led1, led2;
  const SortiePassage(this.servo, this.led1, this.led2);
}

class Materiel {
  /// V5.5 : lecteur MP3 : broche de la carte vers RX du lecteur, et depuis son TX.
  PinCarte? dfTx, dfRx;
  final Map<String, SortiePassage> passages = {};
  /// V4.6 : feu (id du plan) -> sorties rouge, orange, vert.
  final Map<String, List<SortieSignal?>> feux = {};
  ChaineRegistres? registres;
  /// Aiguillage -> état -> inverseur de boîtier Jouef qui l'alimente (16 V ~).
  final Map<String, List<ToucheBoitier?>> boitiers = {};
  final Map<String, SourceSection> sections = {}; // par id de section
  final Map<String, List<Sortie?>> aiguillages = {}; // rail -> état -> commande
  final Map<String, MoteurPlaque> plaques = {};
  final Map<String, PinCarte> detecteurs = {}; // rail détecteur -> broche
  final Set<String> detecteursHall = {}; // lus en analogique (KY-035)
  final Map<String, Map<int, Sortie>> relais = {}; // composant -> voie -> commande
  final Map<String, Sortie> lumieres = {}; // composant -> commande
  /// Voies de relais (« composant/voie ») qui n'existent que pour donner une
  /// impulsion à une bobine d'aiguillage : jamais commandées à la main.
  final Set<String> voiesAiguillage = {};
  final Map<String, PinCarte> boutons = {}; // bouton physique -> entrée
  final List<String> problemes = [];
  final Set<String> cartesUtilisees = {};
}

class Reseau {
  final Cablage cablage;
  final Map<String, int> _net = {};
  final Map<int, List<Borne>> _membres = {};

  Reseau(this.cablage, {required bool Function(Borne) existe}) {
    final p = <String, String>{};
    String find(String x) {
      var r = x;
      while ((p[r] ?? r) != r) {
        r = p[r]!;
      }
      var y = x;
      while ((p[y] ?? y) != y) {
        final n = p[y]!;
        p[y] = r;
        y = n;
      }
      return r;
    }

    void unir(String a, String b) {
      final ra = find(a), rb = find(b);
      if (ra != rb) p[ra] = rb;
    }

    final tous = <Borne>[];
    for (final c in cablage.composants) {
      final d = c.def;
      if (d == null) continue;
      String? premiereMasse;
      for (final b in d.broches) {
        final bo = Borne.composant(c.id, b.id);
        tous.add(bo);
        p.putIfAbsent(bo.cle, () => bo.cle);
        // Les masses d'un même composant sont reliées entre elles.
        if (b.type == 'gnd') {
          if (premiereMasse == null) {
            premiereMasse = bo.cle;
          } else {
            unir(premiereMasse, bo.cle);
          }
        }
      }
    }
    final vus = <String>{};
    for (final f in cablage.fils) {
      if (!existe(f.a) || !existe(f.b)) continue;
      for (final b in [f.a, f.b]) {
        if (vus.add(b.cle)) tous.add(b);
        p.putIfAbsent(b.cle, () => b.cle);
      }
      unir(f.a.cle, f.b.cle);
    }
    final ids = <String, int>{};
    for (final b in tous) {
      final r = find(b.cle);
      final id = ids.putIfAbsent(r, () => ids.length);
      if (_net.containsKey(b.cle)) continue;
      _net[b.cle] = id;
      _membres.putIfAbsent(id, () => []).add(b);
    }
  }

  int? net(Borne b) => _net[b.cle];
  List<Borne> membres(Borne b) {
    final n = _net[b.cle];
    return n == null ? const [] : (_membres[n] ?? const []);
  }

  /// Nombre de fils branchés sur une borne.
  int nbFils(Borne b) => cablage.filsDe(b).length;
}

/// Une borne existe-t-elle dans ce plan ?
bool Function(Borne) existeBorne(Layout l, DefResolver def) {
  return (Borne b) {
    switch (b.genre) {
      case GenreBorne.composant:
        final c = l.cablage.composant(b.element);
        return c?.def?.broche(b.broche) != null;
      case GenreBorne.rail:
        for (final r in l.rails) {
          if (r.id == b.element) return def(r.defId).pointElectrique(b.broche) != null;
        }
        return false;
      case GenreBorne.alimentation:
        return l.alimentations.any((a) => a.id == b.element) &&
            (b.broche == 'g' || b.broche == 'd');
    }
  };
}

class _Ctx {
  _Ctx(this.l, this.def, this.topo, this.res, this.carte);
  final Layout l;
  final DefResolver def;
  final Topologie topo;
  final Reseau res;
  final String? carte; // carte cible : seules ses broches comptent
  final Materiel m = Materiel();

  ComposantInstance? comp(String id) => l.cablage.composant(id);

  PinCarte? gpioDe(Borne b) {
    for (final x in res.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      final d = c?.def;
      if (c == null || d == null || !d.estCarte) continue;
      final br = d.broche(x.broche);
      if (br == null || br.type != 'gpio') continue;
      if (carte != null && c.id != carte) continue;
      final n = numeroBroche(c.type, x.broche);
      if (n == null) continue;
      m.cartesUtilisees.add(c.id);
      return PinCarte(c.id, x.broche, n, br.pwm);
    }
    return null;
  }

  bool _aLaMasse(Borne b) => res.membres(b).any((x) =>
      x.genre == GenreBorne.composant &&
      comp(x.element)?.def?.broche(x.broche)?.type == 'gnd');

  PinCarte? gpioDeBroche(String compId, String broche) =>
      gpioDe(Borne.composant(compId, broche));

  /// Voie de relais (« composant/voie ») dont un contact NO/NC touche ce nœud.
  String? voieRelaisDuNet(Borne b) {
    for (final x in res.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      if (c?.def?.categorie != 'relais') continue;
      final mm = RegExp(r'^(NO|NC)(\d+)$').firstMatch(x.broche);
      if (mm != null) return '${c!.id}/${mm.group(2)}';
    }
    return null;
  }

  /// Sortie qui pilote les bornes d'un nœud (relais, pont en H, broche).
  Sortie? commandeDuNet(Borne b) {
    // 1. Contact de relais : NO (sous tension si relais collé) / NC.
    for (final x in res.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      final d = c?.def;
      if (c == null || d == null || d.categorie != 'relais') continue;
      final mm = RegExp(r'^(NO|NC)(\d+)$').firstMatch(x.broche);
      if (mm == null) continue;
      final pin = gpioDeBroche(c.id, 'IN${mm.group(2)}');
      if (pin == null) continue;
      return Sortie(TypeSortie.relais,
          pin: pin,
          actifBas: c.params['actif_bas'] != false,
          inverse: mm.group(1) == 'NC');
    }
    // 2. Sortie de L298N.
    for (final x in res.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      if (c == null || c.type != 'l298n') continue;
      final mm = RegExp(r'^OUT([1-4])$').firstMatch(x.broche);
      if (mm == null) continue;
      final k = int.parse(mm.group(1)!);
      final a = k <= 2 ? 'IN1' : 'IN3', bb = k <= 2 ? 'IN2' : 'IN4';
      final en = k <= 2 ? 'ENA' : 'ENB';
      return Sortie(TypeSortie.l298n,
          pin: gpioDeBroche(c.id, a),
          pin2: gpioDeBroche(c.id, bb),
          en: gpioDeBroche(c.id, en),
          sortieHaute: k == 1 || k == 3);
    }
    // 3. Broche numérique directe (LED…).
    final g = gpioDe(b);
    if (g != null) return Sortie(TypeSortie.gpio, pin: g);
    return null;
  }

  /// Inverseur de boîtier Jouef relié à la borne [b] ; null s'il n'y en a pas ou
  /// si le commun du boîtier n'est pas relié à l'alimentation alternative.
  ToucheBoitier? boitierDuNet(Borne b) {
    for (final x in res.membres(b)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      if (c == null || c.type != 'boitier_jouef') continue;
      final mm = RegExp(r'^T(\d+)([AB])$').firstMatch(x.broche);
      if (mm == null) continue;
      final alimente = res.membres(Borne.composant(c.id, 'COM')).any((y) =>
          y.genre == GenreBorne.composant && comp(y.element)?.type == 'alim_16vac');
      if (!alimente) {
        m.problemes.add('${c.nom} : le commun n\'est pas relié à l\'alimentation 16 V alternatif');
        return null;
      }
      return ToucheBoitier(c.id, int.parse(mm.group(1)!), mm.group(2) == 'A' ? 0 : 1);
    }
    return null;
  }

  /// Tension réglée sur l'alimentation continue branchée sur « +12V » du L298N.
  double? tensionAlimentationL298(String compId) {
    for (final x in res.membres(Borne.composant(compId, '12V'))) {
      if (x.genre != GenreBorne.composant) continue;
      final k = comp(x.element);
      if (k == null || k.type != 'alim_12v') continue;
      final t = k.params['tension'];
      if (t is num) return t.toDouble();
    }
    return null;
  }

  /// Canal de L298N relié à une paire de bornes (g, d) ; true = la borne
  /// [plus] est sur OUT1/OUT3.
  ({PinCarte? in1, PinCarte? in2, PinCarte? en, bool avantIn1, double? tension})? canalL298(
      Borne plus, Borne moins) {
    for (final x in res.membres(plus)) {
      if (x.genre != GenreBorne.composant) continue;
      final c = comp(x.element);
      if (c == null || c.type != 'l298n') continue;
      final mm = RegExp(r'^OUT([1-4])$').firstMatch(x.broche);
      if (mm == null) continue;
      final k = int.parse(mm.group(1)!);
      final a = k <= 2 ? 'IN1' : 'IN3', bb = k <= 2 ? 'IN2' : 'IN4';
      final en = k <= 2 ? 'ENA' : 'ENB';
      return (
        in1: gpioDeBroche(c.id, a),
        in2: gpioDeBroche(c.id, bb),
        en: gpioDeBroche(c.id, en),
        avantIn1: k == 1 || k == 3,
        tension: tensionAlimentationL298(c.id),
      );
    }
    return null;
  }

  void construire() {
    // Sections.
    for (final a in l.alimentations) {
      final sid = topo.sectionParAlim[a.id];
      if (sid == null || m.sections.containsKey(sid)) continue;
      final plus = Borne.alimentation(a.id, a.polarite == 'd' ? 'd' : 'g');
      final moins = Borne.alimentation(a.id, a.polarite == 'd' ? 'g' : 'd');
      // V7 : une file passant par un contact de relais l'emporte (voie de garage :
      // l'autre file est en parallèle de la ligne, donc sur le L298N).
      final cm = [plus, moins].map(commandeDuNet).where((x) => x?.type == TypeSortie.relais).firstOrNull;
      final cl = cm == null ? canalL298(plus, moins) : null;
      if (cl != null) {
        if (cl.in1 == null || cl.in2 == null) {
          m.problemes.add('Alimentation ${a.id} : IN1/IN2 du L298N non reliées à la carte');
          continue;
        }
        m.sections[sid] = SourceSection(sid, a.id, TypeSortie.l298n,
            in1: cl.in1, in2: cl.in2, en: cl.en, avantIn1: cl.avantIn1,
            tensionAlim: cl.tension);
        continue;
      }
      if (cm != null) {
        m.sections[sid] = SourceSection(sid, a.id, TypeSortie.relais,
            relais: cm.pin, relaisActifBas: cm.actifBas);
      }
    }
    // Aiguillages, plaques, détecteurs.
    for (final r in l.rails) {
      final d = def(r.defId);
      if (d.estAiguillage) {
        final liste = <Sortie?>[];
        final touches = <ToucheBoitier?>[];
        for (var e = 0; e < d.etats.length; e++) {
          PointElectrique? pt;
          for (final p in d.pointsElectriques) {
            if (p.role == 'moteur_pos' && p.etat == e) pt = p;
          }
          liste.add(pt == null ? null : commandeDuNet(Borne.rail(r.id, pt.id)));
          touches.add(pt == null ? null : boitierDuNet(Borne.rail(r.id, pt.id)));
          final voie = pt == null ? null : voieRelaisDuNet(Borne.rail(r.id, pt.id));
          if (voie != null) m.voiesAiguillage.add(voie);
        }
        if (liste.any((c) => c != null)) m.aiguillages[r.id] = liste;
        if (touches.any((c) => c != null)) m.boitiers[r.id] = touches;
      }
      if (d.estPlaque) {
        final mo = d.pointsElectriques.where((p) => p.role == 'plaque_moteur').toList();
        if (mo.length >= 2) {
          final cl = canalL298(Borne.rail(r.id, mo[0].id), Borne.rail(r.id, mo[1].id));
          if (cl != null) {
            final ms = r.params['ms_par_pas'];
            m.plaques[r.id] = MoteurPlaque(r.id, cl.in1, cl.in2, cl.en, d.etats.length,
                ms is num ? ms.toInt() : 1500);
          }
        }
      }
      for (final p in d.pointsElectriques) {
        if (p.role != 'detecteur_signal') continue;
        final g = gpioDe(Borne.rail(r.id, p.id));
        if (g != null) m.detecteurs[r.id] = g;
      }
    }
    // Registres à décalage : le premier a ses trois entrées sur la carte, les
    // suivants reçoivent DATA du DOUT précédent.
    final puces = [for (final c in l.cablage.composants) if (c.type == 'ext_74hc595') c];
    for (final c in puces) {
      final data = gpioDeBroche(c.id, 'DATA'), clk = gpioDeBroche(c.id, 'CLK'), latch = gpioDeBroche(c.id, 'LATCH');
      if (data == null || clk == null || latch == null) continue;
      final chaine = [c.id];
      var courant = c.id;
      while (true) {
        String? suivant;
        for (final x in res.membres(Borne.composant(courant, 'DOUT'))) {
          if (x.genre == GenreBorne.composant && x.broche == 'DATA' && !chaine.contains(x.element)) {
            suivant = x.element;
          }
        }
        if (suivant == null) break;
        chaine.add(suivant);
        courant = suivant;
      }
      m.registres = ChaineRegistres(data, clk, latch, chaine);
      break;
    }
    // Feux de signalisation.
    for (final c in l.cablage.composants) {
      if (c.type != 'feu_tricolore') continue;
      final feu = c.params['feu'];
      if (feu is! String || l.automatismes.feu(feu) == null) continue;
      SortieSignal? sortie(String broche) {
        final b = Borne.composant(c.id, broche);
        for (final x in res.membres(b)) {
          if (x.genre != GenreBorne.composant) continue;
          final mm = RegExp(r'^Q([0-7])$').firstMatch(x.broche);
          final i = m.registres?.composants.indexOf(x.element) ?? -1;
          if (mm != null && i >= 0) return SortieSignal.registre(i, int.parse(mm.group(1)!));
        }
        final g = gpioDe(b);
        return g == null ? null : SortieSignal.directe(g);
      }

      final s = [sortie('R'), sortie('O'), sortie('V')];
      if (s.any((x) => x != null)) m.feux[feu] = s;
    }
    // Passages à niveau.
    for (final c in l.cablage.composants) {
      if (c.type != 'passage_niveau') continue;
      final id = c.params['passage'];
      if (id is! String || l.automatismes.passage(id) == null) continue;
      final s = SortiePassage(gpioDeBroche(c.id, 'S'), gpioDeBroche(c.id, 'L1'), gpioDeBroche(c.id, 'L2'));
      if (s.servo != null || s.led1 != null || s.led2 != null) m.passages[id] = s;
    }
    // Lecteur MP3.
    for (final c in l.cablage.composants) {
      if (c.type != 'dfplayer') continue;
      final tx = gpioDeBroche(c.id, 'TX'), rx = gpioDeBroche(c.id, 'RX');
      if (tx != null && rx != null) {
        m.dfTx = tx;
        m.dfRx = rx;
      }
    }
    // Relais et lumières.
    for (final c in l.cablage.composants) {
      final d = c.def;
      if (d == null) continue;
      if (d.categorie == 'relais') {
        final voies = <int, Sortie>{};
        for (final b in d.broches) {
          final mm = RegExp(r'^IN(\d+)$').firstMatch(b.id);
          if (mm == null) continue;
          final pin = gpioDeBroche(c.id, b.id);
          if (pin != null) {
            voies[int.parse(mm.group(1)!)] =
                Sortie(TypeSortie.relais, pin: pin, actifBas: c.params['actif_bas'] != false);
          }
        }
        if (voies.isNotEmpty) m.relais[c.id] = voies;
      }
      if (c.type == 'bouton') {
        // Une borne sur une E/S, l'autre à la masse (actif à l'état bas).
        final a = Borne.composant(c.id, 'A'), b = Borne.composant(c.id, 'B');
        if (res.net(a) != res.net(b)) {
          for (final (x, y) in [(a, b), (b, a)]) {
            if (!_aLaMasse(y)) continue;
            final pin = gpioDe(x);
            if (pin != null) {
              m.boutons[c.id] = pin;
              break;
            }
          }
        }
      }
      if (c.type == 'detecteur_point') {
        final id = c.params['detecteur'];
        final a = Borne.composant(c.id, 'A'), b = Borne.composant(c.id, 'B');
        if (id is String && l.automatismes.point(id) != null && res.net(a) != res.net(b)) {
          for (final (x, y) in [(a, b), (b, a)]) {
            if (!_aLaMasse(y)) continue;
            final pin = gpioDe(x);
            if (pin != null) {
              m.detecteurs[id] = pin;
              break;
            }
          }
        }
      }
      if (c.type == 'ky035') {
        final id = c.params['detecteur'];
        if (id is String && l.automatismes.point(id) != null) {
          final pin = gpioDe(Borne.composant(c.id, 'S'));
          if (pin != null) {
            m.detecteurs[id] = pin;
            m.detecteursHall.add(id);
          }
        }
      }
      if (c.type == 'led' || c.type == 'ampoule') {
        final borne = Borne.composant(c.id, c.type == 'led' ? 'A' : 'B1');
        final cm = commandeDuNet(borne);
        if (cm != null) m.lumieres[c.id] = cm;
      }
    }
  }
}

/// Déduit le matériel commandable du câblage. [carte] : id de la carte cible
/// (null = n'importe laquelle).
Materiel deduireMateriel(Layout l, DefResolver def, Topologie topo, {String? carte}) {
  final res = Reseau(l.cablage, existe: existeBorne(l, def));
  final ctx = _Ctx(l, def, topo, res, carte);
  ctx.construire();
  return ctx.m;
}

/// Actions possibles d'un bouton physique : clé « aig:R5 », « rel:K4/1 » ou
/// « lum:K6 » et libellé. Pour un aiguillage, params['etat'] choisit la
/// position demandée.
List<(String, String)> ciblesBouton(Layout l, DefResolver def) => [
      for (final r in l.rails)
        if (def(r.defId).estAiguillage) ('aig:${r.id}', 'Aiguillage ${r.id}'),
      for (final c in l.cablage.composants)
        if (c.def?.categorie == 'relais')
          for (final b in c.def!.broches)
            if (b.id.startsWith('IN'))
              ('rel:${c.id}/${b.id.substring(2)}', '${c.nom} voie ${b.id.substring(2)} (bascule)'),
      for (final c in l.cablage.composants)
        if (c.type == 'led' || c.type == 'ampoule') ('lum:${c.id}', '${c.nom} (bascule)'),
    ];

/// Tension (V) présente sur les rails d'une section pour une consigne [pct],
/// plafonnée à [railMax]. L298N : (alimentation − chute) × rapport cyclique ;
/// avec une tension de [demarrage], 1 % donne cette tension et 100 % le maximum.
/// Relais : tout ou rien, tension de l'alimentation.
double tensionRailV(SourceSection? s, double pct, {double railMax = 12, double demarrage = 0}) {
  if (pct <= 0) return 0;
  final v = s?.tensionAlim ?? kTensionAlimDefaut;
  if (s?.type == TypeSortie.relais) return v > railMax ? railMax : v;
  final plein = (v - kChuteL298n).clamp(0, double.infinity).toDouble();
  final p = pct.clamp(0, 100).toDouble();
  if (demarrage > 0) {
    final haut = plein < railMax ? plein : railMax;
    final bas = demarrage < haut ? demarrage : haut;
    return bas + (haut - bas) * (p < 1 ? 0 : p - 1) / 99;
  }
  final brut = plein * p / 100;
  return brut > railMax ? railMax : brut;
}

/// Rapport cyclique (%) correspondant à la tension de démarrage.
int pctMinSection(SourceSection s, double railMax, double demarrage) {
  final plein = (s.tensionAlim ?? kTensionAlimDefaut) - kChuteL298n;
  if (plein <= 0 || demarrage <= 0) return 0;
  return (demarrage / plein * 100).round().clamp(0, pctMaxSection(s, railMax));
}

/// Consigne maximale (%) pour que la tension de rail reste ≤ [railMax].
int pctMaxSection(SourceSection s, double railMax) {
  final plein = ((s.tensionAlim ?? kTensionAlimDefaut) - kChuteL298n);
  if (plein <= 0 || plein <= railMax) return 100;
  return (railMax / plein * 100).floor().clamp(0, 100);
}
