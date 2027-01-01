import 'dart:convert';

import 'package:flutter/material.dart';

import '../editor/dialogs.dart';
import '../model/catalogue.dart';
import '../logic/table.dart';
import '../model/layout.dart';
import '../services/cloud/cloud.dart';
import '../services/sauvegardes.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import '../tutoriel/guide_flottant.dart';
import '../tutoriel/visite.dart';
import '../tutoriel/visites_contenu.dart';
import '../version.dart';
import 'bibliotheque_screen.dart';
import 'catalogue_editor_screen.dart';
import 'cloud_ui.dart';
import 'donnees_screen.dart';
import 'mise_a_jour_ui.dart';
import 'projet_screen.dart';
import 'sauvegardes_ui.dart';
import 'synchro_ui.dart';
import 'table_screen.dart';

/// Écran d'accueil « Réseaux » : liste des plans.
class ProjetsScreen extends StatefulWidget {
  const ProjetsScreen({super.key, this.ouvrirDernier = true});

  /// V3.2 : au lancement, ouvre l'onglet Simulation (plein écran) du réseau le
  /// plus récemment modifié, s'il existe.
  final bool ouvrirDernier;
  @override
  State<ProjetsScreen> createState() => _ProjetsScreenState();
}

class _ProjetsScreenState extends State<ProjetsScreen> {
  Catalogue? _catalogue;
  List<InfoProjet> _projets = [];
  String? _erreur;
  bool _lancementFait = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      _catalogue ??= await Catalogue.charger();
      _projets = await Storage.listerProjets();
    } catch (e) {
      _erreur = '$e';
    }
    if (mounted) setState(() {});
    if (!_lancementFait) {
      _lancementFait = true;
      Cloud.instance.auto(); // V6.8
      if (widget.ouvrirDernier && mounted && _catalogue != null && _projets.isNotEmpty) {
        await _ouvrirId(_projets.first.id, onglet: 1); // liste triée : plus récent d'abord
      }
    }
  }

  Future<void> _ouvrir(Layout l, {int onglet = 0}) async {
    final cat = _catalogue;
    if (cat == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ProjetScreen(
        layout: l,
        catalogue: cat,
        onCatalogueModifie: (c) => _catalogue = c,
        ongletInitial: onglet,
      ),
    ));
    await _charger();
  }

  Future<void> _nouveau() async {
    final nom = await demanderTexte(context, 'Nouveau réseau', 'Mon réseau');
    if (nom == null || nom.trim().isEmpty) return;
    if (!mounted) return;
    // Étape « table » : la forme en C est proposée par défaut.
    final table = await TableScreen.ouvrir(context,
        initial: tableParDefaut(), aVerifier: false, titre: 'Table de « ${nom.trim()} »', valider: 'Créer le réseau');
    if (table == null) return;
    final l = nouveauReseau('p${DateTime.now().millisecondsSinceEpoch}', nom.trim(), table);
    await Storage.sauverProjet(l.id, jsonEncode(l.toJson()));
    await _ouvrir(l);
  }

  Future<void> _ouvrirId(String id, {int onglet = 0}) async {
    final s = await Storage.lireProjet(id);
    if (s == null) return;
    try {
      // Un projet V1 est migré à l'ouverture et réenregistré au format 1.2.
      final l = Layout.fromJson(jsonDecode(s) as Map<String, dynamic>);
      await _ouvrir(l, onglet: onglet);
    } catch (e) {
      _msg('Réseau illisible : $e');
    }
  }

  Future<void> _importer() async {
    final s = await Storage.importer();
    if (s == null) return;
    try {
      final l = Layout.fromJson(jsonDecode(s) as Map<String, dynamic>);
      l.id = 'p${DateTime.now().millisecondsSinceEpoch}';
      await Storage.sauverProjet(l.id, jsonEncode(l.toJson()));
      await _ouvrir(l);
    } catch (e) {
      _msg('Fichier invalide : $e');
    }
  }

  Future<void> _synchroniser() async {
    await dialogueSynchro(context, surChange: _charger);
    await _charger();
  }

  Future<void> _cloud() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CloudScreen(surRestauration: () async {
        _catalogue = null;
        await _charger();
      }),
    ));
    await _charger();
  }

  /// Restaure une sauvegarde (réseau supprimé compris) comme nouveau réseau.
  Future<void> _restaurer() async {
    final i = await choisirSauvegarde(context);
    if (i == null || !mounted) return;
    final s = await Sauvegardes.lire(i);
    if (s == null) return _msg('Sauvegarde illisible');
    try {
      final l = Layout.fromJson(jsonDecode(s) as Map<String, dynamic>);
      l.id = 'p${DateTime.now().millisecondsSinceEpoch}';
      l.nom = '${l.nom} (restauré)';
      await Storage.sauverProjet(l.id, jsonEncode(l.toJson()));
      await _charger();
      _msg('Restauré : ${l.nom}');
    } catch (e) {
      _msg('Sauvegarde invalide : $e');
    }
  }

  Future<void> _editeurCatalogue() async {
    final cat = _catalogue;
    if (cat == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CatalogueEditorScreen(catalogue: cat, onModifie: (c) => _catalogue = c),
    ));
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final t = Theme.of(context).textTheme;
    final pret = _catalogue != null;
    return Scaffold(
      backgroundColor: p.fond,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 36, 32, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(kNomApp,
                      style: t.displaySmall?.copyWith(color: p.texte, fontWeight: FontWeight.w500)),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(kVersionApp, style: TextStyle(fontSize: 12, color: p.texteFaible)),
                  ),
                  const Spacer(),
                  AncreTuto(
                    'accueil-theme',
                    child: ValueListenableBuilder<ThemeMode>(
                      valueListenable: modeTheme,
                      builder: (context, m, _) => IconButton(
                        tooltip: libelleModeTheme(m),
                        onPressed: basculerModeTheme,
                        icon: const IconeFine(Ic.contraste),
                      ),
                    ),
                  ),
                ]),
                const BandeauMiseAJour(),
                const SizedBox(height: 4),
                Text('Plans de réseaux Jouef HO', style: TextStyle(color: p.texteDoux)),
                const SizedBox(height: 24),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  AncreTuto(
                    'accueil-nouveau',
                    child: FilledButton.icon(
                        onPressed: pret ? _nouveau : null,
                        icon: const IconeFine(Ic.plus, taille: 16),
                        label: const Text('Nouveau réseau')),
                  ),
                  AncreTuto(
                    'accueil-importer',
                    child: TextButton.icon(
                        onPressed: pret ? _importer : null,
                        icon: const IconeFine(Ic.importer, taille: 16),
                        label: const Text('Importer')),
                  ),
                  TextButton.icon(
                      key: const ValueKey('accueil-synchro'),
                      onPressed: pret ? _synchroniser : null,
                      icon: const Icon(Icons.sync, size: 16),
                      label: const Text('Synchroniser (Wi-Fi)')),
                  TextButton.icon(
                      key: const ValueKey('accueil-sauvegardes'),
                      onPressed: pret ? _restaurer : null,
                      icon: const Icon(Icons.history, size: 16),
                      label: const Text('Sauvegardes')),
                  TextButton.icon(
                      key: const ValueKey('accueil-cloud'),
                      onPressed: pret ? _cloud : null,
                      icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                      label: const Text('Cloud')),
                  TextButton.icon(
                      key: const ValueKey('accueil-donnees'),
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const DonneesScreen())),
                      icon: const Icon(Icons.folder_outlined, size: 16),
                      label: const Text('Mes données')),
                  TextButton.icon(
                      key: const ValueKey('accueil-bibliotheque'),
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const BibliothequeScreen())),
                      icon: const Icon(Icons.extension_outlined, size: 16),
                      label: const Text('Bibliothèque')),
                  AncreTuto(
                    'accueil-catalogue',
                    child: TextButton.icon(
                        onPressed: pret ? _editeurCatalogue : null,
                        icon: const IconeFine(Ic.livre, taille: 16),
                        label: const Text('Catalogue')),
                  ),
                ]),
                const SizedBox(height: 10),
                // V5.7 : tutoriels.
                Wrap(spacing: 8, runSpacing: 8, children: [
                  AncreTuto(
                    'accueil-tuto-base',
                    child: OutlinedButton.icon(
                        key: const ValueKey('btn-tuto-base'),
                        onPressed: () => lancerVisite(visiteBase()),
                        icon: const IconeFine(Ic.lecture, taille: 16),
                        label: const Text('Tutoriel : prise en main')),
                  ),
                  AncreTuto(
                    'accueil-tuto-guide',
                    child: OutlinedButton.icon(
                        key: const ValueKey('btn-tuto-guide'),
                        onPressed: ouvrirGuide,
                        icon: const IconeFine(Ic.info, taille: 16),
                        label: const Text('Tutoriel : guide complet')),
                  ),
                ]),
                const SizedBox(height: 20),
                Divider(height: 1, color: p.bordure),
                Expanded(child: _contenu(context)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _contenu(BuildContext context) {
    final p = Pal.of(context);
    if (_erreur != null) {
      return Center(child: Text('Erreur : $_erreur', style: TextStyle(color: p.danger)));
    }
    if (_catalogue == null) {
      return Center(
          child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: p.texteFaible)));
    }
    if (_projets.isEmpty) {
      return Center(
        child: Text('Aucun réseau. Commence par « Nouveau réseau ».',
            style: TextStyle(color: p.texteDoux)),
      );
    }
    return ListView.separated(
      itemCount: _projets.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: p.bordure),
      itemBuilder: (context, i) {
        final pr = _projets[i];
        final ancien = comparerVersions(pr.versionFormat, kVersionFormat) < 0;
        final ligne = InkWell(
          onTap: () => _ouvrirId(pr.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(pr.nom,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, color: p.texte)),
                    ),
                    if (ancien)
                      Tooltip(
                        message: 'Format ${pr.versionFormat} : migré à l\'ouverture',
                        child: Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: p.bordure),
                          ),
                          child: Text('V${pr.versionFormat}',
                              style: TextStyle(fontSize: 10, color: p.texteFaible)),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 3),
                  Text('${pr.nbRails} rails · modifié le ${_date(pr.modifie)}',
                      style: TextStyle(fontSize: 12, color: p.texteFaible)),
                ]),
              ),
              IconButton(
                tooltip: 'Supprimer',
                icon: IconeFine(Ic.poubelle, taille: 17, couleur: p.texteFaible),
                onPressed: () async {
                  if (await confirmer(context, 'Supprimer « ${pr.nom} » ?\n(une sauvegarde est gardée : bouton « Sauvegardes »)')) {
                    final s = await Storage.lireProjet(pr.id);
                    if (s != null) await Sauvegardes.sauvegarder(pr.id, s, motif: 'avant-suppression');
                    await Storage.supprimerProjet(pr.id);
                    await _charger();
                  }
                },
              ),
            ]),
          ),
        );
        return i == 0 ? AncreTuto('accueil-reseau-0', child: ligne) : ligne;
      },
    );
  }
}
