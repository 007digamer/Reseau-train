// Croquis à téléverser sur la carte pour le pilotage depuis l'application.
// V5.6 : réglages simples par défaut, réglages avancés (Wi-Fi, temps, fonctions,
// lecteur PN532) repliés, câblage et aide déduits des réglages.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_controller.dart';
import '../logic/aide_croquis.dart';
import '../logic/extensions.dart';
import '../logic/firmware.dart';
import '../model/options_croquis.dart';
import '../services/storage.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import 'televersement_ui.dart';

/// Réglages avancés affichés ou non : retenu pendant la session.
bool _avance = false;

Future<void> dialogueFirmware(BuildContext context, EditorController c, {bool nfc = false}) {
  if (nfc && !c.layout.avecNfc) c.noter(() => c.layout.avecNfc = true);
  return showDialog<void>(context: context, builder: (ctx) => _DialogueCroquis(c: c));
}

class _DialogueCroquis extends StatefulWidget {
  const _DialogueCroquis({required this.c});
  final EditorController c;

  @override
  State<_DialogueCroquis> createState() => _DialogueCroquisState();
}

class _DialogueCroquisState extends State<_DialogueCroquis> {
  EditorController get c => widget.c;
  String? _carte;
  bool _codePont = false;
  int _gen = 0; // change au « rétablir » : les champs reprennent leur valeur

  @override
  void initState() {
    super.initState();
    _carte = carteMaitre(c.layout)?.id;
    for (final k in c.layout.cablage.composants) {
      if ((k.def?.estCarte ?? false) && _carte == null) _carte = k.id;
    }
  }

  void _maj(void Function() f) {
    c.noter(f);
    if (mounted) setState(() {});
  }

  void _aide(String cle) {
    final a = kAideOptions[cle];
    if (a == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(a.titre),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: Text(a.texte, style: const TextStyle(height: 1.4)))),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Widget _info(String cle) => IconButton(
        key: ValueKey('aide-$cle'),
        tooltip: 'Que fait ce réglage ?',
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        icon: const IconeFine(Ic.info, taille: 16),
        onPressed: () => _aide(cle),
      );

  Widget _case(String cle, String titre, bool v, void Function(bool) f, {Key? key}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Checkbox(key: key ?? ValueKey('opt-$cle'), value: v, onChanged: (x) => _maj(() => f(x ?? false))),
        Text(titre),
        _info(cle),
      ]);

  Widget _nombre(String cle, String titre, int valeur, int min, int max, void Function(int) f, {String? unite}) {
    return SizedBox(
      width: 250,
      child: Row(children: [
        Expanded(
          child: TextFormField(
            key: ValueKey('opt-$cle-$_gen'),
            initialValue: '$valeur',
            keyboardType: TextInputType.number,
            autovalidateMode: AutovalidateMode.always,
            validator: (v) {
              final n = int.tryParse(v ?? '');
              return n == null || n < min || n > max ? '$min à $max' : null;
            },
            decoration: decoChamp(context, label: titre, suffixe: unite),
            onChanged: (v) {
              final n = int.tryParse(v);
              if (n != null && n >= min && n <= max) _maj(() => f(n));
            },
          ),
        ),
        _info(cle),
      ]),
    );
  }

  Widget _texte(String cle, String titre, String valeur, void Function(String) f,
      {String? Function(String)? verif, String? indice, String? aide}) {
    return SizedBox(
      width: 250,
      child: Row(children: [
        Expanded(
          child: TextFormField(
            key: ValueKey('opt-$cle-$_gen'),
            initialValue: valeur,
            autovalidateMode: AutovalidateMode.always,
            validator: verif == null ? null : (v) => verif(v ?? ''),
            decoration: decoChamp(context, label: titre, indice: indice),
            onChanged: (v) => _maj(() => f(v.trim())),
          ),
        ),
        _info(aide ?? cle),
      ]),
    );
  }

  Widget _section(String titre, List<Widget> enfants, {String? sousTitre}) {
    final p = Pal.of(context);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: ValueKey('section-$titre'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        title: Text(titre, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 16, color: p.texte)),
        subtitle: sousTitre == null ? null : Text(sousTitre, style: TextStyle(fontSize: 12, color: p.texteDoux)),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [Wrap(spacing: 16, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: enfants)],
      ),
    );
  }

  Widget _banniere(Color couleur, String texte, {Key? key, double hauteur = 80}) => Container(
        key: key,
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            color: couleur.withAlpha(30), border: Border.all(color: couleur), borderRadius: BorderRadius.circular(8)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: hauteur),
          child: SingleChildScrollView(child: Text(texte, style: TextStyle(fontSize: 12, color: couleur))),
        ),
      );

  Widget _tableau(List<List<String>> lignes) {
    final p = Pal.of(context);
    return Table(
      border: TableBorder.all(color: p.bordure),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (var i = 0; i < lignes.length; i++)
          TableRow(
            decoration: BoxDecoration(color: i == 0 ? p.surfaceAlt : null),
            children: [
              for (final x in lignes[i])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(x,
                      style: TextStyle(fontSize: 12.5, color: p.texte, fontWeight: i == 0 ? FontWeight.w600 : null)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _puces(List<String> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final x in l)
          Padding(padding: const EdgeInsets.only(top: 5), child: Text('•  $x', style: const TextStyle(fontSize: 13, height: 1.35))),
      ]);

  Widget _titre(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: TextStyle(fontFamily: kPoliceTitres, fontSize: 16, color: Pal.of(context).texte)),
      );

  @override
  Widget build(BuildContext context) {
    final lay = c.layout;
    final op = lay.croquis;
    final p = Pal.of(context);
    final cartes = [
      for (final k in lay.cablage.composants)
        if (k.def?.estCarte ?? false) k
    ];
    final cible = lay.carteCible; // null = carte du câblage
    final type = (cible != null && cible != 'auto') ? cible : (_carte == null ? 'arduino_mega' : lay.cablage.composant(_carte!)?.type ?? 'arduino_mega');
    final pontPossible = type == 'arduino_uno' || type == 'arduino_mega';
    final pont = pontPossible && lay.pontEsp32;
    final nfcSurEsp = pont && lay.avecNfc && op.nfcSurEsp;
    final nfcCarte = lay.avecNfc && !nfcSurEsp;
    final wifiPertinent = type == 'esp32' || pont;
    final hoteNfc = nfcSurEsp ? 'esp32' : type;
    final r = genererFirmware(lay, c.def, c.topo,
        carte: _carte, cible: cible, nfc: nfcCarte, pont: pont, opt: op);
    final codePont = pont ? croquisPontEsp32(opt: op, nfc: nfcSurEsp, typeArduino: type) : null;
    final montrerPont = pont && _codePont;
    final code = montrerPont ? codePont! : r.code;
    final problemes = [...op.verifier(), ...problemesPont(op, nfc: nfcSurEsp), ...problemesExtensions(lay)];
    final haut = (MediaQuery.of(context).size.height * 0.62).clamp(360.0, 580.0).toDouble();

    final essentiel = Wrap(spacing: 16, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (cartes.length > 1)
        Row(mainAxisSize: MainAxisSize.min, children: [
          DropdownButton<String>(
            value: _carte,
            items: [for (final k in cartes) DropdownMenuItem(value: k.id, child: Text(estExtension(k) ? '${k.nom} (extension)' : k.nom))],
            onChanged: (v) => setState(() => _carte = v),
          ),
          _info('carte'),
        ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        DropdownButton<String?>(
          key: const ValueKey('carte-cible'),
          value: cible,
          hint: const Text('Carte cible'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Carte du câblage')),
            for (final e in kCartesCibles.entries) DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            c.definirCarteCible(v);
            setState(() {});
          },
        ),
        _info('cible'),
      ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Checkbox(key: const ValueKey('avec-nfc'), value: lay.avecNfc, onChanged: (v) => _maj(() => lay.avecNfc = v ?? false)),
        const Text('Avec lecteur NFC PN532'),
        _info('nfc'),
      ]),
      if (pontPossible)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(
              key: const ValueKey('pont-esp32'),
              value: lay.pontEsp32,
              onChanged: (v) => _maj(() => lay.pontEsp32 = v ?? false)),
          const Text('Wi-Fi par pont ESP32'),
          _info('pont'),
        ]),
      if (pont && lay.avecNfc)
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('PN532 branché sur : '),
          SegmentedButton<bool>(
            key: const ValueKey('nfc-sur-esp'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<bool>(value: false, label: Text('l\'Arduino')),
              ButtonSegment<bool>(value: true, label: Text('l\'ESP32')),
            ],
            selected: {nfcSurEsp},
            onSelectionChanged: (s) => _maj(() => op.nfcSurEsp = s.first),
          ),
          _info('nfcSurEsp'),
        ]),
    ]);

    final resume = [
      if (wifiPertinent) op.station ? 'Wi-Fi : box « ${op.ssid} »' : 'Wi-Fi : réseau « ${op.ssid} » (192.168.4.1)' else 'Liaison USB ${op.debit} bauds',
      'impulsion ${op.impulsionMs} ms',
      'chien de garde ${(op.chienMs / 1000).toStringAsFixed(op.chienMs % 1000 == 0 ? 0 : 1)} s',
    ].join(' · ');

    final reglages = ListView(padding: const EdgeInsets.only(top: 8, right: 4), children: [
      essentiel,
      const SizedBox(height: 8),
      Row(children: [
        Switch(key: const ValueKey('mode-avance'), value: _avance, onChanged: (v) => setState(() => _avance = v)),
        const SizedBox(width: 6),
        const Text('Réglages avancés'),
      ]),
      if (!_avance)
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 2, bottom: 8),
          child: Text('Les valeurs par défaut conviennent à la plupart des montages.\nActuellement : $resume',
              style: TextStyle(fontSize: 12.5, color: p.texteDoux, height: 1.4)),
        ),
      if (_avance) ...[
        if (wifiPertinent)
          _section('Wi-Fi', [
            Row(mainAxisSize: MainAxisSize.min, children: [
              SegmentedButton<String>(
                key: const ValueKey('mode-wifi'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<String>(value: 'ap', label: Text('Point d\'accès')),
                  ButtonSegment<String>(value: 'station', label: Text('Ma box')),
                ],
                selected: {op.modeWifi},
                onSelectionChanged: (s) => _maj(() => op.modeWifi = s.first),
              ),
              _info('modeWifi'),
            ]),
            _texte('ssid', op.station ? 'Nom de la box' : 'Nom du réseau', op.ssid, (v) => op.ssid = v,
                verif: (v) => v.isEmpty || v.length > 32 ? '1 à 32 caractères' : null),
            _texte('cle', 'Mot de passe', op.cle, (v) => op.cle = v,
                verif: (v) => v.length < 8 || v.length > 63 ? '8 à 63 caractères' : null),
            if (op.cle == OptionsCroquis().cle)
              Text('Mot de passe par défaut, public sur GitHub : change-le puis re-téléverse le croquis.',
                  key: const ValueKey('alerte-cle'), style: TextStyle(fontSize: 12, color: Pal.of(context).attention)),
            _nombre('port', 'Port TCP', op.port, kPlagesCroquis['port']!.$1, kPlagesCroquis['port']!.$2, (n) => op.port = n),
            if (op.station) ...[
              _texte('ipFixe', 'IP fixe (facultatif)', op.ipFixe, (v) => op.ipFixe = v,
                  indice: '192.168.1.50', verif: (v) => v.isEmpty || OptionsCroquis.octets(v) != null ? null : 'format a.b.c.d'),
              _texte('passerelle', 'Passerelle (la box)', op.passerelle, (v) => op.passerelle = v,
                  indice: '192.168.1.1', aide: 'ipFixe', verif: (v) => v.isEmpty || OptionsCroquis.octets(v) != null ? null : 'format a.b.c.d'),
            ],
          ]),
        _section('Sécurité et temps', [
          _nombre('impulsionMs', 'Impulsion d\'aiguillage', op.impulsionMs, kPlagesCroquis['impulsionMs']!.$1,
              kPlagesCroquis['impulsionMs']!.$2, (n) => op.impulsionMs = n, unite: 'ms'),
          _nombre('reposMs', 'Repos entre aiguillages', op.reposMs, kPlagesCroquis['reposMs']!.$1,
              kPlagesCroquis['reposMs']!.$2, (n) => op.reposMs = n, unite: 'ms'),
          _nombre('chienMs', 'Chien de garde', op.chienMs, kPlagesCroquis['chienMs']!.$1,
              kPlagesCroquis['chienMs']!.$2, (n) => op.chienMs = n, unite: 'ms'),
          Row(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<int>(
              key: const ValueKey('opt-debit'),
              value: kDebitsCroquis.contains(op.debit) ? op.debit : 115200,
              items: [for (final d in kDebitsCroquis) DropdownMenuItem(value: d, child: Text('Liaison série : $d bauds'))],
              onChanged: (v) => _maj(() => op.debit = v ?? 115200),
            ),
            _info('debit'),
          ]),
        ], sousTitre: 'Bobines, sécurité de la traction, vitesse de la liaison'),
        _section('Fonctions incluses', [
          _case('unSeulRelais', 'Un seul relais à la fois', op.unSeulRelais, (v) => op.unSeulRelais = v),
          _case('boutons', 'Boutons physiques', op.boutons, (v) => op.boutons = v),
          _case('lumieres', 'Lumières', op.lumieres, (v) => op.lumieres = v),
          _case('feux', 'Feux', op.feux, (v) => op.feux = v),
          _case('passages', 'Passages à niveau', op.passages, (v) => op.passages = v),
          _case('detecteurs', 'Détecteurs', op.detecteurs, (v) => op.detecteurs = v),
          _case('son', 'Lecteur MP3', op.son, (v) => op.son = v),
          _case('debogage', 'Messages de débogage', op.debogage, (v) => op.debogage = v),
        ], sousTitre: 'Retirer ce que le montage n\'utilise pas allège le croquis'),
        if (lay.avecNfc)
          _section('Lecteur PN532', [
            if (hoteNfc == 'esp32') ...[
              _nombre('sda', 'SDA (GPIO)', brochesNfcAvec(hoteNfc, op).sda, 0, 39, (n) => op.sda = n),
              _nombre('scl', 'SCL (GPIO)', brochesNfcAvec(hoteNfc, op).scl, 0, 39, (n) => op.scl = n),
            ],
            _nombre('irq', 'IRQ', brochesNfcAvec(hoteNfc, op).irq, 0, 69, (n) => op.irq = n),
            _nombre('reset', 'RSTO', brochesNfcAvec(hoteNfc, op).reset, 0, 69, (n) => op.reset = n),
            _nombre('scanMs', 'Pause entre lectures', op.scanMs, kPlagesCroquis['scanMs']!.$1,
                kPlagesCroquis['scanMs']!.$2, (n) => op.scanMs = n, unite: 'ms'),
            _nombre('delaiLecture', 'Attente d\'un tag', op.delaiLecture(pont: nfcSurEsp), kPlagesCroquis['delaiLectureMs']!.$1,
                kPlagesCroquis['delaiLectureMs']!.$2, (n) => op.delaiLectureMs = n, unite: 'ms'),
            _nombre('absences', 'Lectures vides avant LIBRE', op.absences, kPlagesCroquis['absences']!.$1,
                kPlagesCroquis['absences']!.$2, (n) => op.absences = n),
          ], sousTitre: nfcSurEsp ? 'Branché sur l\'ESP32 du pont' : 'Branché sur ${nomCarte(type)}'),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('options-defaut'),
            onPressed: () => _maj(() {
              final garde = op.nfcSurEsp;
              op.remplacer(OptionsCroquis());
              op.nfcSurEsp = garde; // le choix de la carte du lecteur n'est pas un réglage avancé
              _gen++;
            }),
            child: const Text('Rétablir les réglages par défaut'),
          ),
        ),
      ],
    ]);

    final blocs = blocsCablage(op, typeCarte: type, nfcSurCarte: nfcCarte, pont: pont, nfcSurPont: nfcSurEsp);
    final cablage = ListView(padding: const EdgeInsets.only(top: 4, right: 4), children: [
      Text('Câblage propre à ces réglages. Les fils des relais, L298N, boutons… sont dans l\'assistant de montage '
          '(et en commentaire au début du croquis).',
          style: TextStyle(fontSize: 12.5, color: p.texteDoux, height: 1.4)),
      for (final b in blocs) ...[
        _titre(b.titre),
        _tableau(b.lignes),
        if (b.notes.isNotEmpty) _puces(b.notes),
      ],
    ]);

    final codeVue = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (pont)
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: SegmentedButton<bool>(
            key: const ValueKey('code-pont'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment<bool>(value: false, label: Text(nomCarte(type))),
              const ButtonSegment<bool>(value: true, label: Text('ESP32 (pont)')),
            ],
            selected: {_codePont},
            onSelectionChanged: (s) => setState(() => _codePont = s.first),
          ),
        ),
      Expanded(
        child: SingleChildScrollView(
          child: SelectableText(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
        ),
      ),
    ]);

    final guide = guideTeleversement(type, pont: pont, nfc: nfcCarte, nfcSurPont: nfcSurEsp, debit: op.debit);
    final guideEsp = pont ? guideTeleversement('esp32', nfc: nfcSurEsp, debit: op.debit) : const <String>[];
    Widget etapes(List<String> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < l.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('${i + 1}.  ${l[i]}', style: const TextStyle(fontSize: 13, height: 1.35)),
            ),
        ]);
    final aide = ListView(padding: const EdgeInsets.only(top: 4, right: 4), children: [
      _titre('Téléverser pas à pas — ${nomCarte(type)}'),
      etapes(guide),
      if (pont) ...[
        _titre('Puis l\'ESP32 du pont'),
        etapes(guideEsp.where((e) => !e.startsWith('Installer l\'IDE')).toList()),
      ],
      _titre('Dépannage'),
      for (final d in kDepannage)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedAlignment: Alignment.centerLeft,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: Text(d.symptome, style: const TextStyle(fontSize: 13.5)),
            children: [_puces(d.pistes)],
          ),
        ),
      _titre('Que fait chaque réglage ?'),
      for (final e in kAideOptions.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '${e.titre} — ', style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: e.texte),
          ]), style: const TextStyle(fontSize: 13, height: 1.35)),
        ),
    ]);

    return DefaultTabController(
      length: 4,
      child: AlertDialog(
        title: const Text('Croquis de pilotage'),
        content: SizedBox(
          width: 820,
          height: haut,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!r.adapte)
              _banniere(p.danger, '✖ Croquis inadapté à la carte cible — ne pas téléverser tel quel :\n• ${r.incompatibilites.join('\n• ')}',
                  key: const ValueKey('croquis-inadapte'), hauteur: 90),
            if (problemes.isNotEmpty)
              _banniere(p.danger, '✖ Réglages invalides :\n• ${problemes.join('\n• ')}', key: const ValueKey('reglages-invalides'), hauteur: 70),
            if (r.avertissements.isNotEmpty) _banniere(p.attention, '⚠ ${r.avertissements.join('\n⚠ ')}'),
            const TabBar(tabs: [
              Tab(text: 'Réglages'),
              Tab(text: 'Câblage'),
              Tab(text: 'Code'),
              Tab(text: 'Aide'),
            ]),
            Expanded(child: TabBarView(children: [reglages, cablage, codeVue, aide])),
          ]),
        ),
        actions: [
          if (pont && type == 'arduino_mega')
            TextButton(
                key: const ValueKey('btn-wifi-maj'),
                onPressed: () => dialogueTeleversement(context, port: op.port + 1),
                child: const Text('Envoyer par Wi-Fi…')),
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: code)), child: const Text('Copier')),
          TextButton(
              key: const ValueKey('partager-croquis'),
              onPressed: () => Storage.partager(montrerPont ? 'reseaux_pont_esp32.ino' : 'reseaux_pilotage.ino', code),
              child: const Text('Partager')),
          TextButton(
              onPressed: () => Storage.exporter(montrerPont ? 'reseaux_pont_esp32.ino' : 'reseaux_pilotage.ino', code),
              child: const Text('Enregistrer…')),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        ],
      ),
    );
  }
}
