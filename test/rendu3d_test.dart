// Rendu 3D hors Flutter : rasteriseur logiciel (peintre + remplissage de
// triangles) qui écrit des PNG. Sert à vérifier visuellement les aiguillages ;
// actif seulement si la variable d'environnement RENDU3D_OUT est définie.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/topology.dart';
import 'package:reseaux/model/layout.dart';
import 'package:reseaux/model/track_def.dart';
import 'package:reseaux/view3d/scene3d.dart';

final _crcTable = () {
  final t = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[n] = c;
  }
  return t;
}();

int _crc(List<int> d) {
  var c = 0xFFFFFFFF;
  for (final b in d) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

List<int> _chunk(String type, List<int> data) {
  final t = type.codeUnits;
  final b = BytesBuilder()
    ..add(_u32(data.length))
    ..add(t)
    ..add(data)
    ..add(_u32(_crc([...t, ...data])));
  return b.toBytes();
}

List<int> _u32(int v) => [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255];

/// PNG RVB 8 bits sans interpolation.
Uint8List png(int w, int h, Uint8List rgb) {
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw.addByte(0);
    raw.add(Uint8List.sublistView(rgb, y * w * 3, (y + 1) * w * 3));
  }
  final out = BytesBuilder()
    ..add([137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_chunk('IHDR', [..._u32(w), ..._u32(h), 8, 2, 0, 0, 0]))
    ..add(_chunk('IDAT', ZLibEncoder().convert(raw.toBytes())))
    ..add(_chunk('IEND', const []));
  return out.toBytes();
}

/// Dessine [pr] (triangles triés arrière -> avant) sur un fond uni, avec un
/// suréchantillonnage 2x2 pour des arêtes lisibles.
Uint8List rasteriser(Projection pr, int w, int h, int fond) {
  const ss = 2;
  final W = w * ss, H = h * ss;
  final buf = Int32List(W * H)..fillRange(0, W * H, fond);
  for (var i = 0; i < pr.nbTriangles; i++) {
    final ax = pr.xy[i * 6] * ss, ay = pr.xy[i * 6 + 1] * ss;
    final bx = pr.xy[i * 6 + 2] * ss, by = pr.xy[i * 6 + 3] * ss;
    final cx = pr.xy[i * 6 + 4] * ss, cy = pr.xy[i * 6 + 5] * ss;
    final col = pr.couleurs[i * 3];
    final minx = math.max(0, math.min(ax, math.min(bx, cx)).floor());
    final maxx = math.min(W - 1, math.max(ax, math.max(bx, cx)).ceil());
    final miny = math.max(0, math.min(ay, math.min(by, cy)).floor());
    final maxy = math.min(H - 1, math.max(ay, math.max(by, cy)).ceil());
    final den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
    if (den.abs() < 1e-9) continue;
    for (var y = miny; y <= maxy; y++) {
      for (var x = minx; x <= maxx; x++) {
        final px = x + 0.5, py = y + 0.5;
        final l1 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / den;
        final l2 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / den;
        final l3 = 1 - l1 - l2;
        if (l1 >= 0 && l2 >= 0 && l3 >= 0) buf[y * W + x] = col;
      }
    }
  }
  final rgb = Uint8List(w * h * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var r = 0, g = 0, b = 0;
      for (var dy = 0; dy < ss; dy++) {
        for (var dx = 0; dx < ss; dx++) {
          final c = buf[(y * ss + dy) * W + x * ss + dx];
          r += (c >> 16) & 255;
          g += (c >> 8) & 255;
          b += c & 255;
        }
      }
      final o = (y * w + x) * 3;
      rgb[o] = r ~/ (ss * ss);
      rgb[o + 1] = g ~/ (ss * ss);
      rgb[o + 2] = b ~/ (ss * ss);
    }
  }
  return rgb;
}

/// Rendu ASCII (vote majoritaire par cellule) pour lire l'image dans les
/// journaux de CI : une lettre par famille de couleur.
String ascii(Uint8List rgb, int w, int h, {int cw = 6, int ch = 12}) {
  final refs = <(String, int)>[
    (' ', 0xFF181818),
    ('.', 0xFFCFC8B8),
    ('~', 0xFFD0CBC1),
    ('~', 0xFFB5AFA3),
    ('g', 0xFF9CAD94),
    ('b', 0xFF97A8B8),
    ('o', 0xFFC9A87A),
    ('p', 0xFFB08DB5),
    ('c', 0xFF8FB5AE),
    ('#', 0xFF6E5B47),
    ('R', 0xFF454545),
    ('r', 0xFF9A958B),
    ('W', 0xFFD2D6DB),
    ('w', 0xFF6F747B),
    ('F', 0xFF26282B),
    ('M', 0xFFA9AFB6),
    ('X', 0xFF4A4F57),
    ('L', 0xFF3DAE5C),
    ('L', 0xFFE0A030),
    ('L', 0xFF4C8DD9),
  ];
  final all = <(String, int)>[];
  for (final (c, v) in refs) {
    for (final f in [1.0, 0.82, 0.8, 0.75, 0.7, 0.62, 0.6]) {
      all.add((c, ombrer(v, f)));
    }
  }
  String classe(int r, int g, int b) {
    var best = ' ', bd = 1 << 30;
    for (final (c, v) in all) {
      final dr = r - ((v >> 16) & 255), dg = g - ((v >> 8) & 255), db = b - (v & 255);
      final d = dr * dr + dg * dg + db * db;
      if (d < bd) {
        bd = d;
        best = c;
      }
    }
    return best;
  }

  final sb = StringBuffer();
  for (var y0 = 0; y0 + ch <= h; y0 += ch) {
    final cnt = <String, int>{};
    final ligne = StringBuffer();
    for (var x0 = 0; x0 + cw <= w; x0 += cw) {
      cnt.clear();
      for (var y = y0; y < y0 + ch; y += 3) {
        for (var x = x0; x < x0 + cw; x += 2) {
          final o = (y * w + x) * 3;
          final c = classe(rgb[o], rgb[o + 1], rgb[o + 2]);
          cnt[c] = (cnt[c] ?? 0) + 1;
        }
      }
      var m = ' ', mn = -1;
      cnt.forEach((k, v) {
        if (v > mn) {
          mn = v;
          m = k;
        }
      });
      ligne.write(m);
    }
    sb.writeln(ligne.toString().replaceAll(RegExp(r'\s+$'), ''));
  }
  return sb.toString();
}

const _palette = [0xFF9CAD94, 0xFF97A8B8, 0xFFC9A87A, 0xFFB08DB5, 0xFF8FB5AE];

TrackDef _def(String id, Map<String, dynamic> j) => TrackDef.fromJson({'id': id, ...j});

void main() {
  final sortie = Platform.environment['RENDU3D_OUT'];
  if (sortie == null || sortie.isEmpty) {
    test('rendu 3D (désactivé : RENDU3D_OUT non défini)', () {}, skip: true);
    return;
  }
  Directory(sortie).createSync(recursive: true);

  final defs = <String, TrackDef>{
    'd': _def('d', {'gabarit': 'droit', 'longueur': 168}),
    'g': _def('g', {'gabarit': 'courbe', 'rayon': 438, 'angle': 22.5}),
    'a': _def('a', {'gabarit': 'aiguillage', 'longueur': 168, 'rayon': 438, 'angle': 22.5, 'cote': 'gauche', 'coeur': 'isolant'}),
    'am': _def('am', {'gabarit': 'aiguillage', 'longueur': 222, 'rayon': 600, 'angle': 15, 'cote': 'droite', 'coeur': 'metal'}),
    'ac': _def('ac', {'gabarit': 'aiguillage_courbe', 'rayon': 438, 'angle': 22.5, 'rayon2': 852, 'angle2': 22.5, 'cote': 'gauche', 'coeur': 'isolant'}),
    't': _def('t', {'gabarit': 'aiguillage_triple', 'longueur': 222, 'rayon': 600, 'angle': 15, 'coeur': 'isolant'}),
  };
  TrackDef res(String id) => defs[id] ?? TrackDef.inconnu(id);

  void rendre(String nom, String def, int etat, {double yaw = 0.35, double pitch = 0.95, double zoom = 1.0, bool sections = true}) {
    test('rendu $nom', () {
      final l = Layout.nouveau('t', 't');
      l.rails.add(RailInstance(id: 'R1', defId: def, x: 400, y: 300)..etat = etat);
      final topo = calculerTopologie(l, res);
      final sc = Scene3D.construire(l, res, topo);
      const taille = Size(1200, 780);
      final cam = Camera3D()..cadrer(sc.reperes.where((p) => p[1] > -1).toList(), taille);
      cam
        ..yaw = yaw
        ..pitch = pitch;
      cam.cadrer(sc.reperes.where((p) => p[1] > -1).toList(), taille, reinitAngles: false);
      cam.dist /= zoom;
      final segCol = Int32List(sc.segCles.length);
      for (var i = 0; i < segCol.length; i++) {
        final s = topo.sectionParSegment[sc.segCles[i]];
        segCol[i] = sections ? _palette[(s?.hashCode ?? i).abs() % _palette.length] : 0xFFB5AFA3;
      }
      final pr = projeterMaillages([sc.statique, if (cam.dist < kDistDetail) sc.detail], cam, taille, segCol);
      final rgb = rasteriser(pr, 1200, 780, 0xFF181818);
      File('$sortie/$nom.png').writeAsBytesSync(png(1200, 780, rgb));
      // ignore: avoid_print
      print('=== $nom ===\n${ascii(rgb, 1200, 780)}');
      expect(pr.nbTriangles, greaterThan(0));
    });
  }

  for (final e in [0, 1]) {
    rendre('aig_standard_etat$e', 'a', e, zoom: 1.0);
    rendre('aig_standard_etat${e}_dessus', 'a', e, pitch: math.pi / 2, yaw: 0, zoom: 1.0);
    rendre('aig_standard_etat${e}_rasant', 'a', e, pitch: 0.4, yaw: 0.6, zoom: 1.4);
    rendre('aig_metal_etat$e', 'am', e, pitch: 1.2, yaw: 0.2);
    rendre('aig_courbe_etat$e', 'ac', e, pitch: 1.2, yaw: 0.2);
  }
  for (final e in [0, 1, 2]) {
    rendre('aig_triple_etat$e', 't', e, pitch: 1.2, yaw: 0.2);
  }
  rendre('aig_standard_sans_sections', 'a', 0, sections: false, pitch: 1.2, yaw: 0.2);
}
