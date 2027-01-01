// V6.7 — Documents (notices) : ajout d'images, lecture du texte, recherche.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../editor/dialogs.dart';
import '../model/document.dart';
import '../services/documents.dart';
import '../services/transcription.dart';
import '../theme/theme.dart';
import 'modeles_screen.dart';
import 'suivi_lecture.dart';

Future<List<String>> _choisirImages() async {
  final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
  return [for (final f in r?.files ?? const <PlatformFile>[]) if (f.path != null) f.path!];
}

void _dire(BuildContext context, String t) {
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
}

Future<void> _reglages(BuildContext context) async {
  var r = await reglagesEnLigne();
  if (!context.mounted) return;
  var fournisseur = r.fournisseur;
  final cle = TextEditingController(text: r.cle), modele = TextEditingController(text: r.modele);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, maj) {
      final gratuit = fournisseur == 'gemini';
      return AlertDialog(
        title: const Text('Lecture en ligne (facultative)'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, children: [
                for (final e in kFournisseurs.entries)
                  ChoiceChip(
                    key: ValueKey('ocr-${e.key}'),
                    label: Text(e.value),
                    selected: fournisseur == e.key,
                    onSelected: (_) async {
                      r = await reglagesEnLigne(fournisseur: e.key);
                      maj(() {
                        fournisseur = e.key;
                        cle.text = r.cle;
                        modele.text = r.modele;
                      });
                    },
                  ),
              ]),
              const SizedBox(height: 10),
              Text(
                  gratuit
                      ? 'Obtenir une clé gratuite, sans carte bancaire :\n'
                          '1. Ouvrir Google AI Studio (bouton ci-dessous) et se connecter avec un compte Google.\n'
                          '2. « Create API key », puis copier la clé.\n'
                          '3. La coller ici et enregistrer.\n'
                          'Ne pas activer la facturation. Le nombre de lectures par jour est limité, et Google peut '
                          'utiliser les images envoyées pour améliorer ses produits.'
                      : 'Payant, à la page.',
                  style: TextStyle(fontSize: 12, color: Pal.of(ctx).texteDoux)),
              TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse(kPagesCle[fournisseur]!), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(gratuit ? 'Ouvrir Google AI Studio' : 'Ouvrir la console Anthropic')),
              TextField(
                  key: const ValueKey('ocr-cle'),
                  controller: cle,
                  obscureText: true,
                  decoration: decoChamp(ctx, label: 'Clé API')),
              const SizedBox(height: 10),
              TextField(controller: modele, decoration: decoChamp(ctx, label: 'Modèle')),
              TextButton.icon(
                  key: const ValueKey('ocr-modeles'),
                  onPressed: () async {
                    final m = await Navigator.push<String>(
                        ctx,
                        MaterialPageRoute(
                            builder: (_) => ModelesScreen(
                                fournisseur: fournisseur, cle: cle.text.trim(), actuel: modele.text.trim())));
                    if (m != null) maj(() => modele.text = m);
                  },
                  icon: const Icon(Icons.speed, size: 16),
                  label: const Text('Choisir et tester un modèle…')),
              const SizedBox(height: 8),
              Text('La clé reste dans le dossier privé de l\'application, sur cet appareil, sans chiffrement.',
                  style: TextStyle(fontSize: 12, color: Pal.of(ctx).texteDoux)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
        ],
      );
    }),
  );
  if (ok == true) await sauverReglagesEnLigne(fournisseur, cle.text, modele.text);
}

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key, this.depot});
  final DepotDocuments? depot;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  late final DepotDocuments depot = widget.depot ?? DepotDocuments.instance;
  String _requete = '';
  String? _enCours; // message pendant la lecture

  @override
  void initState() {
    super.initState();
    depot.addListener(_maj);
    depot.charger();
  }

  @override
  void dispose() {
    depot.removeListener(_maj);
    super.dispose();
  }

  void _maj() {
    if (mounted) setState(() {});
  }

  Future<void> _ajouter() async {
    final images = await _choisirImages();
    if (images.isEmpty || !mounted) return;
    final titre = await demanderTexte(context, 'Titre du document', 'Notice ${depot.documents.length + 1}');
    if (titre == null || !mounted) return;
    final d = depot.nouveau(titre.trim().isEmpty ? 'Notice' : titre.trim());
    String? erreur;
    for (final (i, source) in images.indexed) {
      if (mounted) setState(() => _enCours = 'Lecture de la page ${i + 1} / ${images.length}…');
      final p = await depot.ajouterPage(d, source);
      try {
        p.texte = await lireHorsLigne(depot.chemin(p));
      } catch (e) {
        erreur = '$e';
      }
    }
    await depot.sauver();
    if (!mounted) return;
    setState(() => _enCours = null);
    if (erreur != null) _dire(context, 'Image ajoutée sans texte. $erreur');
  }

  void _ouvrir(DocumentNotice d, int page) => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => PageDocumentScreen(depot: depot, document: d, page: page < 0 ? 0 : page)));

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final res = chercher(depot.documents, _requete);
    return Scaffold(
      appBar: AppBar(title: const Text('Documents'), actions: [
        IconButton(
            tooltip: 'Lecture en ligne : clé et modèle',
            onPressed: () => _reglages(context),
            icon: const Icon(Icons.key_outlined)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('documents-ajouter'),
          onPressed: _enCours == null ? _ajouter : null,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_enCours ?? 'Ajouter des images')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            key: const ValueKey('documents-recherche'),
            decoration: decoChamp(context, label: 'Chercher dans les notices'),
            onChanged: (v) => setState(() => _requete = v),
          ),
        ),
        Expanded(
          child: res.isEmpty
              ? Center(
                  child: Text(depot.documents.isEmpty ? 'Aucun document.' : 'Rien trouvé.',
                      style: TextStyle(color: p.texteFaible)))
              : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
                  for (final t in res)
                    ListTile(
                      leading: t.document.pages.isEmpty
                          ? const Icon(Icons.description_outlined)
                          : SizedBox(
                              width: 56,
                              height: 56,
                              child: Image.file(File(depot.chemin(t.document.pages[t.page < 0 ? 0 : t.page])),
                                  fit: BoxFit.cover,
                                  cacheWidth: 160,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined))),
                      title: Text(t.document.titre),
                      subtitle: Text(
                          t.extrait.isNotEmpty
                              ? 'p. ${t.page + 1} : ${t.extrait}'
                              : '${t.document.pages.length} page(s)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                      onTap: () => _ouvrir(t.document, t.page),
                    ),
                ]),
        ),
      ]),
    );
  }
}

class PageDocumentScreen extends StatefulWidget {
  const PageDocumentScreen({super.key, required this.depot, required this.document, this.page = 0});
  final DepotDocuments depot;
  final DocumentNotice document;
  final int page;

  @override
  State<PageDocumentScreen> createState() => _PageDocumentScreenState();
}

class _PageDocumentScreenState extends State<PageDocumentScreen> {
  late int _page = widget.page;
  final TextEditingController _texte = TextEditingController();
  bool _occupe = false;
  SuiviLecture? _suivi; // lecture en ligne en cours

  DocumentNotice get d => widget.document;
  DepotDocuments get depot => widget.depot;
  PageDocument? get page => d.pages.isEmpty ? null : d.pages[_page.clamp(0, d.pages.length - 1)];

  @override
  void initState() {
    super.initState();
    _texte.text = page?.texte ?? '';
  }

  @override
  void dispose() {
    // Les corrections faites à la main sont gardées en quittant.
    if (depot.documents.contains(d)) depot.sauver();
    _suivi?.annuler();
    _texte.dispose();
    super.dispose();
  }

  void _aller(int i) => setState(() {
        _page = i.clamp(0, d.pages.length - 1);
        _texte.text = page?.texte ?? '';
      });

  Future<void> _relire({required bool enLigne}) async {
    final p = page;
    if (p == null) return;
    var r = await reglagesEnLigne();
    if (!mounted) return;
    if (enLigne && r.cle.isEmpty) {
      await _reglages(context);
      r = await reglagesEnLigne();
      if (r.cle.isEmpty || !mounted) return;
    }
    if (p.texte.trim().isNotEmpty && !await confirmer(context, 'Remplacer le texte de cette page ?')) return;
    final suivi = enLigne ? SuiviLecture() : null;
    final secours = enLigne && await secoursActif();
    if (!mounted) return;
    setState(() {
      _occupe = true;
      _suivi = suivi;
    });
    try {
      final t = enLigne
          ? await lireEnLigne(depot.chemin(p),
              fournisseur: r.fournisseur, cle: r.cle, modele: r.modele, secours: secours, suivi: suivi)
          : await lireHorsLigne(depot.chemin(p));
      p.texte = t;
      await depot.sauver();
      if (mounted && identical(p, page)) _texte.text = t;
      if (mounted && suivi != null && suivi.modele != r.modele) {
        _dire(context, '${r.modele} indisponible : lu avec ${suivi.modele}.');
      }
    } catch (e) {
      if (mounted) _dire(context, '$e');
    }
    if (mounted) {
      setState(() {
        _occupe = false;
        _suivi = null;
      });
    }
    // Après la disparition du panneau, qui écoute encore le suivi.
    if (suivi != null) WidgetsBinding.instance.addPostFrameCallback((_) => suivi.dispose());
  }

  Future<void> _ajouterPages() async {
    for (final source in await _choisirImages()) {
      final p = await depot.ajouterPage(d, source);
      try {
        p.texte = await lireHorsLigne(depot.chemin(p));
      } catch (e) {
        if (mounted) _dire(context, '$e');
      }
    }
    await depot.sauver();
    if (mounted && d.pages.isNotEmpty) _aller(d.pages.length - 1);
  }

  Future<void> _menu(String choix) async {
    switch (choix) {
      case 'renommer':
        final t = await demanderTexte(context, 'Titre du document', d.titre);
        if (t != null && t.trim().isNotEmpty) {
          d.titre = t.trim();
          await depot.sauver();
          if (mounted) setState(() {});
        }
      case 'ajouter':
        await _ajouterPages();
      case 'page':
        final p = page;
        if (p != null && await confirmer(context, 'Supprimer cette page ?')) {
          await depot.supprimerPage(d, p);
          if (mounted) {
            d.pages.isEmpty ? setState(() => _texte.clear()) : _aller(_page);
          }
        }
      case 'document':
        if (await confirmer(context, 'Supprimer « ${d.titre} » ?')) {
          await depot.supprimer(d);
          if (mounted) Navigator.pop(context);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = page;
    final image = p == null
        ? const Center(child: Text('Aucune page.'))
        : InteractiveViewer(
            key: ValueKey(p.fichier),
            maxScale: 8,
            child: Center(
                child: Image.file(File(depot.chemin(p)),
                    errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 48))));
    final texte = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton(
              onPressed: _occupe || p == null ? null : () => _relire(enLigne: false), child: const Text('Relire')),
          OutlinedButton(
              onPressed: _occupe || p == null ? null : () => _relire(enLigne: true),
              child: const Text('Relire en ligne (IA)')),
          if (_occupe && _suivi == null) const SizedBox(width: 120, child: LinearProgressIndicator()),
        ]),
        if (_suivi != null) PanneauSuivi(_suivi!),
        const SizedBox(height: 8),
        Expanded(
          child: TextField(
            key: const ValueKey('document-texte'),
            controller: _texte,
            enabled: p != null,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            decoration: decoChamp(context, label: 'Texte de la page (corrigeable)'),
            onChanged: (v) => p?.texte = v,
          ),
        ),
      ]),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(d.titre),
        actions: [
          if (d.pages.length > 1) ...[
            IconButton(onPressed: _page > 0 ? () => _aller(_page - 1) : null, icon: const Icon(Icons.chevron_left)),
            Center(child: Text('${_page + 1} / ${d.pages.length}')),
            IconButton(
                onPressed: _page < d.pages.length - 1 ? () => _aller(_page + 1) : null,
                icon: const Icon(Icons.chevron_right)),
          ],
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'renommer', child: Text('Renommer')),
              PopupMenuItem(value: 'ajouter', child: Text('Ajouter des pages')),
              PopupMenuItem(value: 'page', child: Text('Supprimer cette page')),
              PopupMenuItem(value: 'document', child: Text('Supprimer le document')),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) => box.maxWidth > box.maxHeight
            ? Row(children: [Expanded(child: image), Expanded(child: texte)])
            : Column(children: [Expanded(child: image), Expanded(child: texte)]),
      ),
    );
  }
}
