// Dessin de la vue de câblage.
part of 'cablage_view.dart';

Color _couleurType(String t, Pal p) => switch (t) {
      'gpio' => const Color(0xFF2E86C1),
      'v5' || 'v3' || 'v12' || 'vin' || 'puissance' => const Color(0xFFC0392B),
      'gnd' => const Color(0xFF444444),
      'logique' || 'vcc' => const Color(0xFF8E44AD),
      'sortie' || 'rail' => const Color(0xFFE67E22),
      'contact' => const Color(0xFF16A085),
      'charge' => const Color(0xFFF1C40F),
      'ac' => const Color(kCouleurFilAc),
      'bobine' || 'moteur' => const Color(0xFFE67E22),
      'signal' => const Color(0xFF27AE60),
      'commun' => const Color(0xFF444444),
      _ => p.texteFaible,
    };

Color _couleurAlim(String type) => type == 'alim_16vac' ? const Color(kCouleurFilAc) : const Color(0xFFC0392B);

class _PeintreCablage extends CustomPainter {
  _PeintreCablage(this.s, this.p);
  final _CablageViewState s;
  final Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    final c = s.c;
    canvas.drawRect(Offset.zero & size, Paint()..color = p.canvas);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(s._pan.dx, s._pan.dy);
    canvas.scale(s._echelle);
    final px = 1 / s._echelle;

    if (s._afficherPlan) {
      for (final r in c.layout.support) {
        final rect = Rect.fromLTWH(r.x, r.y, r.largeur, r.hauteur);
        canvas.drawRect(rect, Paint()..color = p.supportFond.withAlpha(0x80));
        canvas.drawRect(rect, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = px
          ..color = p.supportBord);
      }
      for (final r in c.layout.rails) {
        final dp = cheminsDe(c.def(r.defId));
        canvas.save();
        canvas.translate(r.x, r.y);
        canvas.rotate(r.cap * kDegToRad);
        final trait = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c.def(r.defId).ballast
          ..color = p.ballastNeutre.withAlpha(0x55);
        for (final path in dp.centres) {
          canvas.drawPath(path, trait);
        }
        trait
          ..strokeWidth = math.max(1.2, px)
          ..color = p.railInactif;
        for (final path in dp.centres) {
          canvas.drawPath(path, trait);
        }
        canvas.restore();
      }
    }

    final cab = s.cab;
    Fil? choisi;
    final visibles = <String, Fil>{};
    for (final f in cab.fils) {
      if (f.id == s._filSel) {
        choisi = f;
      } else if (!s._enEtiquettes(f)) {
        visibles[f.id] = f;
      }
    }
    // V6.5.1 : un réseau se dessine d'un bloc (tronc commun et points de dérivation).
    final groupes = [...s._reseaux];
    final groupes0 = {for (final g in groupes) ...g};
    groupes.addAll([for (final id in visibles.keys) if (!groupes0.contains(id)) [id]]);
    for (final g in groupes) {
      _reseau(canvas, [for (final id in g) if (visibles[id] != null) visibles[id]!], px);
    }
    for (final z in cab.zones) {
      _zone(canvas, z, px);
    }
    for (final k in cab.composants) {
      _composant(canvas, k, px);
    }
    for (final e in s._etiquettes) {
      _longFil(canvas, e, px);
    }
    // Fil sélectionné au premier plan, avec ses poignées.
    if (choisi != null) _filSelectionne(canvas, choisi, px);

    // Points électriques des rails, alimentations.
    for (final b in s._bornes()) {
      if (b.borne.genre == GenreBorne.composant) continue;
      final cabl = cab.filsDe(b.borne).isNotEmpty;
      canvas.drawCircle(b.monde, math.max(3.0, 4 * px), Paint()
        ..color = _couleurType(b.type, p)
        ..style = cabl ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, px));
    }
    // Problèmes : halo sur les bornes concernées.
    for (final pb in s._problemes) {
      if (pb.niveau == Gravite.info) continue;
      for (final b in pb.bornes) {
        final o = s._positionBorne(b);
        if (o == null) continue;
        canvas.drawCircle(o, 7, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, 1.5 * px)
          ..color = pb.niveau == Gravite.erreur ? p.danger : p.attention);
      }
    }
    // Fil en cours de tirage.
    final d = s._debut;
    final bout = d == null ? null : s._bout(d);
    if (bout != null) {
      canvas.drawCircle(bout.p, 8, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 2 * px)
        ..color = p.accent);
      final pts = s._coudesEnCours;
      if (pts.isNotEmpty) {
        _polyligne(canvas, tracerFil(bout, BoutFil(pts.last), pts.sublist(0, pts.length - 1)),
            p.accent, math.max(2.0, 2.2 * px));
        for (final q in pts) {
          canvas.drawCircle(q, 4 * px, Paint()..color = p.accent);
        }
      }
    }
    canvas.restore();
  }

  void _polyligne(Canvas canvas, List<Offset> t, Color col, double largeur) {
    final path = Path()..moveTo(t.first.dx, t.first.dy);
    for (final q in t.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = largeur
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = col);
  }

  void _reseau(Canvas canvas, List<Fil> fils, double px) {
    final traces = <List<Offset>>[];
    final couleurs = <int>[];
    for (final f in fils) {
      final t = s._trace(f);
      if (t == null) continue;
      traces.add(t);
      couleurs.add(f.couleur);
    }
    // Liseré d'abord pour tout le réseau : les croisements avec les autres
    // restent lisibles sans couper les dérivations.
    for (final t in traces) {
      _polyligne(canvas, t, p.canvas, math.max(4.0, 4.4 * px));
    }
    for (var i = 0; i < traces.length; i++) {
      _polyligne(canvas, traces[i], Color(couleurs[i]), math.max(2.0, 2.2 * px));
    }
    if (traces.length < 2) return;
    for (final q in jonctions(traces)) {
      canvas.drawCircle(q, math.max(3.4, 3.6 * px), Paint()..color = Color(couleurs.first));
    }
  }

  void _longFil(Canvas canvas, _Etiquette e, double px) {
    final col = Color(e.couleur);
    _polyligne(canvas, [e.broche, e.depart, e.rect.center], col, math.max(2.0, 2.2 * px));
    final r = RRect.fromRectAndRadius(e.rect, const Radius.circular(3));
    canvas.drawRRect(r, Paint()..color = p.surface);
    canvas.drawRRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, px)
      ..color = col);
    final tp = TextPainter(
      text: TextSpan(text: e.texte, style: TextStyle(fontSize: 6.5, color: p.texte)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: e.rect.width - 4);
    tp.paint(canvas, e.rect.center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  void _filSelectionne(Canvas canvas, Fil f, double px) {
    final t = s._trace(f);
    if (t == null) return;
    _polyligne(canvas, t, p.accent.withAlpha(0x66), math.max(8.0, 10 * px));
    _polyligne(canvas, t, Color(f.couleur), math.max(3.0, 3.2 * px));
    for (final q in [t.first, t.last]) {
      canvas.drawCircle(q, math.max(5.0, 6 * px), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, 2 * px)
        ..color = p.accent);
    }
    // Poignées de segment (petit trait au milieu).
    for (var i = 0; i + 1 < t.length; i++) {
      final v = t[i + 1] - t[i];
      if (v.distance < 24 * px) continue;
      final m = (t[i] + t[i + 1]) / 2;
      final u = v / v.distance;
      canvas.drawLine(m - u * 6 * px, m + u * 6 * px, Paint()
        ..strokeWidth = 6 * px
        ..strokeCap = StrokeCap.round
        ..color = p.accent);
    }
    for (var i = 0; i < f.points.length; i++) {
      final actif = i == s._coudeSel;
      canvas.drawCircle(f.points[i], (actif ? 8 : 6) * px, Paint()..color = actif ? p.accent : p.surface);
      canvas.drawCircle(f.points[i], (actif ? 8 : 6) * px, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * px
        ..color = p.accent);
    }
  }

  void _composant(Canvas canvas, ComposantInstance k, double px) {
    final d = k.def;
    if (d == null) return;
    final cab = s.cab;
    final alim = d.categorie == 'alimentation';
    // Boîtier, dans le repère local tourné.
    canvas.save();
    canvas.translate(k.centre.dx, k.centre.dy);
    canvas.rotate(k.rotation * kDegToRad);
    canvas.translate(-d.largeur / 2, -d.hauteur / 2);
    final rect = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, d.largeur, d.hauteur), const Radius.circular(5));
    if (k.id == s._compSel) canvas.drawRRect(rect.inflate(3 * px), Paint()..color = p.selection);
    canvas.drawRRect(rect, Paint()..color = p.surface);
    if (alim) {
      canvas.save();
      canvas.clipRRect(rect);
      canvas.drawRect(Rect.fromLTWH(0, 0, d.largeur, kEnteteComposant), Paint()..color = _couleurAlim(k.type).withAlpha(0x33));
      canvas.restore();
    }
    canvas.drawRRect(rect, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(alim ? 2.2 : 1.5, 1.2 * px)
      ..color = alim ? _couleurAlim(k.type) : p.bordureForte);
    if (k.type == 'bouton') {
      final centre = Offset(d.largeur / 2, d.hauteur - 13);
      canvas.drawCircle(centre, 6, Paint()..color = p.accent);
      canvas.drawCircle(centre, 9, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = p.accent);
    }
    canvas.restore();

    // Textes (toujours lisibles) et broches.
    _etiquette(canvas, k, const Offset(6, 9), false, k.nom, 10, p.texte, gras: true, largeurMax: d.largeur - 10);
    final ac = k.type == 'alim_16vac';
    final tension = (k.params['tension'] as num?)?.round() ?? (ac ? 16 : 12);
    _etiquette(canvas, k, const Offset(6, 19), false,
        alim ? (ac ? '~ $tension V ALTERNATIF' : '= $tension V CONTINU') : d.nom, 6.5,
        alim ? _couleurAlim(k.type) : p.texteFaible,
        gras: alim, largeurMax: d.largeur - 10);
    if (alim) {
      _etiquette(canvas, k, Offset(14, (kEnteteComposant + d.hauteur) / 2 - 2), false, ac ? '~' : '=', 28,
          _couleurAlim(k.type), gras: true);
    }
    for (final b in d.broches) {
      final local = d.positionBroche(b.id)!;
      final o = k.positionBroche(b.id)!;
      final cabl = cab.filsDe(Borne.composant(k.id, b.id)).isNotEmpty;
      canvas.drawCircle(o, 3.2, Paint()..color = p.surface);
      canvas.drawCircle(o, 3.2, Paint()
        ..color = _couleurType(b.type, p)
        ..style = cabl ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 1.2);
      _etiquette(canvas, k, Offset(local.$1 + (b.droite ? -6 : 6), local.$2), b.droite,
          b.nom + (b.pwm ? '~' : ''), 7, p.texteDoux);
    }
  }

  /// V5.9 : zone du câblage, sous les composants.
  void _zone(Canvas canvas, ZoneCablage z, double px) {
    final col = Color(z.couleur);
    final r = z.rect;
    canvas.drawRect(r, Paint()..color = col.withAlpha(0x1C));
    canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, 2 * px)
          ..color = col.withAlpha(0xC0));
    final tp = TextPainter(
      text: TextSpan(text: z.nom, style: TextStyle(fontSize: 14, color: col, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(20, r.width - 8));
    tp.paint(canvas, r.topLeft + const Offset(6, 4));
    tp.dispose();
  }

  /// Texte ancré en un point local d'un composant, jamais à l'envers.
  void _etiquette(Canvas canvas, ComposantInstance k, Offset ancre, bool finAlignee, String t,
      double taille, Color col, {bool gras = false, double? largeurMax}) {
    final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(fontSize: taille, color: col, fontWeight: gras ? FontWeight.w600 : FontWeight.w400)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: largeurMax ?? 200);
    final o = k.versMonde(ancre);
    final angle = switch (k.rotation) { 90 => 90, 270 => -90, _ => 0 };
    final fin = finAlignee != (k.rotation == 180);
    canvas.save();
    canvas.translate(o.dx, o.dy);
    canvas.rotate(angle * kDegToRad);
    tp.paint(canvas, Offset(fin ? -tp.width : 0, -tp.height / 2));
    canvas.restore();
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _PeintreCablage o) => true;
}
