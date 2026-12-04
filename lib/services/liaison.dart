// Liaison avec la carte, par câble USB (série) ou par Wi-Fi (ESP32, TCP).
// Une seule liaison pour toute l'application. Un PING par seconde entretient le
// chien de garde de la carte ; sans réponse, la liaison est déclarée perdue.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../logic/protocole.dart';
import 'nfc.dart';
import 'serie.dart';
import 'storage.dart';

enum ModeLiaison { usb, wifi }

enum EtatLiaison { coupee, connexion, prete }

/// Transport Wi-Fi : connexion TCP à l'ESP32.
class TransportWifi implements TransportSerie {
  Socket? _socket;
  StreamSubscription<String>? _abo;
  final _ctl = StreamController<String>.broadcast();

  @override
  Future<List<PortSerie>> lister() async => const [];

  /// [p.id] : adresse ; [baud] : port TCP.
  @override
  Future<void> ouvrir(PortSerie p, int baud) async {
    await fermer();
    final s = await Socket.connect(p.id, baud, timeout: const Duration(seconds: 6));
    s.setOption(SocketOption.tcpNoDelay, true);
    _socket = s;
    _abo = s.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).listen(_ctl.add,
        onError: (Object e) => _ctl.addError(e), onDone: () => _ctl.addError('Connexion fermée par la carte'));
    s.done.catchError((Object _) {});
  }

  @override
  Stream<String> get texte => _ctl.stream;

  @override
  Future<void> ecrire(String t) async => _socket?.write(t);

  @override
  Future<void> fermer() async {
    await _abo?.cancel();
    _abo = null;
    _socket?.destroy();
    _socket = null;
  }
}

class Liaison extends ChangeNotifier {
  Liaison({TransportSerie Function(ModeLiaison)? fabrique, this.periode = const Duration(seconds: 1)})
      : _fabrique = fabrique ?? _transportReel;

  static final Liaison instance = Liaison();

  static TransportSerie _transportReel(ModeLiaison m) =>
      m == ModeLiaison.wifi ? TransportWifi() : creerTransportSerie();

  final TransportSerie Function(ModeLiaison) _fabrique;
  final Duration periode;

  ModeLiaison mode = ModeLiaison.usb;
  String hote = '192.168.4.1';
  int port = kPortWifi;
  int baud = 115200;
  String? portUsb; // nom du port choisi

  EtatLiaison etat = EtatLiaison.coupee;
  String message = 'Non connecté';
  List<PortSerie> ports = const [];
  final List<String> journal = [];

  TransportSerie? _transport;
  TransportSerie? _listeur;
  StreamSubscription<String>? _abo;
  final DecoupeurLignes _decoupeur = DecoupeurLignes();
  final _messages = StreamController<MessageCarte>.broadcast();
  Timer? _battement;
  int _silence = 0;
  int _generation = 0;

  Stream<MessageCarte> get messages => _messages.stream;
  bool get prete => etat == EtatLiaison.prete;

  Future<void> charger() async {
    final p = (await Storage.lireParametres())['liaison'];
    if (p is! Map) return;
    mode = p['mode'] == 'wifi' ? ModeLiaison.wifi : ModeLiaison.usb;
    hote = '${p['hote'] ?? hote}';
    port = (p['port'] as num?)?.toInt() ?? port;
    baud = (p['baud'] as num?)?.toInt() ?? baud;
    portUsb = p['usb'] as String?;
    notifyListeners();
  }

  Future<void> sauver() async {
    final p = await Storage.lireParametres();
    p['liaison'] = {'mode': mode.name, 'hote': hote, 'port': port, 'baud': baud, 'usb': portUsb};
    await Storage.sauverParametres(p);
  }

  void regler(void Function() f) {
    f();
    notifyListeners();
  }

  Future<void> actualiserPorts() async {
    try {
      _listeur ??= _fabrique(ModeLiaison.usb);
      ports = await _listeur!.lister();
    } catch (e) {
      ports = const [];
      message = 'Liste des ports impossible : $e';
    }
    notifyListeners();
  }

  Future<void> connecter() async {
    await _fermer();
    final g = ++_generation;
    etat = EtatLiaison.connexion;
    message = 'Connexion…';
    notifyListeners();
    try {
      final PortSerie cible;
      final TransportSerie t;
      if (mode == ModeLiaison.wifi) {
        t = _fabrique(mode);
        cible = PortSerie(hote, hote);
      } else {
        t = _fabrique(mode);
        final liste = await t.lister();
        ports = liste;
        if (liste.isEmpty) throw 'Aucune carte USB détectée';
        cible = liste.firstWhere((x) => x.nom == portUsb, orElse: () => liste.first);
      }
      _transport = t;
      _abo = t.texte.listen(_surTexte, onError: (Object e) => _perdre('$e'));
      await t.ouvrir(cible, mode == ModeLiaison.wifi ? port : baud);
      if (g != _generation) return;
      message = '${cible.nom} ouvert — attente de la carte…';
      _silence = 0;
      _battement = Timer.periodic(periode, (_) => _battre());
      notifyListeners();
    } catch (e) {
      if (g == _generation) _perdre('Connexion impossible : $e');
    }
  }

  void _battre() {
    _silence++;
    // L'ouverture USB redémarre un Arduino : on laisse plus de temps au début.
    if (_silence > (prete ? 5 : 10)) {
      _perdre(prete ? 'La carte ne répond plus' : 'Pas de réponse : le croquis « Réseaux » est-il téléversé ?');
      return;
    }
    _ecrire('PING');
  }

  void _surTexte(String morceau) {
    for (final ligne in _decoupeur.ajouter(morceau)) {
      _silence = 0;
      final m = lireMessage(ligne);
      if (m.type != TypeMessage.ok && m.type != TypeMessage.uid) {
        journal.insert(0, ligne.trim());
        if (journal.length > 60) journal.removeLast();
      }
      if (!prete && (m.type == TypeMessage.pret || m.type == TypeMessage.ok)) {
        etat = EtatLiaison.prete;
        message = mode == ModeLiaison.wifi ? 'Connecté en Wi-Fi' : 'Connecté en USB';
        _ecrire('STOP');
        notifyListeners();
      } else if (m.type == TypeMessage.erreur) {
        message = 'Carte : ${m.texte}';
        notifyListeners();
      }
      _messages.add(m);
    }
  }

  void _ecrire(String ligne) {
    final t = _transport;
    if (t == null) return;
    t.ecrire('$ligne\n').catchError((Object e) => _perdre('Écriture impossible : $e'));
  }

  /// Envoie une commande ; retourne faux si la carte n'est pas prête.
  bool envoyer(String commande) {
    if (!prete) return false;
    _ecrire(commande);
    return true;
  }

  void _perdre(String raison) {
    _fermer().then((_) {
      message = raison;
      notifyListeners();
    });
  }

  Future<void> _fermer() async {
    _generation++;
    _battement?.cancel();
    _battement = null;
    final a = _abo, t = _transport;
    _abo = null;
    _transport = null;
    etat = EtatLiaison.coupee;
    await a?.cancel();
    try {
      await t?.fermer();
    } catch (_) {
      // port déjà disparu
    }
  }

  Future<void> deconnecter() async {
    if (prete) {
      try {
        await _transport?.ecrire('STOP\n');
      } catch (_) {}
    }
    await _fermer();
    message = 'Non connecté';
    notifyListeners();
  }
}
