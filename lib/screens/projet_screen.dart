import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../addons/api.dart';
import '../addons/hote.dart';
import '../addons/registre.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../logic/alertes.dart';
import '../model/catalogue.dart';
import '../model/layout.dart';
import '../model/options_croquis.dart';
import '../services/plein_ecran.dart';
import '../services/reglages.dart';
import '../services/cloud/cloud.dart';
import '../services/sauvegardes.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import '../tutoriel/guide_flottant.dart';
import '../tutoriel/visite.dart';
import '../tutoriel/visites_contenu.dart';
import 'catalogue_editor_screen.dart';
import 'conception_view.dart';
import 'nfc_view.dart';
import 'sauvegardes_ui.dart';
import 'simulation_view.dart';
import 'table_screen.dart';

class ProjetScreen extends StatefulWidget {
  const ProjetScreen({
    super.key,
    required this.layout,
    required this.catalogue,
    this.onCatalogueModifie,
    this.ongletInitial = 0,
  });

  /// 0 Conception · 1 Simulation (plein écran) · 2 NFC.
  final int ongletInitial;
  final Layout layout;
  final Catalogue catalogue;
  final ValueChanged<Catalogue>? onCatalogueModifie;

  @override
  State<ProjetScreen> createState() => _ProjetScreenState();
}

class _ProjetScreenState extends State<ProjetScreen> with WidgetsBindingObserver {
  late final EditorController c;
  Timer? _minuterie;
  int _onglet = 0; // 0 Conception · 1 Simulation · 2 NFC
  bool _plein = true; // simulation en plein écran
  /// V7.3 : espace de travail d'extension affiché (null : trains).
  String? _atelier;

  /// Contenu de l'atelier choisi pour Conception ou Simulation, sinon null.
  Widget? _contenuAtelier(bool simulation) {
    final id = _atelier;
    final a = id == null ? null : Registre.addon(id)?.atelier;
    if (a == null) return null;
    final batisseur = simulation ? a.simulation : a.conception;
    if (batisseur == null) return null;
    return Builder(
      key: ValueKey('atelier-$id-$simulation'),
      builder: (context) => batisseur(context, HoteEditeur(c, id!)),
    );
  }

  void _choisirAtelier(String? id) => setState(() => _atelier = id);

  /// V5.8 : mode invité (conduite seule). Non conservé si l'appli redémarre.
  bool _invite = false;

  bool get _immersif => _invite || (_onglet == 1 && _plein);

  /// Passe en mode invité après avoir rappelé comment en sortir.
  Future<void> _entrerInvite() async {
    if (!await confirmer(context,
        'Passer en mode invité ?\n\nC\'est la simulation en plein écran, sans débogage ni gestion des trains. '
        'Pour en sortir : bouton menu en haut à droite, puis maintiens « Quitter le mode invité » pendant 3 secondes.')) {
      return;
    }
    if (!mounted) return;
    await _sauver();
    debugVisible.value = false; // la fenêtre de débogage est réservée au propriétaire
    setState(() => _invite = true);
    reglerPleinEcran(true);
  }

  void _sortirInvite() {
    if (!mounted) return;
    setState(() => _invite = false);
    reglerPleinEcran(_immersif);
  }

  @override
  void initState() {
    super.initState();
    c = EditorController(catalogue: widget.catalogue, layout: widget.layout);
    // V5.8 : instantané du réseau tel qu'il était à l'ouverture.
    Sauvegardes.auto(widget.layout.id, c.documentComplet(), force: true, motif: 'ouverture');
    _onglet = widget.ongletInitial.clamp(0, 2);
    _publierContexte();
    if (_immersif) WidgetsBinding.instance.addPostFrameCallback((_) => reglerPleinEcran(true));
    c.onModifie = () {
      _minuterie?.cancel();
      _minuterie = Timer(const Duration(seconds: 2), _sauver);
    };
    c.onAlerte = _allerAlerte;
    c.placement.addListener(_allerPlacer);
    WidgetsBinding.instance.addObserver(this);
    // Les barres système réapparues (balayage, clavier) sont masquées à nouveau.
    SystemChrome.setSystemUIChangeCallback((visibles) async {
      if (!visibles) return;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (mounted && _immersif) await reglerPleinEcran(true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _immersif) reglerPleinEcran(true);
    if (state == AppLifecycleState.paused) Cloud.instance.auto(); // V6.8
  }

  Future<void> _sauver() async {
    _minuterie?.cancel();
    _minuterie = null;
    try {
      final doc = c.documentComplet();
      await Storage.sauverProjet(c.layout.id, doc);
      Sauvegardes.auto(c.layout.id, doc); // V5.8 : au plus toutes les 15 minutes
    } catch (e) {
      _message('Échec de la sauvegarde : $e');
    }
  }

  @override
  void dispose() {
    c.placement.removeListener(_allerPlacer);
    tutoOnglet.value = null;
    if (_minuterie != null) {
      _sauver().then((_) => Cloud.instance.auto());
    } else {
      Cloud.instance.auto(); // V6.8
    }
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setSystemUIChangeCallback(null);
    reglerPleinEcran(false);
    c.dispose();
    super.dispose();
  }

  /// Placement d'un train demandé (fiche NFC) : on passe en simulation.
  void _allerPlacer() {
    if (c.placement.value != null && _onglet != 1) _changerOnglet(1);
  }

  void _message(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  /// Position de l'utilisateur, lue par les visites guidées.
  void _publierContexte() {
    tutoOnglet.value = _onglet;
    tutoPlein.value = _plein;
  }

  void _changerOnglet(int i) {
    if (i == _onglet) return;
    setState(() {
      _onglet = i;
      // V6.8 : le plein écran n'est automatique qu'à l'ouverture du réseau,
      // pas en revenant sur l'onglet Simulation.
      _plein = false;
    });
    _publierContexte();
    reglerPleinEcran(_immersif);
  }

  /// Avertissement touché : on ouvre l'onglet qui contient l'élément.
  void _allerAlerte(Alerte a) {
    setState(() {
      _onglet = a.surCablage ? 1 : 0;
      if (a.surCablage) _plein = false;
    });
    _publierContexte();
    reglerPleinEcran(_immersif);
  }

  void _changerPlein(bool plein) {
    setState(() => _plein = plein);
    _publierContexte();
    reglerPleinEcran(_immersif);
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
          var doc = c.documentComplet();
          // V7.1 : un mot de passe Wi-Fi personnel ne part pas sans accord.
          if (c.layout.croquis.cle != OptionsCroquis().cle) {
            if (!mounted) return;
            if (!await confirmer(context,
                'Inclure le mot de passe Wi-Fi du croquis dans le fichier ? (Annuler : exporter sans)')) {
              doc = sansMotDePasseWifi(doc);
            }
          }
          final chemin = await Storage.exporter(Storage.nomFichier(c.layout.nom), doc);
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
        await Sauvegardes.sauvegarder(c.layout.id, c.documentComplet(), motif: 'avant-import');
        try {
          c.importerDocument(contenu);
          _message('Plan importé');
        } catch (e) {
          _message('Fichier invalide : $e');
        }
      case 'sauvegardes':
        final i = await choisirSauvegarde(context, idProjet: c.layout.id);
        if (i == null || !mounted) return;
        final s = await Sauvegardes.lire(i);
        if (s == null) return _message('Sauvegarde illisible');
        await Sauvegardes.sauvegarder(c.layout.id, c.documentComplet(), motif: 'avant-restauration');
        try {
          c.importerDocument(s);
          _message('Version restaurée (annulable)');
        } catch (e) {
          _message('Sauvegarde invalide : $e');
        }
      case 'renommer':
        final n = await demanderTexte(context, 'Nom du réseau', c.layout.nom);
        if (n != null) c.renommerProjet(n);
      case 'support':
        final t = await TableScreen.ouvrir(context,
            initial: c.layout.support, aVerifier: c.layout.supportAVerifier, titre: 'Table du réseau', valider: 'Appliquer');
        if (t != null) c.remplacerSupport(t.rectangles, t.aVerifier);
      case 'jeu':
        await dialogueJeu(context, c);
      case 'fermer':
        fermerLesBoucles(context, c);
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
      case 'debug':
        debugVisible.value = !debugVisible.value;
      case 'guide':
        if (guideVisible.value) {
          guideVisible.value = false;
        } else {
          ouvrirGuide();
        }
      case 'prise_en_main':
        lancerVisite(visiteBase());
      case 'invite':
        await _entrerInvite();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final simulation = _onglet == 1;
    final immersif = _immersif;
    if (_invite) {
      // Le retour du système ne quitte pas le mode invité.
      return PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: p.fond,
          body: SafeArea(
            top: false,
            bottom: false,
            left: false,
            right: false,
            // V5.9 : la simulation plein écran habituelle, version invité.
            child: SimulationView(
              c: c,
              plein: true,
              invite: true,
              onPlein: (_) {},
              onQuitter: () {},
              onSortirInvite: _sortirInvite,
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: !simulation,
      onPopInvokedWithResult: (fait, _) {
        if (fait || !simulation) return;
        if (_plein) {
          _changerPlein(false);
        } else {
          _changerOnglet(0);
        }
      },
      child: Scaffold(
        backgroundColor: p.fond,
        body: SafeArea(
          top: !immersif,
          bottom: !immersif,
          left: !immersif,
          right: !immersif,
          child: Column(children: [
            if (!immersif) ...[
              _BarreHaut(
                c: c,
                onglet: _onglet,
                onOnglet: _changerOnglet,
                atelier: _atelier,
                onAtelier: _choisirAtelier,
                onMenu: _menu,
                onRetour: () async {
                  await _sauver();
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
              Divider(height: 1, color: p.bordure),
            ],
            Expanded(
              key: const ValueKey('contenu'),
              child: Stack(children: [
                Positioned.fill(
                  child: IndexedStack(index: _onglet, children: [
                    _contenuAtelier(false) ??
                        ConceptionView(c: c, onEditeurCatalogue: _ouvrirEditeurCatalogue),
                    // La simulation n'est construite que lorsqu'elle est visible
                    // (elle partage la vue du contrôleur avec la conception).
                    simulation
                        ? _contenuAtelier(true) ??
                            SimulationView(
                                c: c,
                                plein: _plein,
                                onPlein: _changerPlein,
                                onQuitter: () => _changerOnglet(0),
                                onInvite: _entrerInvite)
                        : const SizedBox.shrink(),
                    NfcView(c: c, actif: _onglet == 2),
                  ]),
                ),
                // En plein écran, la barre du haut est masquée : le choix flotte.
                if (immersif && simulation && ateliers().isNotEmpty)
                  Positioned(
                    top: 8,
                    left: 0,
                    right: 0,
                    child: Center(child: ChoixAtelier(atelier: _atelier, onChoix: _choisirAtelier)),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Extensions qui apportent un espace de travail.
List<Addon> ateliers() => [
      for (final a in Registre.addons)
        if (a.atelier != null) a
    ];

/// V7.3 : « Train | Voiture… » ; n'existe que si une extension l'apporte.
class ChoixAtelier extends StatelessWidget {
  const ChoixAtelier({super.key, required this.atelier, required this.onChoix});
  final String? atelier;
  final ValueChanged<String?> onChoix;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    Widget choix(String? id, String nom, IconData icone) {
      final actif = id == atelier;
      return InkWell(
        key: ValueKey('atelier-${id ?? 'train'}'),
        onTap: () => onChoix(id),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: actif ? p.accentDoux : null,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icone, size: 15, color: actif ? p.texte : p.texteDoux),
            const SizedBox(width: 5),
            Text(nom,
                style: TextStyle(
                    fontSize: 12.5,
                    color: actif ? p.texte : p.texteDoux,
                    fontWeight: actif ? FontWeight.w600 : FontWeight.w400)),
          ]),
        ),
      );
    }

    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRayon), side: BorderSide(color: p.bordureForte)),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        choix(null, 'Train', Icons.train_outlined),
        for (final a in ateliers()) choix(a.id, a.atelier!.nom, a.atelier!.icone),
      ]),
    );
  }
}

class _BarreHaut extends StatelessWidget {
  const _BarreHaut({
    required this.c,
    required this.onglet,
    required this.onOnglet,
    required this.atelier,
    required this.onAtelier,
    required this.onMenu,
    required this.onRetour,
  });
  final String? atelier;
  final ValueChanged<String?> onAtelier;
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
      return AncreTuto('onglet-$i', child: InkWell(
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
      ));
    }

    return SizedBox(
      height: 44,
      child: Row(children: [
        AncreTuto(
          'barre-retour',
          child: IconButton(
              tooltip: 'Retour aux réseaux',
              onPressed: onRetour,
              icon: const IconeFine(Ic.retour)),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: ListenableBuilder(
              listenable: c,
              builder: (context, _) => Text(c.layout.nom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontFamily: kPoliceTitres)),
            ),
          ),
        ),
        const SizedBox(width: 20),
        ongletBouton(0, 'Conception'),
        ongletBouton(1, 'Simulation'),
        ongletBouton(2, 'Trains'),
        if (onglet != 2 && ateliers().isNotEmpty) ...[
          const SizedBox(width: 12),
          ChoixAtelier(atelier: atelier, onChoix: onAtelier),
        ],
        const Spacer(),
        if (onglet == 0)
          AncreTuto('barre-annuler', child: ListenableBuilder(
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
          )),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: modeTheme,
          builder: (context, mode, _) => AncreTuto('barre-menu', child: PopupMenuButton<String>(
            tooltip: 'Menu',
            icon: const IconeFine(Ic.options),
            onSelected: onMenu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'exporter', child: Text('Exporter le plan (JSON)…')),
              const PopupMenuItem(value: 'importer', child: Text('Importer un plan (JSON)…')),
              const PopupMenuItem(value: 'sauvegardes', child: Text('Sauvegardes de ce réseau…')),
              const PopupMenuItem(value: 'renommer', child: Text('Renommer le réseau')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'support', child: Text('Table du réseau…')),
              const PopupMenuItem(value: 'jeu', child: Text('Jeu des raccords…')),
              const PopupMenuItem(value: 'fermer', child: Text('Fermer les boucles')),
              const PopupMenuItem(value: 'niveaux', child: Text('Niveaux…')),
              const PopupMenuItem(value: 'interfaces', child: Text('Interfaces Arduino…')),
              const PopupMenuItem(value: 'pieces', child: Text('Liste des pièces')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'catalogue', child: Text('Éditeur du catalogue…')),
              const PopupMenuItem(value: 'debug', child: Text('Fenêtre de débogage')),
              const PopupMenuItem(value: 'guide', child: Text('Guide complet')),
              const PopupMenuItem(value: 'prise_en_main', child: Text('Prise en main')),
              const PopupMenuItem(value: 'invite', child: Text('Mode invité (conduite seule)')),
              PopupMenuItem(value: 'theme', child: Text(libelleModeTheme(mode))),
            ],
          )),
        ),
        const SizedBox(width: 4),
      ]),
    );
  }
}
