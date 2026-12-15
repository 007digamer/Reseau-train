// Fiche d'un tag NFC : lecture façon encyclopédie, modification sur place,
// enregistrement automatique.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../model/fiche.dart';
import '../model/trains.dart';
import '../services/fiches.dart';
import '../services/image_web.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'carnet_ui.dart';

/// État d'une fiche ouverte, partagé avec l'onglet NFC.
class SuiviFiche {
  SuiviFiche(this.uid);
  final String uid;
  bool edition = false;

  /// Autre tag posé pendant que cette fiche est ouverte.
  final ValueNotifier<String?> autre = ValueNotifier(null);
}

const List<String> _libellesProposes = ['Type', 'Marque', 'Référence', 'Époque', 'Compagnie', 'Acquis le'];

class FichePage extends StatefulWidget {
  const FichePage({super.key, required this.c, required this.depot, required this.suivi, required this.onOuvrirAutre});
  final EditorController c;
  final DepotFiches depot;
  final SuiviFiche suivi;
  final ValueChanged<String> onOuvrirAutre;

  @override
  State<FichePage> createState() => _FichePageState();
}

class _FichePageState extends State<FichePage> with WidgetsBindingObserver {
  FicheTag? _fiche;
  bool _existe = false; // déjà enregistrée
  bool _sale = false; // modifications non écrites
  Timer? _minuterie;
  String? _erreur;

  EditorController get c => widget.c;
  String get uid => widget.suivi.uid;
  bool get _edition => widget.suivi.edition;
  set _edition(bool v) => widget.suivi.edition = v;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _charger();
  }

  Future<void> _charger() async {
    FicheTag? f;
    try {
      f = await widget.depot.lire(uid);
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Lecture impossible : $e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _existe = f != null;
      // Tag inconnu : page vierge (titre repris d'un ancien nom de tag).
      _fiche = f ?? FicheTag(uid, titre: _tag?.nom ?? '');
      _edition = f == null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _enregistrer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minuterie?.cancel();
    _enregistrer();
    super.dispose();
  }

  void _modifie([VoidCallback? f]) {
    setState(() => f?.call());
    _sale = true;
    _minuterie?.cancel();
    _minuterie = Timer(const Duration(milliseconds: 700), _enregistrer);
  }

  Future<void> _enregistrer() async {
    final f = _fiche;
    if (f == null || !_sale) return;
    if (f.vide && !_existe) return; // page laissée vierge : rien à créer
    _sale = false;
    _existe = true;
    f.modifie = DateTime.now();
    try {
      await widget.depot.sauver(f);
    } catch (e) {
      _sale = true;
      _message('Échec de l\'enregistrement : $e');
    }
  }

  void _message(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  // --- Train associé (enregistré dans le réseau ouvert) ---
  TagNfc? get _tag => c.layout.tags.where((t) => t.uid == uid).firstOrNull;

  void _associer(String? choix) {
    c.appliquer(() {
      var tag = _tag;
      if (tag == null) {
        tag = TagNfc(uid);
        c.layout.tags.add(tag);
      }
      tag.nom = _fiche?.titre.trim() ?? tag.nom;
      for (final t in c.layout.trains) {
        if (t.tagNfc == uid) t.tagNfc = null;
      }
      var id = choix;
      if (id == '+') {
        var n = 1;
        while (c.layout.trains.any((t) => t.id == 'T$n')) {
          n++;
        }
        id = 'T$n';
        c.layout.trains.add(TrainSimple(id, nom: tag.nom.isEmpty ? 'Train $n' : tag.nom));
      }
      tag.trainId = id;
      for (final t in c.layout.trains) {
        if (t.id == id) t.tagNfc = uid;
      }
    });
    setState(() {});
  }

  /// V5 : place le train de ce tag (créé au besoin) sur le plan.
  void _placerTrain() {
    var id = _tag?.trainId;
    if (!c.layout.trains.any((t) => t.id == id)) {
      _associer('+');
      id = _tag?.trainId;
    }
    Navigator.of(context).pop();
    c.placement.value = null; // redemande même si ce train était déjà choisi
    c.placement.value = id;
  }

  Widget _choixTrain(Pal p) {
    final actuel = c.layout.trains.where((t) => t.id == _tag?.trainId).firstOrNull;
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('Train du réseau : ', style: TextStyle(fontSize: 13, color: p.texteDoux)),
      DropdownButton<String>(
        value: actuel?.id ?? '',
        isDense: true,
        items: [
          const DropdownMenuItem(value: '', child: Text('Aucun')),
          for (final t in c.layout.trains) DropdownMenuItem(value: t.id, child: Text('${t.id} — ${t.nom}')),
          const DropdownMenuItem(value: '+', child: Text('Créer un train')),
        ],
        onChanged: (v) => _associer(v == '' ? null : v),
      ),
      const SizedBox(width: 8),
      TextButton.icon(
        key: const ValueKey('placer-train'),
        onPressed: _placerTrain,
        icon: const Icon(Icons.add_location_alt_outlined, size: 18),
        label: const Text('Placer sur un rail'),
      ),
    ]);
  }

  // --- Images et liens ---
  Future<void> _ajouterFichier() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      if (r == null || r.files.isEmpty) return;
      final x = r.files.first;
      final octets = x.bytes ?? (x.path == null ? null : await File(x.path!).readAsBytes());
      if (octets == null) return;
      final ref = await widget.depot.ajouterImage(uid, octets, x.extension ?? 'jpg');
      if (mounted) _modifie(() => _fiche!.images.add(ref));
    } catch (e) {
      _message('Image impossible à ajouter : $e');
    }
  }

  Future<void> _ajouterAdresse() async {
    final s = await demanderTexte(context, 'Adresse de l\'image (https://…)', '');
    if (s == null || !mounted) return;
    final u = adresseLien(s);
    if (u == null || u.scheme == 'mailto') return _message('Adresse invalide : saisis un lien http(s)://… vers une image.');
    _message('Vérification de l\'image…');
    try {
      await chargerImageWeb(u);
    } on ErreurImageWeb catch (e) {
      if (mounted) _message(e.message);
      return;
    } catch (e) {
      if (mounted) _message('Image impossible à charger : $e');
      return;
    }
    if (mounted) _modifie(() => _fiche!.images.add('$u'));
  }

  Future<void> _ouvrirLien(String url) async {
    final u = adresseLien(url);
    var ok = false;
    try {
      ok = u != null && await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) _message('Impossible d\'ouvrir : $url');
  }

  void _agrandir(String ref) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Stack(children: [
          InteractiveViewer(maxScale: 6, child: ImageFiche(widget.depot, ref, ajustement: BoxFit.contain)),
          Positioned(right: 4, top: 4, child: IconButton.filledTonal(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close))),
        ]),
      ),
    );
  }

  Future<void> _supprimer() async {
    if (!await confirmer(context, 'Supprimer définitivement cette fiche et ses images ?')) return;
    _minuterie?.cancel();
    _sale = false;
    await widget.depot.supprimer(uid);
    if (mounted) Navigator.of(context).pop();
  }

  // --- Lecture ---
  Widget _titreSection(Pal p, String t) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 19, color: p.texte)),
          const SizedBox(height: 4),
          Divider(height: 1, color: p.bordure),
        ]),
      );

  /// Histoire : paragraphes ; une ligne « ## Titre » ouvre une section.
  List<Widget> _recit(Pal p, String texte) {
    final res = <Widget>[];
    final paragraphe = <String>[];
    void vider() {
      if (paragraphe.isEmpty) return;
      res.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SelectableText(paragraphe.join('\n'), style: TextStyle(fontSize: 14.5, height: 1.55, color: p.texte)),
      ));
      paragraphe.clear();
    }

    for (final l in texte.split('\n')) {
      if (l.startsWith('## ')) {
        vider();
        res.add(_titreSection(p, l.substring(3).trim()));
      } else if (l.trim().isEmpty) {
        vider();
      } else {
        paragraphe.add(l);
      }
    }
    vider();
    return res;
  }

  Widget _vueLecture(Pal p, FicheTag f) {
    final infos = [for (final i in f.infos) if (!i.vide) i];
    final liens = [for (final l in f.liens) if (!l.vide) l];
    final Widget? encadre = infos.isEmpty && f.images.isEmpty
        ? null
        : Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.bordure)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (f.images.isNotEmpty)
            GestureDetector(
                onTap: () => _agrandir(f.images.first),
                child: SizedBox(height: 180, child: ImageFiche(widget.depot, f.images.first))),
          if (infos.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Informations générales',
                  textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600, color: p.texte)),
            ),
            for (final i in infos)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 100, child: Text(i.libelle, style: TextStyle(fontSize: 12.5, color: p.texteDoux))),
                  Expanded(child: SelectableText(i.valeur, style: TextStyle(fontSize: 13, color: p.texte))),
                ]),
              ),
          ],
        ]),
          );
    final corps = <Widget>[
      if (f.histoire.trim().isNotEmpty) ...[_titreSection(p, 'Histoire'), ..._recit(p, f.histoire)],
      for (final s in f.sections)
        if (!s.vide) ...[
          _titreSection(p, s.titre.trim().isEmpty ? 'Sans titre' : s.titre.trim()),
          ..._recit(p, s.texte),
        ],
      if (f.images.length > 1) ...[
        _titreSection(p, 'Images'),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final r in f.images.skip(1))
            GestureDetector(
                onTap: () => _agrandir(r), child: SizedBox(width: 180, height: 120, child: ImageFiche(widget.depot, r))),
        ]),
      ],
      if (liens.isNotEmpty) ...[
        _titreSection(p, 'Liens'),
        for (final l in liens)
          InkWell(
            onTap: () => _ouvrirLien(l.url),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text(l.titre.trim().isEmpty ? l.url : l.titre,
                  style: TextStyle(color: p.accent, decoration: TextDecoration.underline, fontSize: 14)),
            ),
          ),
      ],
      if (f.vide) Text('Cette fiche est vide.', style: TextStyle(color: p.texteFaible)),
    ];
    return LayoutBuilder(builder: (context, k) {
      final large = k.maxWidth > 700;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(f.titre.trim().isEmpty ? '(sans titre)' : f.titre,
            style: TextStyle(fontFamily: kPoliceTitres, fontSize: 32, color: p.texte)),
        Text('Tag $uid', style: TextStyle(fontSize: 12, color: p.texteFaible)),
        const SizedBox(height: 6),
        _choixTrain(p),
        for (final t in c.layout.trains)
          if (t.id == _tag?.trainId) ...[
            _titreSection(p, 'Carnet d\'entretien'),
            CarnetEntretien(key: ValueKey('carnet-fiche-${t.id}'), c: c, train: t),
          ],
        const SizedBox(height: 8),
        if (large && encadre != null)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: corps)),
            const SizedBox(width: 24),
            SizedBox(width: 300, child: encadre),
          ])
        else ...[
          if (encadre != null) encadre,
          ...corps,
        ],
      ]);
    });
  }

  // --- Modification ---
  Widget _champ(Key cle, String valeur, String libelle, ValueChanged<String> f, {int lignes = 1, String? indice}) =>
      TextFormField(
        key: cle,
        initialValue: valeur,
        minLines: lignes,
        maxLines: lignes == 1 ? 1 : null,
        decoration: decoChamp(context, label: libelle, indice: indice),
        onChanged: (v) => _modifie(() => f(v)),
      );

  Widget _sectionEdition(Pal p, FicheTag f, int n) {
    final s = f.sections[n];
    return Container(
      key: ObjectKey(s),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: p.bordure), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _champ(ValueKey('st${identityHashCode(s)}'), s.titre, 'Titre de la section', (v) => s.titre = v)),
          IconButton(
              key: ValueKey('section-monter-$n'),
              tooltip: 'Monter',
              onPressed: n == 0
                  ? null
                  : () => _modifie(() {
                        f.sections.removeAt(n);
                        f.sections.insert(n - 1, s);
                      }),
              icon: const Icon(Icons.arrow_upward, size: 18)),
          IconButton(
              key: ValueKey('section-descendre-$n'),
              tooltip: 'Descendre',
              onPressed: n >= f.sections.length - 1
                  ? null
                  : () => _modifie(() {
                        f.sections.removeAt(n);
                        f.sections.insert(n + 1, s);
                      }),
              icon: const Icon(Icons.arrow_downward, size: 18)),
          IconButton(
              key: ValueKey('section-supprimer-$n'),
              tooltip: 'Supprimer la section',
              onPressed: () => _modifie(() => f.sections.remove(s)),
              icon: IconeFine(Ic.poubelle, couleur: p.danger)),
        ]),
        const SizedBox(height: 8),
        _champ(ValueKey('sx${identityHashCode(s)}'), s.texte, 'Texte', (v) => s.texte = v,
            lignes: 4, indice: 'Une ligne « ## Titre » crée un sous-titre.'),
      ]),
    );
  }

  Widget _vueEdition(Pal p, FicheTag f) {
    Widget retirer(VoidCallback fait) =>
        IconButton(tooltip: 'Retirer', onPressed: () => _modifie(fait), icon: IconeFine(Ic.poubelle, couleur: p.danger));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_existe ? 'Tag $uid' : 'Nouveau tag $uid — page à remplir',
          style: TextStyle(fontSize: 12.5, color: p.texteDoux)),
      const SizedBox(height: 10),
      _champ(const ValueKey('fiche-titre'), f.titre, 'Titre', (v) => f.titre = v),
      const SizedBox(height: 8),
      _choixTrain(p),
      _titreSection(p, 'Histoire'),
      _champ(const ValueKey('fiche-histoire'), f.histoire, 'Histoire', (v) => f.histoire = v,
          lignes: 6, indice: 'Une ligne « ## Titre » crée une section.'),
      for (var n = 0; n < f.sections.length; n++)
        _sectionEdition(p, f, n),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('fiche-ajouter-section'),
            onPressed: () => _modifie(() => f.sections.add(SectionFiche('Nouvelle section'))),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Ajouter une section'),
          ),
        ),
      ),
      _titreSection(p, 'Informations générales'),
      for (final i in f.infos)
        Padding(
          key: ObjectKey(i),
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 180, child: _champ(ValueKey('l${identityHashCode(i)}'), i.libelle, 'Libellé', (v) => i.libelle = v)),
            const SizedBox(width: 8),
            Expanded(child: _champ(ValueKey('v${identityHashCode(i)}'), i.valeur, 'Valeur', (v) => i.valeur = v)),
            retirer(() => f.infos.remove(i)),
          ]),
        ),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final l in _libellesProposes)
          if (!f.infos.any((i) => i.libelle == l))
            ActionChip(label: Text('+ $l'), onPressed: () => _modifie(() => f.infos.add(InfoFiche(l)))),
        ActionChip(label: const Text('+ Autre'), onPressed: () => _modifie(() => f.infos.add(InfoFiche()))),
      ]),
      _titreSection(p, 'Images'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (var n = 0; n < f.images.length; n++)
          SizedBox(
            width: 180,
            height: 120,
            child: Stack(fit: StackFit.expand, children: [
              ImageFiche(widget.depot, f.images[n]),
              Positioned(right: 0, top: 0, child: IconButton.filledTonal(
                  tooltip: 'Retirer l\'image',
                  onPressed: () => _modifie(() => f.images.removeAt(n)),
                  icon: const Icon(Icons.close, size: 16))),
              if (n > 0)
                Positioned(left: 0, top: 0, child: IconButton.filledTonal(
                    tooltip: 'Image principale',
                    onPressed: () => _modifie(() => f.images.insert(0, f.images.removeAt(n))),
                    icon: const Icon(Icons.star_border, size: 16))),
            ]),
          ),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        OutlinedButton(onPressed: _ajouterFichier, child: const Text('Ajouter une image…')),
        TextButton(onPressed: _ajouterAdresse, child: const Text('Image par adresse web…')),
      ]),
      _titreSection(p, 'Liens'),
      for (final l in f.liens)
        Padding(
          key: ObjectKey(l),
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 220, child: _champ(ValueKey('t${identityHashCode(l)}'), l.titre, 'Texte du lien', (v) => l.titre = v)),
            const SizedBox(width: 8),
            Expanded(child: _champ(ValueKey('u${identityHashCode(l)}'), l.url, 'Adresse', (v) => l.url = v, indice: 'https://…')),
            retirer(() => f.liens.remove(l)),
          ]),
        ),
      OutlinedButton(onPressed: () => _modifie(() => f.liens.add(LienFiche())), child: const Text('Ajouter un lien')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final f = _fiche;
    return Scaffold(
      backgroundColor: p.fond,
      body: SafeArea(
        child: Column(children: [
          SizedBox(
            height: 48,
            child: Row(children: [
              IconButton(tooltip: 'Fermer la fiche', onPressed: () => Navigator.of(context).pop(), icon: const IconeFine(Ic.retour)),
              Expanded(child: Text('Fiche', style: Theme.of(context).textTheme.titleMedium)),
              if (f != null && _existe)
                IconButton(tooltip: 'Supprimer la fiche', onPressed: _supprimer, icon: IconeFine(Ic.poubelle, couleur: p.danger)),
              if (f != null)
                FilledButton(
                    onPressed: () {
                      if (_edition) _enregistrer();
                      setState(() => _edition = !_edition);
                    },
                    child: Text(_edition ? 'Terminer' : 'Modifier')),
              const SizedBox(width: 10),
            ]),
          ),
          Divider(height: 1, color: p.bordure),
          ValueListenableBuilder<String?>(
            valueListenable: widget.suivi.autre,
            builder: (context, autre, _) => autre == null
                ? const SizedBox.shrink()
                : MaterialBanner(
                    content: Text('Autre tag posé : $autre. La fiche en cours est enregistrée.'),
                    actions: [
                      TextButton(onPressed: () => widget.suivi.autre.value = null, child: const Text('Ignorer')),
                      FilledButton(
                          onPressed: () {
                            _enregistrer();
                            widget.onOuvrirAutre(autre);
                          },
                          child: const Text('Ouvrir sa fiche')),
                    ],
                  ),
          ),
          Expanded(
            child: f == null
                ? Center(child: _erreur == null ? const CircularProgressIndicator() : Text(_erreur!))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 980),
                        child: SizedBox(width: double.infinity, child: _edition ? _vueEdition(p, f) : _vueLecture(p, f)),
                      ),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Image d'une fiche : copie locale ou adresse web.
class ImageFiche extends StatefulWidget {
  const ImageFiche(this.depot, this.reference, {super.key, this.ajustement = BoxFit.cover});
  final DepotFiches depot;
  final String reference;
  final BoxFit ajustement;

  @override
  State<ImageFiche> createState() => _ImageFicheState();
}

class _ImageFicheState extends State<ImageFiche> {
  late Future<dynamic> _octets = _lire();

  bool get _locale => widget.reference.startsWith(kPrefixeImage);

  Future<dynamic> _lire() {
    if (_locale) return widget.depot.lireImage(widget.reference);
    final u = Uri.tryParse(widget.reference);
    if (u == null) return Future.error(ErreurImageWeb('Adresse invalide.'));
    return chargerImageWeb(u);
  }

  @override
  void didUpdateWidget(ImageFiche a) {
    super.didUpdateWidget(a);
    if (a.reference != widget.reference) _octets = _lire();
  }

  void _reessayer() {
    if (!_locale) viderCacheImagesWeb(Uri.tryParse(widget.reference));
    setState(() => _octets = _lire());
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    Widget absente([String? cause]) => InkWell(
        onTap: _locale ? null : _reessayer,
        child: Container(
            color: p.surfaceAlt,
            padding: const EdgeInsets.all(8),
            alignment: Alignment.center,
            child: Text(cause == null ? 'Image indisponible' : 'Image indisponible : $cause\n(touche pour réessayer)',
                textAlign: TextAlign.center,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.texteFaible))));
    return FutureBuilder<dynamic>(
      future: _octets,
      builder: (context, s) {
        if (s.hasError) {
          final e = s.error;
          return absente(e is ErreurImageWeb ? e.message : '$e');
        }
        if (s.data != null) {
          return Image.memory(s.data, fit: widget.ajustement, errorBuilder: (_, e, __) => absente('image illisible ($e)'));
        }
        return s.connectionState == ConnectionState.done ? absente() : const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)));
      },
    );
  }
}
