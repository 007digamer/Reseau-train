// V6.5 : routage d'ensemble des fils.
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:reseaux/logic/routage.dart';
import 'package:reseaux/logic/routeur.dart';

/// Longueur superposée (mm) entre deux tracés.
double superposition(List<Offset> a, List<Offset> b) {
  var res = 0.0;
  for (var i = 0; i + 1 < a.length; i++) {
    for (var j = 0; j + 1 < b.length; j++) {
      for (final h in [true, false]) {
        double fixe(Offset o) => h ? o.dy : o.dx;
        double libre(Offset o) => h ? o.dx : o.dy;
        if ((fixe(a[i]) - fixe(a[i + 1])).abs() > 0.01 || (fixe(b[j]) - fixe(b[j + 1])).abs() > 0.01) continue;
        if ((fixe(a[i]) - fixe(b[j])).abs() > 3) continue;
        double mn(double x, double y) => x < y ? x : y;
        double mx(double x, double y) => x > y ? x : y;
        final c = mn(mx(libre(a[i]), libre(a[i + 1])), mx(libre(b[j]), libre(b[j + 1]))) -
            mx(mn(libre(a[i]), libre(a[i + 1])), mn(libre(b[j]), libre(b[j + 1])));
        if (c > 1) res += c;
      }
    }
  }
  return res;
}

void main() {
  const droite = Offset(1, 0), gauche = Offset(-1, 0);

  test('un faisceau de broches voisines ne se superpose pas', () {
    final fils = [
      for (var i = 0; i < 8; i++)
        FilARouter('W$i', BoutFil(Offset(0, i * 14.0), droite), BoutFil(Offset(300, 200 + i * 14.0), gauche),
            'K1:$i', 'K2:$i')
    ];
    final r = routerTout(fils, const []);
    for (var i = 0; i < 8; i++) {
      expect(r['W$i']!.first, fils[i].a.p);
      expect(r['W$i']!.last, fils[i].b.p);
      for (var j = i + 1; j < 8; j++) {
        expect(superposition(r['W$i']!, r['W$j']!), 0, reason: 'W$i / W$j');
      }
    }
  });

  test('un composant au milieu est contourné', () {
    const obstacle = Rect.fromLTWH(120, -60, 80, 120);
    final r = routerTout(const [
      FilARouter('W1', BoutFil(Offset(0, 0), droite), BoutFil(Offset(320, 0), gauche), 'a', 'b')
    ], const [obstacle]);
    final t = r['W1']!;
    for (var i = 0; i + 1 < t.length; i++) {
      expect(Rect.fromPoints(t[i], t[i + 1]).inflate(0.1).overlaps(obstacle), isFalse, reason: '$t');
    }
  });

  test('les coudes posés à la main sont conservés', () {
    const f = FilARouter('W1', BoutFil(Offset(0, 0)), BoutFil(Offset(100, 100)), 'a', 'b', [Offset(0, 70)]);
    expect(routerTout(const [f], const [])['W1'], tracerFil(f.a, f.b, f.points));
  });

  test('plan chargé : aucun fil à travers un composant, temps raisonnable', () {
    final cartes = [
      const Rect.fromLTWH(3000, 300, 130, 800),
      for (var i = 0; i < 4; i++) Rect.fromLTWH(3600, 200.0 + 420 * i, 110, 368),
    ];
    final fils = [
      for (var i = 0; i < 32; i++)
        FilARouter('C$i', BoutFil(Offset(3130, 340.0 + 14 * i), droite),
            BoutFil(Offset(3600, 240.0 + 420 * (i ~/ 8) + 14 * (i % 8)), gauche), 'm$i', 'r$i'),
      for (var i = 0; i < 24; i++)
        FilARouter('P$i', BoutFil(Offset(3710, 240.0 + 420 * (i ~/ 8) + 14 * (i % 8)), droite),
            BoutFil(Offset(150.0 + 110 * i, 200.0 + (i * 370) % 1100)), 'n$i', 'p$i'),
    ];
    final chrono = Stopwatch()..start();
    final r = routerTout(fils, cartes);
    chrono.stop();
    // ignore: avoid_print
    print('routage de ${fils.length} fils : ${chrono.elapsedMilliseconds} ms');
    var traversees = 0;
    for (final t in r.values) {
      for (var i = 0; i + 1 < t.length; i++) {
        final s = Rect.fromPoints(t[i], t[i + 1]);
        if (cartes.any((c) => s.right > c.left + 1 && s.left < c.right - 1 && s.bottom > c.top + 1 && s.top < c.bottom - 1)) {
          traversees++;
        }
      }
    }
    expect(traversees, 0);
    expect(chrono.elapsedMilliseconds, lessThan(8000));
  });
}
