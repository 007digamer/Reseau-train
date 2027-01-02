// Mise en œuvre de « HoteAddon » pour le plan ouvert dans l'éditeur.
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../editor/editor_controller.dart';
import '../services/serie.dart';
import '../services/storage.dart';
import '../services/nfc.dart';
import 'api.dart';

class HoteEditeur implements HoteAddon {
  HoteEditeur(this.c, this.id);
  final EditorController c;
  final String id;

  @override
  Listenable get changements => c;

  @override
  Map<String, dynamic>? get donnees {
    final d = c.layout.addons[id];
    return d is Map<String, dynamic> ? d : null;
  }

  @override
  void modifier(void Function(Map<String, dynamic> donnees) f, {String? fusion}) =>
      c.modifierAddon(id, f, fusion: fusion);

  @override
  bool get peutAnnuler => c.peutAnnuler;
  @override
  bool get peutRetablir => c.peutRetablir;
  @override
  void annuler() => c.annuler();
  @override
  void retablir() => c.retablir();

  @override
  String get nomReseau => c.layout.nom;

  @override
  List<Rect> get table => [for (final s in c.layout.support) Rect.fromLTWH(s.x, s.y, s.largeur, s.hauteur)];

  @override
  List<List<Offset>> get voiesTrain {
    final res = <List<Offset>>[];
    for (final r in c.layout.rails) {
      for (final ch in c.def(r.defId).chemins) {
        res.add([
          for (final pose in ch.geom.samplePoses(0, ch.geom.length, pas: 20)) pose.toWorld(r.pose).offset,
        ]);
      }
    }
    return res;
  }

  @override
  Future<String?> enregistrerFichier(String nom, String contenu) => Storage.exporter(nom, contenu);

  @override
  Future<List<String>> listerPorts() async => [for (final p in await creerTransportSerie().lister()) p.nom];

  @override
  Future<PortAddon> ouvrirPort(String nom, {int baud = 115200}) async {
    final t = creerTransportSerie();
    final ports = await t.lister();
    final port = ports.firstWhere((p) => p.nom == nom, orElse: () => throw StateError('Port $nom introuvable'));
    final res = _Port(t);
    await t.ouvrir(port, baud);
    return res;
  }
}

class _Port implements PortAddon {
  _Port(this.t) {
    final decoupeur = DecoupeurLignes();
    _abo = t.texte.listen((x) {
      for (final l in decoupeur.ajouter(x)) {
        _ctl.add(l);
      }
    }, onError: _ctl.addError);
  }

  final TransportSerie t;
  final _ctl = StreamController<String>.broadcast();
  late final StreamSubscription<String> _abo;

  @override
  Stream<String> get lignes => _ctl.stream;

  @override
  Future<void> envoyer(String ligne) => t.ecrire('$ligne\n');

  @override
  Future<void> fermer() async {
    await _abo.cancel();
    await t.fermer();
    await _ctl.close();
  }
}
