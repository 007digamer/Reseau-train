// Éditeur du catalogue : modifier les cotes d'un type, en créer, en dupliquer.
// Les modifications vont dans catalogue_utilisateur.json (le catalogue par
// défaut embarqué n'est jamais modifié) ; « Réinitialiser » les annule.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../editor/catalogue_panel.dart';
import '../editor/dialogs.dart';
import '../editor/layout_painter.dart';
import '../logic/geometrie_rail.dart';
import '../model/catalogue.dart';
import '../model/electrique.dart';
import '../model/geometry.dart';
import '../model/prompt_rails.dart';
import '../model/track_def.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';
import 'assistant_courbe.dart';
import 'echelle_reelle_screen.dart';
import 'prompt_rails_dialog.dart';

/// Valeurs de départ d'un nouveau type (gabarits) : simples gabarits de
/// saisie, pas des cotes commerciales — le type est créé « à vérifier ».
const Map<String, dynamic> _departChamps = {
  'longueur': 200.0,
  'rayon': 400.0,
  'angle': 30.0,
  'rayon2': 600.0,
  'angle2': 15.0,
  'cote': 'gauche',
  'diametre': 300.0,
  'diametre_fosse': 330.0,
  'pas': 15.0,
  'sorties': [0, 12],
};

const _libellesChamps = {
  'longueur': ('Longueur', 'mm'),
  'rayon': ('Rayon', 'mm'),
  'angle': ('Angle', '°'),
  'rayon2': ('Rayon 2', 'mm'),
  'angle2': ('Angle 2', '°'),
  'diametre': ('Ø pont', 'mm'),
  'diametre_fosse': ('Ø fosse', 'mm'),
  'pas': ('Pas', '°'),
};

const _clesOptionnelles = ['reference', 'gamme', 'note', 'source', 'capteur', 'ecartement'];

class CatalogueEditorScreen extends StatefulWidget {
  const CatalogueEditorScreen({super.key, required this.catalogue, this.onModifie});
  final Catalogue catalogue;

  /// Appelé à chaque enregistrement (le plan ouvert se met à jour).
  final ValueChanged<Catalogue>? onModifie;

  @override
  State<CatalogueEditorScreen> createState() => _CatalogueEditorScreenState();
}

class _CatalogueEditorScreenState extends State<CatalogueEditorScreen> {
  late Catalogue _cat = widget.catalogue;
  String? _selId;
  Map<String, dynamic>? _json; // copie de travail
  bool _nouveau = false;
  bool _sale = false;
  bool _modeJson = false;
  int _revision = 0; // force la reconstruction des champs
  String _recherche = '';
  String _marque = 'Tous';
  final _brut = TextEditingController();
  String? _erreurBrut;

  @override
  void dispose() {
    _brut.dispose();
    super.dispose();
  }

  void _maj(Catalogue c) {
    setState(() => _cat = c);
    widget.onModifie?.call(c);
  }

  void _message(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<bool> _abandonOk() async {
    if (!_sale) return true;
    return confirmer(context, 'Abandonner les modifications non enregistrées ?');
  }

  Future<void> _ouvrir(String id) async {
    if (id == _selId && !_nouveau) return;
    if (!await _abandonOk()) return;
    final d = _cat.parId[id];
    if (d == null) return;
    setState(() {
      _selId = id;
      _json = jsonDecode(jsonEncode(d.json)) as Map<String, dynamic>;
      _nouveau = false;
      _sale = false;
      _modeJson = false;
      _revision++;
    });
  }

  Future<void> _creer({Map<String, dynamic>? depuis, String gabarit = 'droit'}) async {
    if (!await _abandonOk()) return;
    final Map<String, dynamic> j;
    if (depuis != null) {
      j = jsonDecode(jsonEncode(depuis)) as Map<String, dynamic>;
      j['id'] = _cat.idLibre('${depuis['id']}_copie');
      j['nom'] = '${depuis['nom'] ?? depuis['id']} (copie)';
    } else {
      j = {
        'id': _cat.idLibre('perso'),
        'nom': 'Nouveau rail',
        'marque': 'Jouef',
        'gabarit': 'droit',
        'longueur': _departChamps['longueur'],
        'connecteur': 'Jouef',
        'coeur': 'sans_objet',
        'à_vérifier': true,
        'note': 'Type créé à la main : cotes à mesurer.',
      };
      if (gabarit != 'droit') {
        j.remove('longueur');
        j['gabarit'] = gabarit;
        for (final k in kChampsGabarit[gabarit]!) {
          j[k] = _departChamps[k];
        }
        j['nom'] = gabarit == 'courbe' ? 'Nouvelle courbe' : 'Nouvel aiguillage';
        if (gabarit == 'aiguillage') j['coeur'] = 'isolant';
      }
    }
    setState(() {
      _selId = j['id'] as String;
      _json = j;
      _nouveau = true;
      _sale = true;
      _modeJson = false;
      _revision++;
    });
  }

  // ---------------------------------------------------------- V6 : outils

  void _appliquerCotes(Map<String, dynamic>? cotes) {
    if (cotes == null || cotes.isEmpty || !mounted) return;
    _modifier((j) {
      j.addAll(cotes);
      _revision++;
    });
  }

  Future<void> _nouveauType(String gabarit) async {
    final avant = _revision;
    await _creer(gabarit: gabarit);
    if (gabarit == 'courbe' && mounted && _revision != avant) await _assistant();
  }

  Future<void> _assistant() async {
    final voie = _json?['ecartement'] == 'HOe' ? kEcartementHoe : kEcartement;
    _appliquerCotes(await assistantCourbe(context, voie: voie));
  }

  Future<void> _tailleReelle({bool tracer = false}) async {
    final j = _propre();
    if (j == null) return;
    final id = _selId;
    final res = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
        builder: (_) => EchelleReelleScreen(json: j, tracer: tracer)));
    if (id == _selId) _appliquerCotes(res);
  }

  /// Nouveau type « moitié » ou « double » d'un droit ou d'une courbe.
  Future<void> _variante(double facteur) async {
    final j = _propre();
    if (j == null) return;
    final cle = j['gabarit'] == 'courbe' ? 'angle' : 'longueur';
    final v = j[cle];
    if (v is! num) return;
    if (cle == 'angle' && v * facteur > 180) {
      _message('Angle supérieur à 180°.');
      return;
    }
    final base = '${j['nom'] ?? j['id']}';
    final avant = _revision;
    await _creer(depuis: j);
    if (!mounted || _revision == avant) return;
    _modifier((x) {
      x[cle] = arrondi(v * facteur, 3);
      x['nom'] = '$base (${facteur < 1 ? '½' : '×2'})';
      x['à_vérifier'] = true;
      x.remove('reference');
      x.remove('source');
      x.remove('electrique');
      x['note'] = 'Calculé à partir de « $base » : à vérifier.';
      _revision++;
    });
  }

  Widget _outils(TrackDef apercu) {
    final p = Pal.of(context);
    final gab = _json?['gabarit'] as String?;
    final g = apercu.chemins.first.geom;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (gab == 'courbe')
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
                'Cercle : ${nombre(360 / g.angle, 1)} pièces · corde ${cordeDe(g.rayon, g.angle).toStringAsFixed(1)} mm'
                ' · flèche ${flecheDe(g.rayon, g.angle).toStringAsFixed(1)} mm (milieu de voie)',
                style: TextStyle(fontSize: 12, color: p.texteDoux)),
          ),
        Wrap(spacing: 6, runSpacing: 4, children: [
          OutlinedButton(onPressed: () => _tailleReelle(), child: const Text('Taille réelle 1:1')),
          if (gab == 'courbe') ...[
            OutlinedButton(onPressed: _assistant, child: const Text('Assistant courbe')),
            OutlinedButton(
                onPressed: () => _tailleReelle(tracer: true), child: const Text('Tracer à l\'écran')),
          ],
          if (gab == 'courbe' || gab == 'droit') ...[
            TextButton(onPressed: () => _variante(0.5), child: const Text('Créer ½')),
            TextButton(onPressed: () => _variante(2), child: const Text('Créer ×2')),
          ],
        ]),
      ]),
    );
  }

  void _modifier(void Function(Map<String, dynamic> j) f) {
    final j = _json;
    if (j == null) return;
    setState(() {
      f(j);
      _sale = true;
    });
  }

  void _texte(String cle, String v, {bool optionnel = true}) => _modifier((j) {
        final t = v.trim();
        if (t.isEmpty && optionnel) {
          j.remove(cle);
        } else {
          j[cle] = t;
        }
      });

  void _changerGabarit(String g) => _modifier((j) {
        final tous = {for (final l in kChampsGabarit.values) ...l};
        final garder = kChampsGabarit[g] ?? const [];
        for (final k in tous) {
          if (!garder.contains(k)) j.remove(k);
        }
        j.remove('nb_sorties');
        j.remove('chemins');
        j.remove('etats');
        j.remove('noms_etats');
        j['gabarit'] = g;
        for (final k in garder) {
          j.putIfAbsent(k, () => _departChamps[k]);
        }
        if (!g.startsWith('aiguillage')) j['coeur'] = 'sans_objet';
        if (g.startsWith('aiguillage') && j['coeur'] == 'sans_objet') j['coeur'] = 'isolant';
        j['à_vérifier'] = true;
        _revision++;
      });

  /// JSON nettoyé (clés optionnelles vides retirées).
  Map<String, dynamic>? _propre() {
    final j = _json;
    if (j == null) return null;
    final r = Map<String, dynamic>.of(j);
    for (final k in _clesOptionnelles) {
      final v = r[k];
      if (v == null || (v is String && v.trim().isEmpty)) r.remove(k);
    }
    return r;
  }

  (TrackDef?, String?) _valider() {
    final j = _propre();
    if (j == null) return (null, null);
    final id = '${j['id'] ?? ''}';
    if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(id)) {
      return (null, 'Identifiant : lettres, chiffres et « _ » uniquement.');
    }
    if (_nouveau && (_cat.existe(id) || _cat.defaut.containsKey(id))) {
      return (null, 'Identifiant « $id » déjà utilisé.');
    }
    try {
      return (TrackDef.fromJson(j), null);
    } on FormatException catch (e) {
      return (null, e.message);
    } catch (e) {
      return (null, '$e');
    }
  }

  Future<void> _enregistrer() async {
    if (_modeJson && !_appliquerBrut()) return;
    final (d, err) = _valider();
    if (d == null) {
      _message(err ?? 'Type invalide');
      return;
    }
    try {
      final c = await _cat.enregistrerType(_propre()!);
      _maj(c);
      setState(() {
        _selId = d.id;
        _json = jsonDecode(jsonEncode(c.parId[d.id]?.json ?? _propre())) as Map<String, dynamic>;
        _nouveau = false;
        _sale = false;
        _revision++;
      });
      _message('« ${d.nom} » enregistré');
    } on FormatException catch (e) {
      _message('Type invalide : ${e.message}');
    }
  }

  Future<void> _reinitialiserType() async {
    final id = _selId;
    if (id == null) return;
    if (!await confirmer(context, 'Revenir aux valeurs du catalogue par défaut pour « $id » ?')) {
      return;
    }
    final c = await _cat.reinitialiserType(id);
    _maj(c);
    _sale = false;
    _selId = null;
    await _ouvrir(id);
  }

  Future<void> _supprimerType() async {
    final id = _selId;
    if (id == null) return;
    if (_nouveau) {
      setState(() {
        _selId = null;
        _json = null;
        _nouveau = false;
        _sale = false;
      });
      return;
    }
    if (!await confirmer(context,
        'Supprimer le type perso « $id » ? Les plans qui l\'utilisent en gardent une copie.')) {
      return;
    }
    final c = await _cat.supprimerType(id);
    _maj(c);
    setState(() {
      _selId = null;
      _json = null;
      _sale = false;
    });
  }

  Future<void> _reinitialiserTout() async {
    if (!await confirmer(context,
        'Supprimer toutes les modifications et tous les types perso du catalogue ?')) {
      return;
    }
    final c = await _cat.reinitialiserTout();
    _maj(c);
    setState(() {
      _selId = null;
      _json = null;
      _sale = false;
      _nouveau = false;
    });
  }

  Future<void> _exporter() async {
    final ch = await Storage.exporter('catalogue_reseaux.json', _cat.exporterFusion());
    if (ch != null && mounted) _message('Catalogue exporté');
  }

  Future<void> _importer() async {
    final contenu = await Storage.importer();
    if (contenu == null) return;
    await _importerContenu(contenu);
  }

  /// V7.1.5 : rails préparés par une IA (texte collé).
  Future<void> _avecIa() async {
    if (!await _abandonOk() || !mounted) return;
    final reponse = await dialoguePromptRails(context);
    if (reponse == null) return;
    final String contenu;
    try {
      contenu = extraireJson(reponse);
      final remplaces = _cat.idsRemplaces(contenu);
      if (remplaces.isNotEmpty) {
        if (!mounted ||
            !await confirmer(context, 'Remplacer les types existants : ${remplaces.join(', ')} ?')) {
          return;
        }
      }
    } catch (e) {
      if (mounted) _message('Import impossible : $e');
      return;
    }
    await _importerContenu(contenu);
  }

  Future<void> _importerContenu(String contenu) async {
    try {
      final (c, n, erreurs) = await _cat.importer(contenu);
      _maj(c);
      if (!mounted) return;
      setState(() {
        _selId = null;
        _json = null;
        _sale = false;
        _nouveau = false;
      });
      if (erreurs.isNotEmpty) {
        afficherListe(context, '$n type(s) importé(s), ${erreurs.length} ignoré(s)', erreurs);
      } else {
        _message('$n type(s) importé(s)');
      }
    } catch (e) {
      _message('Import impossible : $e');
    }
  }

  void _basculerJson() {
    if (_modeJson) {
      if (_appliquerBrut()) setState(() => _modeJson = false);
    } else {
      _brut.text = const JsonEncoder.withIndent('  ').convert(_json);
      setState(() {
        _modeJson = true;
        _erreurBrut = null;
      });
    }
  }

  bool _appliquerBrut() {
    try {
      final v = jsonDecode(_brut.text);
      if (v is! Map) throw const FormatException('objet JSON attendu');
      final m = Map<String, dynamic>.from(v);
      if (!_nouveau && m['id'] != _selId) {
        throw const FormatException('l\'identifiant d\'un type existant ne se change pas (dupliquer)');
      }
      setState(() {
        _json = m;
        _sale = true;
        _erreurBrut = null;
        _revision++;
      });
      return true;
    } on FormatException catch (e) {
      setState(() => _erreurBrut = e.message);
      return false;
    }
  }

  // ------------------------------------------------------------ interface

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final large = MediaQuery.of(context).size.width >= 760;
    final liste = _liste(context);
    final editeur = _json == null ? _vide(context) : _editeur(context);
    return PopScope(
      canPop: !_sale,
      onPopInvokedWithResult: (fait, _) async {
        if (fait) return;
        if (await _abandonOk() && context.mounted) {
          _sale = false;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: p.fond,
        body: SafeArea(
          child: Column(children: [
            _barre(context, large),
            Divider(height: 1, color: p.bordure),
            Expanded(
              child: large
                  ? Row(children: [
                      SizedBox(width: 330, child: liste),
                      VerticalDivider(width: 1, color: p.bordure),
                      Expanded(child: editeur),
                    ])
                  : (_json == null ? liste : editeur),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _barre(BuildContext context, bool large) {
    final retourListe = !large && _json != null;
    return SizedBox(
      height: 48,
      child: Row(children: [
        IconButton(
          tooltip: 'Retour',
          onPressed: () async {
            if (retourListe) {
              if (!await _abandonOk()) return;
              setState(() {
                _json = null;
                _selId = null;
                _sale = false;
                _nouveau = false;
              });
            } else {
              Navigator.of(context).maybePop();
            }
          },
          icon: const IconeFine(Ic.retour),
        ),
        Text('Catalogue',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFamily: kPoliceTitres)),
        const Spacer(),
        PopupMenuButton<String>(
          tooltip: 'Nouveau type',
          onSelected: (v) => v == 'ia' ? _avecIa() : _nouveauType(v),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'droit', child: Text('Rail droit')),
            PopupMenuItem(value: 'courbe', child: Text('Courbe (assistant)')),
            PopupMenuItem(value: 'aiguillage', child: Text('Aiguillage')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'ia', child: Text('Avec une IA…')),
          ],
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              IconeFine(Ic.plus, taille: 16),
              SizedBox(width: 6),
              Text('Nouveau'),
            ]),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Plus',
          icon: const IconeFine(Ic.options),
          onSelected: (v) => switch (v) {
            'importer' => _importer(),
            'exporter' => _exporter(),
            'reinit' => _reinitialiserTout(),
            _ => null,
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'importer', child: Text('Importer un catalogue…')),
            const PopupMenuItem(value: 'exporter', child: Text('Exporter le catalogue complet…')),
            const PopupMenuDivider(),
            PopupMenuItem(
                value: 'reinit',
                enabled: _cat.utilisateur.isNotEmpty,
                child: const Text('Tout réinitialiser')),
          ],
        ),
        const SizedBox(width: 4),
      ]),
    );
  }

  Widget _liste(BuildContext context) {
    final p = Pal.of(context);
    final marques = <String>{for (final d in _cat.rails) d.marque}.toList()..sort();
    if (!['Tous', ...marques, 'Modifiés'].contains(_marque)) _marque = 'Tous';
    final q = _recherche.trim().toLowerCase();
    final rails = _cat.rails.where((d) {
      if (_marque == 'Modifiés' && !_cat.utilisateur.containsKey(d.id)) return false;
      if (_marque != 'Tous' && _marque != 'Modifiés' && d.marque != _marque) return false;
      if (q.isEmpty) return true;
      return '${d.nom} ${d.id} ${d.reference ?? ''} ${d.gamme ?? ''}'.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        final c = rangCategorie(a.categorie).compareTo(rangCategorie(b.categorie));
        return c != 0 ? c : a.nom.compareTo(b.nom);
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: TextField(
          style: const TextStyle(fontSize: 13),
          decoration: decoChamp(context, indice: 'Rechercher…'),
          onChanged: (v) => setState(() => _recherche = v),
        ),
      ),
      SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          children: [
            for (final m in ['Tous', ...marques, 'Modifiés'])
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ChoiceChip(
                  label: Text(m),
                  selected: _marque == m,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _marque = m),
                ),
              ),
          ],
        ),
      ),
      if (_cat.erreurs.isNotEmpty)
        InkWell(
          onTap: () => afficherListe(context, 'Entrées ignorées', _cat.erreurs),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
            child: Text('${_cat.erreurs.length} entrée(s) ignorée(s) — détails',
                style: TextStyle(fontSize: 12, color: p.attention)),
          ),
        ),
      const SizedBox(height: 4),
      Divider(height: 1, color: p.bordure),
      Expanded(
        child: ListView.builder(
          itemCount: rails.length,
          itemBuilder: (context, i) {
            final d = rails[i];
            final choisi = d.id == _selId && !_nouveau;
            return InkWell(
              onTap: () => _ouvrir(d.id),
              child: Container(
                color: choisi ? p.surfaceAlt : null,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(children: [
                  SizedBox(
                      width: 44,
                      height: 32,
                      child: CustomPaint(painter: PiecePreview(d, p))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(
                            child: Text(d.nom,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13))),
                        if (_cat.estModifie(d.id)) const Pastille('modifié'),
                        if (_cat.estPerso(d.id)) const Pastille('perso'),
                        if (d.aVerifier) Pastille('à vérifier', couleur: p.attention),
                      ]),
                      Text('${d.marque}${d.reference != null ? ' · ${d.reference}' : ''} · ${d.description}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: p.texteDoux)),
                    ]),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _vide(BuildContext context) {
    final p = Pal.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Choisir un type pour modifier ses cotes, ou « Nouveau ».\n'
          'Les modifications sont enregistrées à part du catalogue par défaut '
          'et peuvent être réinitialisées.',
          textAlign: TextAlign.center,
          style: TextStyle(color: p.texteDoux, height: 1.5),
        ),
      ),
    );
  }

  Widget _champTexte(String cle, String label,
      {bool optionnel = true, bool actif = true, int lignes = 1, String? indice}) {
    return TextFormField(
      key: ValueKey('$_selId|$_revision|$cle'),
      initialValue: '${_json?[cle] ?? ''}',
      enabled: actif,
      minLines: lignes,
      maxLines: lignes == 1 ? 1 : lignes + 3,
      style: const TextStyle(fontSize: 13),
      decoration: decoChamp(context, label: label, indice: indice),
      onChanged: (v) => _texte(cle, v, optionnel: optionnel),
    );
  }

  Widget _choix(String label, String? valeur, List<(String?, String)> options,
      ValueChanged<String?> f) {
    final p = Pal.of(context);
    return Row(children: [
      SizedBox(
          width: 110,
          child: Text(label, style: TextStyle(fontSize: 13, color: p.texteDoux))),
      Expanded(
        child: DropdownButton<String?>(
          isExpanded: true,
          isDense: true,
          value: options.any((o) => o.$1 == valeur) ? valeur : null,
          underline: Container(height: 1, color: p.bordure),
          icon: IconeFine(Ic.chevronBas, taille: 14, couleur: p.texteFaible),
          style: TextStyle(fontSize: 13, color: p.texte),
          dropdownColor: p.surface,
          items: [
            for (final o in options) DropdownMenuItem<String?>(value: o.$1, child: Text(o.$2)),
          ],
          onChanged: f,
        ),
      ),
    ]);
  }

  // ---------------------------------------------------------- V2 : points électriques
  List<Widget> _pointsElectriques(Map<String, dynamic> j) {
    final p = Pal.of(context);
    final liste = j['electrique'];
    final pts = liste is List ? liste.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : null;
    void ecrire(List<Map<String, dynamic>> l) => _modifier((x) => x['electrique'] = l);
    return [
      const SizedBox(height: 14),
      Text('Points de connexion électriques', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.texte)),
      const SizedBox(height: 2),
      Text(
          'Où brancher les fils (rails, bobines, signal de détecteur…). Position dans le repère de la '
          'pièce (mm). « Approx. » = non mesuré ; modifiable plus tard.',
          style: TextStyle(fontSize: 12, color: p.texteFaible)),
      const SizedBox(height: 6),
      if (pts == null) ...[
        Text('Points par défaut (placement approximatif) utilisés.', style: TextStyle(fontSize: 12, color: p.texteDoux)),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () {
              try {
                final d = TrackDef.fromJson(Map<String, dynamic>.from(j));
                ecrire([for (final e in d.pointsElectriques) e.toJson()]);
              } catch (e) {
                _message('Points par défaut impossibles : $e');
              }
            },
            child: const Text('Personnaliser les points'),
          ),
        ),
      ] else ...[
        for (var i = 0; i < pts.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: p.bordure),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('$_selId|$_revision|pe$i|nom'),
                    initialValue: '${pts[i]['nom'] ?? pts[i]['id']}',
                    style: const TextStyle(fontSize: 13),
                    decoration: decoChamp(context, label: 'Nom (id : ${pts[i]['id']})'),
                    onChanged: (v) {
                      pts[i]['nom'] = v;
                      ecrire(pts);
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Supprimer ce point',
                  onPressed: () {
                    pts.removeAt(i);
                    ecrire(pts);
                    setState(() => _revision++);
                  },
                  icon: IconeFine(Ic.poubelle, taille: 16, couleur: p.danger),
                ),
              ]),
              const SizedBox(height: 6),
              _choix('Rôle', '${pts[i]['role'] ?? 'autre'}', [
                for (final e in kRolesElectriques.entries) (e.key, e.value),
              ], (v) {
                if (v == null) return;
                pts[i]['role'] = v;
                if (v != 'moteur_pos') pts[i].remove('etat');
                ecrire(pts);
              }),
              const SizedBox(height: 6),
              Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                NumField(
                    key: ValueKey('$_selId|$_revision|pe$i|x'),
                    label: 'x',
                    suffixe: 'mm',
                    value: (pts[i]['x'] as num?)?.toDouble() ?? 0,
                    largeur: 90,
                    onChanged: (v) {
                      pts[i]['x'] = v ?? 0;
                      ecrire(pts);
                    }),
                NumField(
                    key: ValueKey('$_selId|$_revision|pe$i|y'),
                    label: 'y',
                    suffixe: 'mm',
                    value: (pts[i]['y'] as num?)?.toDouble() ?? 0,
                    largeur: 90,
                    onChanged: (v) {
                      pts[i]['y'] = v ?? 0;
                      ecrire(pts);
                    }),
                if (pts[i]['role'] == 'moteur_pos')
                  NumField(
                      key: ValueKey('$_selId|$_revision|pe$i|etat'),
                      label: 'Position commandée',
                      entier: true,
                      value: (pts[i]['etat'] as num?)?.toDouble() ?? 0,
                      largeur: 120,
                      onChanged: (v) {
                        pts[i]['etat'] = (v ?? 0).round();
                        ecrire(pts);
                      }),
                FilterChip(
                  label: const Text('approx.', style: TextStyle(fontSize: 12)),
                  selected: pts[i]['approx'] != false,
                  onSelected: (v) {
                    pts[i]['approx'] = v;
                    ecrire(pts);
                  },
                ),
              ]),
            ]),
          ),
        Row(children: [
          OutlinedButton.icon(
            onPressed: () {
              var n = 1;
              while (pts.any((e) => e['id'] == 'p$n')) {
                n++;
              }
              pts.add({'id': 'p$n', 'role': 'autre', 'nom': 'Point $n', 'x': 0, 'y': 0, 'approx': true});
              ecrire(pts);
              setState(() => _revision++);
            },
            icon: const IconeFine(Ic.plus, taille: 16),
            label: const Text('Ajouter un point'),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              _modifier((x) => x.remove('electrique'));
              setState(() => _revision++);
            },
            child: const Text('Revenir aux points par défaut'),
          ),
        ]),
      ],
    ];
  }

  Widget _rubrique(String t) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Text(t.toUpperCase(),
            style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w600,
                color: Pal.of(context).texteFaible)),
      );

  Widget _editeur(BuildContext context) {
    final p = Pal.of(context);
    final j = _json!;
    final (apercu, erreur) = _valider();
    final gab = j['gabarit'] as String?;
    final champs = kChampsGabarit[gab] ?? const <String>[];
    final id = _selId ?? '';
    final modifie = !_nouveau && _cat.estModifie(id);
    final perso = _nouveau || _cat.estPerso(id);
    final defaut = _cat.defaut[id];

    final formulaire = <Widget>[
      _rubrique('Identité'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        SizedBox(
            width: 220,
            child: _champTexte('id', 'Identifiant',
                optionnel: false, actif: _nouveau, indice: 'ex. jouef_droit_perso')),
        SizedBox(width: 300, child: _champTexte('nom', 'Nom', optionnel: false)),
        SizedBox(width: 160, child: _champTexte('marque', 'Marque', optionnel: false)),
        SizedBox(width: 220, child: _champTexte('gamme', 'Gamme', indice: 'ex. Hornby code 100')),
        SizedBox(
            width: 160, child: _champTexte('reference', 'Référence', indice: 'vide si inconnue')),
      ]),
      const SizedBox(height: 10),
      _choix('Catégorie', j['categorie'] as String?, [
        (null, 'automatique'),
        for (final c in kOrdreCategories) (c, kLibellesCategories[c] ?? c),
      ], (v) => _modifier((x) => v == null ? x.remove('categorie') : x['categorie'] = v)),
      const SizedBox(height: 10),
      _choix('Écartement', j['ecartement'] as String?, const [
        (null, 'HO (16,5 mm)'),
        ('HOe', 'HOe (9 mm)'),
      ], (v) => _modifier((x) => v == null ? x.remove('ecartement') : x['ecartement'] = v)),
      _rubrique('Géométrie'),
      if (gab == null)
        Text('Géométrie libre (« chemins ») : à modifier en mode JSON.',
            style: TextStyle(fontSize: 13, color: p.texteDoux))
      else ...[
        _choix('Gabarit', gab, [for (final g in kGabarits) (g, g.replaceAll('_', ' '))],
            (v) {
          if (v != null && v != gab) _changerGabarit(v);
        }),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final k in champs)
            if (_libellesChamps.containsKey(k))
              NumField(
                key: ValueKey('$_selId|$_revision|$k'),
                label: _libellesChamps[k]!.$1,
                suffixe: _libellesChamps[k]!.$2,
                immediat: true,
                decimales: 2,
                largeur: 120,
                value: (j[k] is num) ? (j[k] as num).toDouble() : null,
                onChanged: (v) => _modifier((x) => v == null ? x.remove(k) : x[k] = v),
              ),
          if (champs.contains('sorties'))
            SizedBox(
              width: 220,
              child: TextFormField(
                key: ValueKey('$_selId|$_revision|sorties'),
                initialValue: j['sorties'] is List
                    ? (j['sorties'] as List).join(', ')
                    : '${j['sorties'] ?? ''}',
                style: const TextStyle(fontSize: 13),
                decoration: decoChamp(context,
                    label: 'Voies (index)', indice: 'ex. 0, 1, 2, 12'),
                onChanged: (v) => _modifier((x) {
                  final l = lireSorties(v, null);
                  x.remove('nb_sorties');
                  if (l.isEmpty) {
                    x.remove('sorties');
                  } else {
                    x['sorties'] = l;
                  }
                }),
              ),
            ),
        ]),
        if (champs.contains('cote')) ...[
          const SizedBox(height: 10),
          _choix('Côté', (j['cote'] ?? 'gauche') as String,
              const [('gauche', 'gauche'), ('droite', 'droite')], (v) {
            if (v != null) _modifier((x) => x['cote'] = v);
          }),
        ],
        if (gab == 'plaque_tournante')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                'Voie d\'index i au cap 180° + i × pas. Ø pont = distance entre deux voies opposées.',
                style: TextStyle(fontSize: 12, color: p.texteFaible)),
          ),
      ],
      _rubrique('Électrique'),
      _choix('Connecteur', (j['connecteur'] ?? 'Jouef') as String, const [
        ('Jouef', 'Jouef'),
        ('Hornby', 'Hornby'),
        ('Melchior', 'Melchior'),
        ('Roco', 'Roco'),
        ('Universel', 'Universel'),
      ], (v) {
        if (v != null) _modifier((x) => x['connecteur'] = v);
      }),
      const SizedBox(height: 8),
      _choix('Cœur', (j['coeur'] ?? 'sans_objet') as String, const [
        ('isolant', 'plastique (isolant)'),
        ('metal', 'métallique'),
        ('sans_objet', 'sans objet'),
      ], (v) {
        if (v != null) _modifier((x) => x['coeur'] = v);
      }),
      const SizedBox(height: 8),
      _choix('Capteur', j['capteur'] as String?, const [
        (null, 'aucun'),
        ('contact', 'rail de contact'),
        ('detection', 'rail de détection'),
      ], (v) => _modifier((x) => v == null ? x.remove('capteur') : x['capteur'] = v)),
      const SizedBox(height: 4),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: j['alimentation'] == true,
        title: const Text('Rail d\'alimentation (raccordement)'),
        onChanged: (v) => _modifier((x) => v == true ? x['alimentation'] = true : x.remove('alimentation')),
      ),
      ..._pointsElectriques(j),
      _rubrique('Fiabilité'),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: j['à_vérifier'] == true,
        title: const Text('Cotes à vérifier'),
        onChanged: (v) => _modifier((x) => x['à_vérifier'] = v == true),
      ),
      const SizedBox(height: 6),
      _champTexte('note', 'Note (source manquante, mesure à faire…)', lignes: 2),
      const SizedBox(height: 10),
      _champTexte('source', 'Source des cotes / de la référence', lignes: 2),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
        child: Row(children: [
          Expanded(
            child: Text('${j['nom'] ?? id}',
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontFamily: kPoliceTitres)),
          ),
          if (_nouveau)
            const Pastille('nouveau')
          else if (modifie)
            const Pastille('modifié')
          else if (perso)
            const Pastille('perso')
          else
            const Pastille('défaut'),
          if (_sale) Pastille('non enregistré', couleur: p.attention),
          const SizedBox(width: 6),
          TextButton(
            onPressed: _basculerJson,
            child: Text(_modeJson ? 'Formulaire' : 'JSON'),
          ),
        ]),
      ),
      Container(
        height: 120,
        margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        decoration: BoxDecoration(
          color: p.canvas,
          borderRadius: BorderRadius.circular(kRayon),
          border: Border.all(color: p.bordure),
        ),
        child: apercu != null
            ? CustomPaint(painter: PiecePreview(apercu, p), size: Size.infinite)
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(erreur ?? '', style: TextStyle(color: p.danger, fontSize: 13)),
                ),
              ),
      ),
      if (apercu != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text(
              '${apercu.description} · ${apercu.connecteurs.length} extrémité(s)'
              '${apercu.aPlusieursEtats ? ' · ${apercu.etats.length} positions' : ''}',
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
        ),
      if (apercu != null && !_modeJson) _outils(apercu),
      Expanded(
        child: _modeJson
            ? Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: TextField(
                      controller: _brut,
                      expands: true,
                      maxLines: null,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                      decoration: decoChamp(context, dense: false),
                      onChanged: (_) => setState(() => _sale = true),
                    ),
                  ),
                  if (_erreurBrut != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_erreurBrut!, style: TextStyle(color: p.danger, fontSize: 12)),
                    ),
                ]),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  ...formulaire,
                  if (defaut != null && modifie) ...[
                    _rubrique('Catalogue par défaut'),
                    Text(
                      [
                        for (final k in [...champs, 'nom', 'reference', 'coeur'])
                          if (defaut[k] != null && '${defaut[k]}' != '${j[k]}') '$k : ${defaut[k]}'
                      ].join('\n').ifEmpty('Mêmes valeurs principales.'),
                      style: TextStyle(fontSize: 12, color: p.texteDoux, height: 1.5),
                    ),
                  ],
                ],
              ),
      ),
      Divider(height: 1, color: p.bordure),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.end, children: [
          if (!_nouveau)
            TextButton.icon(
                onPressed: () => _creer(depuis: _propre()),
                icon: const IconeFine(Ic.dupliquer, taille: 16),
                label: const Text('Dupliquer')),
          if (modifie)
            TextButton.icon(
                onPressed: _reinitialiserType,
                icon: const IconeFine(Ic.reinitialiser, taille: 16),
                label: const Text('Réinitialiser')),
          if (perso)
            TextButton.icon(
                onPressed: _supprimerType,
                icon: IconeFine(Ic.poubelle, taille: 16, couleur: p.danger),
                label: Text(_nouveau ? 'Abandonner' : 'Supprimer',
                    style: TextStyle(color: p.danger))),
          if (_sale && !_nouveau)
            TextButton(
                onPressed: () {
                  _sale = false;
                  final i = id;
                  _selId = null;
                  _ouvrir(i);
                },
                child: const Text('Annuler les modifications')),
          FilledButton(
            onPressed: _sale && (apercu != null || _modeJson) ? _enregistrer : null,
            child: const Text('Enregistrer'),
          ),
        ]),
      ),
    ]);
  }
}

extension on String {
  String ifEmpty(String autre) => isEmpty ? autre : this;
}
