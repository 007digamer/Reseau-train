// Onglet NFC : identification des tags. La lecture tourne tant que l'onglet est
// ouvert ; l'arrivée d'un tag ouvre sa fiche.
import 'dart:async';

import 'package:flutter/material.dart';

import '../editor/editor_controller.dart';
import '../logic/calibrage.dart';
import '../logic/presence_tag.dart';
import '../logic/protocole.dart';
import '../model/fiche.dart';
import '../model/trains.dart';
import '../services/fiches.dart';
import '../services/liaison.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../tutoriel/ancres.dart';
import 'carnet_ui.dart';
import 'documents_screen.dart';
import 'fiche_page.dart';
import 'nfc_avance.dart';

class NfcView extends StatefulWidget {
  const NfcView({super.key, required this.c, required this.actif, this.liaison, this.depot, this.horloge});
  final EditorController c;
  final bool actif; // onglet affiché
  final Liaison? liaison;
  final DepotFiches? depot;
  final DateTime Function()? horloge;

  @override
  State<NfcView> createState() => _NfcViewState();
}

class _NfcViewState extends State<NfcView> {
  late final Liaison liaison = widget.liaison ?? Liaison.instance;
  late final DepotFiches depot = widget.depot ?? DepotFichiers.instance;
  final PresenceTag _presence = PresenceTag();
  StreamSubscription<MessageCarte>? _abo;
  Timer? _minuterie;
  int _tops = 0;
  bool _pause = false; // lecture suspendue par l'utilisateur
  List<FicheTag> _fiches = [];
  SuiviFiche? _suivi; // fiche ouverte
  Route<void>? _route;

  DateTime _maintenant() => (widget.horloge ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _abo = liaison.messages.listen(_surMessage);
    liaison.addListener(_surLiaison);
    depot.addListener(_recharger);
    if (widget.actif) _demarrer();
  }

  @override
  void didUpdateWidget(NfcView ancien) {
    super.didUpdateWidget(ancien);
    if (widget.actif == ancien.actif) return;
    if (widget.actif) {
      _demarrer();
    } else {
      _minuterie?.cancel();
      _minuterie = null;
      _presence.oublier();
    }
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    _abo?.cancel();
    liaison.removeListener(_surLiaison);
    depot.removeListener(_recharger);
    super.dispose();
  }

  void _demarrer() {
    _pause = false;
    _tops = 0;
    _minuterie?.cancel();
    _minuterie = Timer.periodic(const Duration(seconds: 1), (_) {
      if (++_tops % 3 == 0) _connecterSiBesoin();
      if (mounted) setState(() {});
    });
    // Après la construction : la connexion notifie les écouteurs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _connecterSiBesoin();
      _recharger();
      if (liaison.mode == ModeLiaison.usb) liaison.actualiserPorts();
    });
  }

  void _connecterSiBesoin() {
    if (widget.actif && !_pause && liaison.etat == EtatLiaison.coupee) liaison.connecter();
  }

  void _surLiaison() {
    // Permission USB refusée : ne pas redemander en boucle.
    if (liaison.message.contains('refusée')) _pause = true;
    if (mounted) setState(() {});
  }

  Future<void> _recharger() async {
    try {
      final l = await depot.lister();
      if (mounted) setState(() => _fiches = l);
    } catch (_) {
      // dossier inaccessible : la liste reste vide
    }
  }

  void _surMessage(MessageCarte m) {
    if (!widget.actif || !mounted || m.type != TypeMessage.uid) return;
    final arrive = _presence.lire(m.id, _maintenant());
    setState(() {});
    if (arrive) _arrivee(m.id);
  }

  void _arrivee(String uid) {
    final s = _suivi;
    if (s == null) {
      _ouvrir(uid);
    } else if (s.uid == uid) {
      s.autre.value = null;
    } else if (!s.edition && (_route?.isCurrent ?? false)) {
      _ouvrir(uid, remplacer: true);
    } else {
      s.autre.value = uid; // saisie en cours : on propose sans rien fermer
    }
  }

  Future<void> _ouvrir(String uid, {bool remplacer = false}) async {
    final s = SuiviFiche(uid);
    _suivi = s;
    final route = MaterialPageRoute<void>(
      builder: (_) => FichePage(
        c: widget.c,
        depot: depot,
        suivi: s,
        onOuvrirAutre: (u) => _ouvrir(u, remplacer: true),
      ),
    );
    _route = route;
    final nav = Navigator.of(context);
    await (remplacer ? nav.pushReplacement<void, void>(route) : nav.push(route));
    if (identical(_suivi, s)) {
      _suivi = null;
      _route = null;
    }
  }

  Future<void> _avance() async {
    final uid = await Navigator.of(context).push(MaterialPageRoute<String>(
      builder: (_) => NfcAvance(c: widget.c, liaison: liaison, depot: depot),
    ));
    if (uid != null && mounted) await _ouvrir(uid);
  }

  Future<void> _reconnecter(void Function() reglage) async {
    await liaison.deconnecter();
    liaison.regler(reglage);
    await liaison.sauver();
    _pause = false;
    if (mounted) _connecterSiBesoin();
  }

  Widget _reglages(Pal p) {
    final wifi = liaison.mode == ModeLiaison.wifi;
    final couleur = switch (liaison.etat) {
      EtatLiaison.prete => p.succes,
      EtatLiaison.connexion => p.attention,
      EtatLiaison.coupee => p.texteFaible,
    };
    final port = liaison.ports.where((x) => x.nom == liaison.portUsb).firstOrNull ?? liaison.ports.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SegmentedButton<ModeLiaison>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ModeLiaison.usb, label: Text('USB')),
            ButtonSegment(value: ModeLiaison.wifi, label: Text('Wi-Fi')),
          ],
          selected: {liaison.mode},
          onSelectionChanged: (v) => _reconnecter(() => liaison.mode = v.first),
        ),
        if (wifi)
          SizedBox(
            width: 180,
            child: TextFormField(
              key: const ValueKey('nfc-adresse'),
              initialValue: liaison.hote,
              decoration: decoChamp(context, label: 'Adresse de l\'ESP32'),
              onFieldSubmitted: (v) => _reconnecter(() => liaison.hote = v.trim()),
            ),
          )
        else ...[
          DropdownButton<String>(
            value: port?.nom,
            hint: const Text('Aucune carte USB'),
            items: [
              for (final n in {for (final x in liaison.ports) x.nom}) DropdownMenuItem(value: n, child: Text(n))
            ],
            onChanged: (v) => _reconnecter(() => liaison.portUsb = v),
          ),
          IconButton(tooltip: 'Actualiser les ports', onPressed: liaison.actualiserPorts, icon: const Icon(Icons.refresh)),
        ],
        if (_pause)
          FilledButton(
              onPressed: () {
                setState(() => _pause = false);
                _connecterSiBesoin();
              },
              child: const Text('Reprendre la lecture'))
        else
          OutlinedButton(
              onPressed: () {
                setState(() => _pause = true);
                liaison.deconnecter();
              },
              child: const Text('Suspendre')),
        TextButton.icon(onPressed: _avance, icon: const Icon(Icons.tune, size: 18), label: const Text('Avancé')),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Icon(Icons.circle, size: 10, color: couleur),
        const SizedBox(width: 8),
        Expanded(child: Text(liaison.message, style: TextStyle(fontSize: 12.5, color: p.texteDoux))),
      ]),
    ]);
  }

  Widget _lecteur(Pal p) {
    final uid = _presence.present(_maintenant());
    final (titre, detail) = liaison.muette
        ? (
            'La carte ne répond pas',
            'Le port reste ouvert pour ne pas la redémarrer. Vérifiez le croquis téléversé (refaites-le avec '
                'cette version) et le câblage du PN532, puis « Reconnecter ».'
          )
        : !liaison.prete
        ? (
            _pause ? 'Lecture suspendue' : 'Recherche du lecteur…',
            'Branchez la carte portant le lecteur PN532 (câblage et croquis dans « Avancé »).'
          )
        : liaison.lecteurNfc == false
        ? ('Lecteur PN532 en défaut', 'La carte répond, mais pas le lecteur : ${liaison.messageNfc}')
        : uid == null
            ? ('Approchez un tag', 'Lecture en continu. Le croquis de la carte doit inclure le lecteur NFC.')
            : ('Tag posé', uid);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: uid == null ? p.bordure : p.succes)),
      child: Row(children: [
        IconeFine(Ic.nfc, taille: 40, couleur: liaison.prete ? p.texte : p.texteFaible),
        const SizedBox(width: 18),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titre, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 20, color: p.texte)),
            const SizedBox(height: 4),
            Text(detail, style: TextStyle(fontSize: 13, color: p.texteDoux)),
          ]),
        ),
        if (uid != null) FilledButton(onPressed: () => _ouvrir(uid), child: const Text('Ouvrir la fiche')),
        if (liaison.muette)
          FilledButton(onPressed: () => _reconnecter(() {}), child: const Text('Reconnecter')),
      ]),
    );
  }

  /// V5.5 : vitesses apprises d'un train, par puissance, en mm/s et en km/h à l'échelle.
  Widget _vitesses(Pal p, TrainSimple t) {
    final v = vitessesMoyennes(t);
    String fmt(double x) => x.toStringAsFixed(0);
    return Padding(
      key: ValueKey('vitesses-${t.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.nom),
        if (v.isEmpty)
          Text('Rien d\'appris : faites rouler le train sur au moins deux ILS.',
              style: TextStyle(fontSize: 12, color: p.texteFaible))
        else ...[
          Text(
              'Moyenne : ${fmt(v.map((e) => e.$2).reduce((a, b) => a + b) / v.length)} mm/s '
              '(≈ ${fmt(kmhEchelle(v.map((e) => e.$2).reduce((a, b) => a + b) / v.length))} km/h à l\'échelle)',
              style: TextStyle(fontSize: 12, color: p.texteDoux)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final (pct, mm) in v)
              Chip(label: Text('$pct % : ${fmt(mm)} mm/s · ${fmt(kmhEchelle(mm))} km/h')),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final connus = {for (final f in _fiches) f.uid};
    // Tags nommés dans ce réseau mais sans fiche.
    final List<TagNfc> sansFiche = [
      for (final t in widget.c.layout.tags)
        if (!connus.contains(t.uid)) t
    ];
    Widget ligne(String uid, String titre, String sousTitre) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: IconeFine(Ic.nfc, couleur: p.texteDoux),
          title: Text(titre),
          subtitle: Text(sousTitre, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => _ouvrir(uid),
        );
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AncreTuto('trains-reglages', child: _reglages(p)),
            const SizedBox(height: 16),
            AncreTuto('trains-lecteur', child: _lecteur(p)),
            const SizedBox(height: 12),
            ListTile(
              key: const ValueKey('trains-documents'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.description_outlined, color: p.texteDoux),
              title: const Text('Documents'),
              subtitle: const Text('Notices en images, avec recherche dans le texte'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DocumentsScreen())),
            ),
            const SizedBox(height: 12),
            if (widget.c.layout.trains.isNotEmpty) ...[
              Text('Carnet d\'entretien', style: Theme.of(context).textTheme.titleMedium),
              for (final t in widget.c.layout.trains)
                ListTile(
                  key: ValueKey('carnet-${t.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(t.aEntretenir ? Icons.build_circle : Icons.train_outlined,
                      color: t.aEntretenir ? p.attention : p.texteDoux),
                  title: Text(t.nom),
                  subtitle: Text(t.aEntretenir
                      ? 'À entretenir : ${distance(t.depuisEntretienMm)} depuis le dernier'
                      : '${distance(t.distanceMm)} parcourus'),
                  onTap: () async {
                    await ouvrirCarnet(context, widget.c, t);
                    if (mounted) setState(() {});
                  },
                ),
              const SizedBox(height: 20),
            ],
            if (widget.c.layout.trains.isNotEmpty) ...[
              Text('Vitesses moyennes', style: Theme.of(context).textTheme.titleMedium),
              for (final t in widget.c.layout.trains) _vitesses(p, t),
              const SizedBox(height: 20),
            ],
            Text('Fiches (${_fiches.length + sansFiche.length})', style: Theme.of(context).textTheme.titleMedium),
            if (_fiches.isEmpty && sansFiche.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Aucune fiche. Posez un tag sur le lecteur pour en créer une.',
                    style: TextStyle(color: p.texteFaible)),
              ),
            for (final f in _fiches) ligne(f.uid, f.titre.trim().isEmpty ? '(sans titre)' : f.titre, f.uid),
            for (final t in sansFiche) ligne(t.uid, t.nom.isEmpty ? '(sans nom)' : t.nom, '${t.uid} — fiche à remplir'),
          ]),
        ),
      ),
    ]);
  }
}
