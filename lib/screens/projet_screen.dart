import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../model/catalogue.dart';
import '../model/layout.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'catalogue_editor_screen.dart';
import 'conception_view.dart';
import 'infos_view.dart';
import 'simulation_view.dart';

class ProjetScreen extends StatefulWidget {
  const ProjetScreen({
    super.key,
    required this.layout,
    required this.catalogue,
    this.onCatalogueModifie,
  });
  final Layout layout;
  final Catalogue catalogue;
  final ValueChanged<Catalogue>? onCatalogueModifie;

  @override
  State<ProjetScreen> createState() => _ProjetScreenState();
}

class _ProjetScreenState extends State<ProjetScreen> {
  late final EditorController c;
  Timer? _minuterie;
  int _onglet = 0; // 0 Conception · 1 Simulation · 2 Infos

  @override
  void initState() {
    super.initState();
    c = EditorController(catalogue: widget.catalogue, layout: widget.layout);
    c.onModifie = () {
      _minuterie?.cancel();
      _minuterie = Timer(const Duration(seconds: 2), _sauver);
    };
  }

  Future<void> _sauver() async {
    _minuterie?.cancel();
    _minuterie = null;
    try {
      await Storage.sauverProjet(c.layout.id, c.documentComplet());
    } catch (e) {
      _message('Échec de la sauvegarde : $e');
    }
  }

  @override
  void dispose() {
    if (_minuterie != null) _sauver();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    c.dispose();
    super.dispose();
  }

  void _message(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  void _changerOnglet(int i) {
    if (i == _onglet) return;
    // Simulation : plein écran (barres système masquées sur Android).
    SystemChrome.setEnabledSystemUIMode(
        i == 1 ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    setState(() => _onglet = i);
  }

  Future<void> _ouvrirEditeurCatalogue() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CatalogueEditorScreen(
        catalogue: c.catalogue,
        onModifie: (cat) {
          c.remplacerCatalogue(cat);
          widget.onCatalogueModifie?.call(cat);
        },
      ),
    ));
    if (mounted) setState(() {});
  }

  void _listePieces() {
    final compte = <String, int>{};
    for (final r in c.layout.rails) {
      final d = c.def(r.defId);
      final k = '${d.marque} — ${d.nom}${d.reference != null ? ' (${d.reference})' : ''}';
      compte[k] = (compte[k] ?? 0) + 1;
    }
    final cles = compte.keys.toList()..sort();
    afficherListe(
      context,
      'Pièces — ${c.layout.rails.length} rails, ${(c.longueurTotale() / 1000).toStringAsFixed(2)} m',
      [for (final k in cles) '${compte[k]} × $k'],
    );
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'exporter':
        await _sauver();
        try {
          final chemin =
              await Storage.exporter(Storage.nomFichier(c.layout.nom), c.documentComplet());
          if (chemin != null) _message('Exporté : $chemin');
        } catch (e) {
          _message('Export impossible : $e');
        }
      case 'importer':
        final contenu = await Storage.importer();
        if (contenu == null || !mounted) return;
        if (!await confirmer(context, 'Remplacer le plan courant par ce fichier ? (annulable)')) {
          return;
        }
        try {
          c.importerDocument(contenu);
          _message('Plan importé');
        } catch (e) {
          _message('Fichier invalide : $e');
        }
      case 'renommer':
        final n = await demanderTexte(context, 'Nom du réseau', c.layout.nom);
        if (n != null) c.renommerProjet(n);
      case 'support':
        await dialogueSupport(context, c);
      case 'niveaux':
        await dialogueNiveaux(context, c);
      case 'interfaces':
        await dialogueInterfaces(context, c);
      case 'pieces':
        _listePieces();
      case 'catalogue':
        await _ouvrirEditeurCatalogue();
      case 'theme':
        await basculerModeTheme();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final simulation = _onglet == 1;
    return PopScope(
      canPop: !simulation,
      onPopInvokedWithResult: (fait, _) {
        if (!fait && simulation) _changerOnglet(0);
      },
      child: Scaffold(
        backgroundColor: p.fond,
        body: SafeArea(
          top: !simulation,
          bottom: !simulation,
          left: !simulation,
          right: !simulation,
          child: Column(children: [
            if (!simulation) ...[
              _BarreHaut(
                c: c,
                onglet: _onglet,
                onOnglet: _changerOnglet,
                onMenu: _menu,
                onRetour: () async {
                  await _sauver();
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
              Divider(height: 1, color: p.bordure),
            ],
            Expanded(
              child: IndexedStack(index: _onglet, children: [
                ConceptionView(c: c, onEditeurCatalogue: _ouvrirEditeurCatalogue),
                // La simulation n'est construite que lorsqu'elle est visible
                // (elle partage la vue du contrôleur avec la conception).
                simulation
                    ? SimulationView(c: c, onQuitter: () => _changerOnglet(0))
                    : const SizedBox.shrink(),
                const InfosView(),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _BarreHaut extends StatelessWidget {
  const _BarreHaut({
    required this.c,
    required this.onglet,
    required this.onOnglet,
    required this.onMenu,
    required this.onRetour,
  });
  final EditorController c;
  final int onglet;
  final ValueChanged<int> onOnglet;
  final ValueChanged<String> onMenu;
  final VoidCallback onRetour;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    Widget ongletBouton(int i, String t) {
      final actif = i == onglet;
      return InkWell(
        onTap: () => onOnglet(i),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: actif ? p.texte : Colors.transparent, width: 1.5)),
          ),
          child: Text(t,
              style: TextStyle(
                  fontSize: 13.5,
                  color: actif ? p.texte : p.texteDoux,
                  fontWeight: actif ? FontWeight.w600 : FontWeight.w400)),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: Row(children: [
        IconButton(
            tooltip: 'Retour aux réseaux',
            onPressed: onRetour,
            icon: const IconeFine(Ic.retour)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) => Text(c.layout.nom,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontFamily: kPoliceTitres)),
          ),
        ),
        const SizedBox(width: 20),
        ongletBouton(0, 'Conception'),
        ongletBouton(1, 'Simulation'),
        ongletBouton(2, 'Infos'),
        const Spacer(),
        if (onglet == 0)
          ListenableBuilder(
            listenable: c,
            builder: (context, _) => Row(children: [
              IconButton(
                  tooltip: 'Annuler (Ctrl+Z)',
                  onPressed: c.peutAnnuler ? c.annuler : null,
                  icon: IconeFine(Ic.annuler,
                      couleur: c.peutAnnuler ? p.texteDoux : p.texteFaible.withAlpha(0x70))),
              IconButton(
                  tooltip: 'Rétablir (Ctrl+Y)',
                  onPressed: c.peutRetablir ? c.retablir : null,
                  icon: IconeFine(Ic.retablir,
                      couleur: c.peutRetablir ? p.texteDoux : p.texteFaible.withAlpha(0x70))),
            ]),
          ),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: modeTheme,
          builder: (context, mode, _) => PopupMenuButton<String>(
            tooltip: 'Menu',
            icon: const IconeFine(Ic.options),
            onSelected: onMenu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'exporter', child: Text('Exporter le plan (JSON)…')),
              const PopupMenuItem(value: 'importer', child: Text('Importer un plan (JSON)…')),
              const PopupMenuItem(value: 'renommer', child: Text('Renommer le réseau')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'support', child: Text('Support du réseau…')),
              const PopupMenuItem(value: 'niveaux', child: Text('Niveaux…')),
              const PopupMenuItem(value: 'interfaces', child: Text('Interfaces Arduino…')),
              const PopupMenuItem(value: 'pieces', child: Text('Liste des pièces')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'catalogue', child: Text('Éditeur du catalogue…')),
              PopupMenuItem(value: 'theme', child: Text(libelleModeTheme(mode))),
            ],
          ),
        ),
        const SizedBox(width: 4),
      ]),
    );
  }
}
