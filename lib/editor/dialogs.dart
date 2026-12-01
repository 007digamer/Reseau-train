import 'package:flutter/material.dart';

import '../model/layout.dart';
import '../theme/icones.dart';
import '../theme/theme.dart';
import '../widgets/num_field.dart';
import 'editor_controller.dart';

Future<bool> confirmer(BuildContext context, String message) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
      ],
    ),
  );
  return r == true;
}

Future<String?> demanderTexte(BuildContext context, String titre, String initial) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titre),
      content: TextField(controller: ctl, autofocus: true,
          decoration: decoChamp(context),
          onSubmitted: (v) => Navigator.pop(ctx, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('OK')),
      ],
    ),
  );
}

void afficherListe(BuildContext context, String titre, List<String> lignes) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titre),
      content: SizedBox(
        width: 560,
        child: lignes.isEmpty
            ? const Text('Rien à signaler.')
            : ListView(
                shrinkWrap: true,
                children: [for (final l in lignes) ListTile(dense: true, title: Text(l))]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
    ),
  );
}

// ----------------------------------------------------------------- support
Future<void> dialogueSupport(BuildContext context, EditorController c) async {
  final rects = c.layout.support
      .map((r) => RectSupport(r.x, r.y, r.largeur, r.hauteur))
      .toList();
  var aVerifier = c.layout.supportAVerifier;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Support du réseau (mm)'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < rects.length; i++)
                Padding(
                  key: ObjectKey(rects[i]),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    SizedBox(width: 30, child: Text('#${i + 1}')),
                    NumField(label: 'X', value: rects[i].x, immediat: true, largeur: 100,
                        onChanged: (v) => rects[i].x = v ?? 0),
                    const SizedBox(width: 6),
                    NumField(label: 'Y', value: rects[i].y, immediat: true, largeur: 100,
                        onChanged: (v) => rects[i].y = v ?? 0),
                    const SizedBox(width: 6),
                    NumField(label: 'Largeur', value: rects[i].largeur, immediat: true,
                        largeur: 110, onChanged: (v) => rects[i].largeur = v ?? 0),
                    const SizedBox(width: 6),
                    NumField(label: 'Hauteur', value: rects[i].hauteur, immediat: true,
                        largeur: 110, onChanged: (v) => rects[i].hauteur = v ?? 0),
                    IconButton(
                        onPressed: () => setS(() => rects.removeAt(i)),
                        icon: const IconeFine(Ic.poubelle, taille: 17)),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setS(() => rects.add(RectSupport(0, 0, 1000, 600))),
                  icon: const IconeFine(Ic.plus, taille: 16),
                  label: const Text('Ajouter un rectangle'),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: aVerifier,
                title: const Text('Cotes à vérifier'),
                onChanged: (v) => setS(() => aVerifier = v ?? false),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Valider')),
        ],
      ),
    ),
  );
  if (ok == true) c.remplacerSupport(rects, aVerifier);
}

// ----------------------------------------------------------------- niveaux
Future<void> dialogueNiveaux(BuildContext context, EditorController c) async {
  final niveaux = c.layout.niveaux.map((n) => Niveau(n.id, n.nom, n.altitude)).toList();
  var prochainId = c.nouvelIdNiveau();
  final utilises = c.layout.rails.map((r) => r.niveau).toSet();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Niveaux'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < niveaux.length; i++)
                Padding(
                  key: ObjectKey(niveaux[i]),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: niveaux[i].nom,
                        decoration: decoChamp(ctx, label: 'Nom'),
                        onChanged: (v) => niveaux[i].nom = v,
                      ),
                    ),
                    const SizedBox(width: 8),
                    NumField(label: 'Altitude', suffixe: 'mm', immediat: true,
                        value: niveaux[i].altitude,
                        onChanged: (v) => niveaux[i].altitude = v ?? 0),
                    IconButton(
                      tooltip: utilises.contains(niveaux[i].id)
                          ? 'Les rails seront déplacés sur le premier niveau'
                          : 'Supprimer',
                      onPressed: niveaux.length <= 1
                          ? null
                          : () => setS(() => niveaux.removeAt(i)),
                      icon: const IconeFine(Ic.poubelle, taille: 17),
                    ),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setS(() {
                    niveaux.add(Niveau(prochainId, 'Niveau $prochainId', 0));
                    prochainId++;
                  }),
                  icon: const IconeFine(Ic.plus, taille: 16),
                  label: const Text('Ajouter un niveau'),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Valider')),
        ],
      ),
    ),
  );
  if (ok == true) c.remplacerNiveaux(niveaux);
}

// ----------------------------------------------------------------- interfaces
Future<void> dialogueInterfaces(BuildContext context, EditorController c) async {
  final liste = c.layout.interfaces
      .map((i) => InterfaceArduino(i.id,
          nom: i.nom, carte: i.carte, liaison: i.liaison, adresse: i.adresse))
      .toList();
  double? vMin = c.layout.tensionMinV, vMax = c.layout.tensionMaxV;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Interfaces Arduino / ESP32'),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Text('Tension d\'alimentation : '),
                NumField(label: 'min', suffixe: 'V', immediat: true, largeur: 90,
                    value: vMin, onChanged: (v) => vMin = v),
                const SizedBox(width: 8),
                NumField(label: 'max', suffixe: 'V', immediat: true, largeur: 90,
                    value: vMax, onChanged: (v) => vMax = v),
              ]),
              const SizedBox(height: 12),
              for (var i = 0; i < liste.length; i++)
                Padding(
                  key: ObjectKey(liste[i]),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    SizedBox(width: 30, child: Text(liste[i].id)),
                    Expanded(
                      child: TextFormField(
                        initialValue: liste[i].nom,
                        decoration: decoChamp(ctx, label: 'Nom'),
                        onChanged: (v) => liste[i].nom = v,
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: liste[i].carte,
                      items: const [
                        DropdownMenuItem(value: 'uno', child: Text('Uno')),
                        DropdownMenuItem(value: 'mega', child: Text('Mega')),
                        DropdownMenuItem(value: 'esp32', child: Text('ESP32')),
                      ],
                      onChanged: (v) => setS(() {
                        liste[i].carte = v ?? 'mega';
                        liste[i].liaison = liste[i].carte == 'esp32' ? 'wifi' : 'usb';
                      }),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: liste[i].liaison,
                      items: const [
                        DropdownMenuItem(value: 'usb', child: Text('USB (câble)')),
                        DropdownMenuItem(value: 'wifi', child: Text('Wi-Fi')),
                      ],
                      onChanged: (v) => setS(() => liste[i].liaison = v ?? 'usb'),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 130,
                      child: TextFormField(
                        initialValue: liste[i].adresse,
                        decoration: decoChamp(ctx, label: 'Port / IP'),
                        onChanged: (v) => liste[i].adresse = v,
                      ),
                    ),
                    IconButton(
                        onPressed: () => setS(() => liste.removeAt(i)),
                        icon: const IconeFine(Ic.poubelle, taille: 17)),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setS(() => liste.add(InterfaceArduino(c.nouvelIdInterface()))),
                  icon: const IconeFine(Ic.plus, taille: 16),
                  label: const Text('Ajouter une interface'),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Valider')),
        ],
      ),
    ),
  );
  if (ok == true) c.remplacerInterfaces(liste, vMin ?? 10, vMax ?? 16);
}

// ----------------------------------------------------------------- sections
void dialogueSections(BuildContext context, EditorController c) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sections d\'alimentation'),
      content: SizedBox(
        width: 620,
        child: ListenableBuilder(
          listenable: c,
          builder: (ctx, _) => c.layout.sections.isEmpty
              ? const Text('Aucune section (plan vide).')
              : ListView(shrinkWrap: true, children: [
                  for (final s in c.layout.sections)
                    ListTile(
                      key: ValueKey(s.id),
                      leading: InkWell(
                        onTap: () => c.couleurSuivante(s.id),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                              color: c.couleurSection(s.id),
                              borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                      title: TextFormField(
                        initialValue: s.nom,
                        decoration: decoChamp(ctx, label: 'Nom (id ${s.id})'),
                        onFieldSubmitted: (v) => c.renommerSection(s.id, v),
                      ),
                      subtitle: Text(
                          '${s.rails.length} rail(s) · alim : ${s.alimentations.isEmpty ? 'aucune' : s.alimentations.join(', ')}'
                          '${(c.topo.avertissementsSection[s.id] ?? const []).isEmpty ? '' : '\n⚠ ${c.topo.avertissementsSection[s.id]!.join(' ; ')}'}'),
                    ),
                ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
    ),
  );
}

// ----------------------------------------------------------------- aller à
/// « Aller à » : place la sélection en (X, Y, angle) exacts ; sans sélection,
/// centre la vue sur (X, Y).
Future<void> dialogueAllerA(BuildContext context, EditorController c) async {
  final pos = c.positionSelection();
  final centre = c.versMonde(Offset(c.taille.width / 2, c.taille.height / 2));
  double? x = double.parse((pos?.x ?? centre.dx).toStringAsFixed(1));
  double? y = double.parse((pos?.y ?? centre.dy).toStringAsFixed(1));
  double? angle = pos == null ? null : double.parse(pos.angle.toStringAsFixed(1));
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = Pal.of(ctx);
      return AlertDialog(
        title: Text(pos == null ? 'Centrer la vue sur' : 'Placer la sélection'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              NumField(label: 'X', suffixe: 'mm', immediat: true, value: x, onChanged: (v) => x = v),
              NumField(label: 'Y', suffixe: 'mm', immediat: true, value: y, onChanged: (v) => y = v),
              if (pos != null)
                NumField(
                    label: 'Angle', suffixe: '°', immediat: true, value: angle, onChanged: (v) => angle = v),
            ]),
            const SizedBox(height: 10),
            Text(
              pos == null
                  ? 'Aucune sélection : la vue est centrée sur ce point.'
                  : pos.centre
                      ? 'Le centre de la sélection est placé en (X, Y). L\'angle est celui de ${c.railAncre?.id}.'
                      : 'L\'extrémité c0 du rail est placée en (X, Y).',
              style: TextStyle(fontSize: 12, color: p.texteDoux),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aller')),
        ],
      );
    },
  );
  if (ok != true) return;
  if (pos == null) {
    c.centrerVue(Offset(x ?? centre.dx, y ?? centre.dy));
  } else {
    c.placerSelection(x: x, y: y, angle: angle);
    c.centrerVue(c.centreSelection());
  }
}
