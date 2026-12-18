// Liaison avec la carte, par câble USB (série) ou par Wi-Fi (ESP32, TCP).
// Une seule liaison pour toute l'application. PING : toutes les secondes quand
// un train roule (chien de garde de la carte), toutes les 5 s au repos, et
// seulement si rien d'autre n'a été envoyé. En USB, une carte muette garde son port ouvert :
// le rouvrir redémarre un Arduino, ce qui créait une boucle de redémarrages.
// Le port n'est fermé que sur erreur, débranchement ou à la demande.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../logic/protocole.dart';
import 'nfc.dart';
import 'serie.dart';
import 'storage.dart';
import 'trace.dart';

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

  /// Tout ce qui est envoyé ou reçu, pour la fenêtre de débogage.
  final Trace trace = Trace();

  TransportSerie? _transport;
  TransportSerie? _listeur;
  StreamSubscription<String>? _abo;
  final DecoupeurLignes _decoupeur = DecoupeurLignes();
  final _messages = StreamController<MessageCarte>.broadcast();
  Timer? _battement;
  int _silence = 0;
  int _depuisEnvoi = 0;
  final Set<String> _traction = {}; // sections sous tension d'après les envois

  bool get tractionActive => _traction.isNotEmpty;
  int _generation = 0;
  String _cible = ''; // nom du port USB ouvert
  bool _enBoucle = false; // la carte a fini son démarrage
  bool _verifie = false;

  /// USB : port ouvert mais la carte ne répond pas (ou plus).
  bool muette = false;

  /// Lecteur NFC annoncé par la carte (null : pas d'information).
  bool? lecteurNfc;
  String messageNfc = '';

  /// Redémarrages de la carte pendant la liaison, sans action de l'appli.
  int redemarrages = 0;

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
    trace.ajouter(SensTrace.info,
        'Connexion ${mode == ModeLiaison.wifi ? 'Wi-Fi $hote:$port' : 'USB ${portUsb ?? '(premier port)'} à $baud bauds'}');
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
      _cible = cible.nom;
      redemarrages = 0;
      _abo = t.texte.listen(_surTexte, onError: (Object e) => _perdre('$e'));
      await t.ouvrir(cible, mode == ModeLiaison.wifi ? port : baud);
      if (g != _generation) return;
      message = '${cible.nom} ouvert — attente de la carte…';
      trace.ajouter(SensTrace.info, '${cible.nom} ouvert — attente de « PRET » (un Arduino USB redémarre à l\'ouverture)');
      _silence = 0;
      _battement = Timer.periodic(periode, (_) => _battre());
      notifyListeners();
    } catch (e) {
      if (g == _generation) _perdre('Connexion impossible : $e');
    }
  }

  void _battre() {
    _silence++;
    _depuisEnvoi++;
    // L'ouverture USB redémarre un Arduino : on laisse plus de temps au début.
    if (!muette && _silence > (prete ? (tractionActive ? 5 : 12) : 10)) {
      final raison =
          prete ? 'La carte ne répond plus' : 'Pas de réponse : le croquis « Réseaux » est-il téléversé ?';
      if (mode == ModeLiaison.wifi) return _perdre(raison);
      muette = true;
      etat = EtatLiaison.connexion;
      message = '$raison (port gardé ouvert)';
      _noter('$raison — port gardé ouvert');
      trace.ajouter(SensTrace.alerte, '$raison — port gardé ouvert');
      notifyListeners();
    }
    if (muette && _silence % 3 == 0) _verifierPresence();
    final intervalle = muette ? 3 : (prete ? (tractionActive ? 1 : 5) : 1);
    if (_depuisEnvoi >= intervalle) _ecrire('PING');
  }

  /// Carte muette : le port n'est fermé que si elle a disparu.
  Future<void> _verifierPresence() async {
    final t = _transport;
    if (t == null || _verifie) return;
    _verifie = true;
    try {
      final liste = await t.lister();
      if (identical(t, _transport) && !liste.any((x) => x.nom == _cible)) _perdre('Carte débranchée');
    } catch (_) {
      // liste indisponible : on garde le port
    } finally {
      _verifie = false;
    }
  }

  void _noter(String ligne) {
    journal.insert(0, ligne);
    if (journal.length > 60) journal.removeLast();
  }

  void _surTexte(String morceau) {
    for (final ligne in _decoupeur.ajouter(morceau)) {
      _silence = 0;
      trace.ajouter(ligne.trim().startsWith('ERR') ? SensTrace.alerte : SensTrace.rx, ligne.trimRight());
      final m = lireMessage(ligne);
      if (m.type != TypeMessage.ok && m.type != TypeMessage.uid) _noter(ligne.trim());
      // « PRET » reçu alors que la carte tournait déjà : elle a redémarré seule.
      final redemarree = m.type == TypeMessage.pret && _enBoucle && mode == ModeLiaison.usb;
      if (m.type == TypeMessage.pret || ligne.trim() == 'OK') _enBoucle = true;
      if (redemarree) {
        redemarrages++;
        lecteurNfc = null;
        _noter('La carte a redémarré seule ($redemarrages)');
        trace.ajouter(SensTrace.alerte, 'La carte a redémarré seule ($redemarrages) : « PRET » reçu en cours de liaison');
        if (prete) {
          etat = EtatLiaison.connexion; // les écouteurs rétabliront les états
          notifyListeners();
        }
      }
      var change = redemarree;
      if (m.texte.contains('PN532')) {
        lecteurNfc = m.type == TypeMessage.ok;
        messageNfc = m.texte;
        change = true;
        if (lecteurNfc! && message.startsWith('Carte : PN532')) {
          message = mode == ModeLiaison.wifi ? 'Connecté en Wi-Fi' : 'Connecté en USB';
        }
      }
      if (!prete && (m.type == TypeMessage.pret || m.type == TypeMessage.ok)) {
        muette = false;
        etat = EtatLiaison.prete;
        message = mode == ModeLiaison.wifi ? 'Connecté en Wi-Fi' : 'Connecté en USB';
        trace.ajouter(SensTrace.info, 'Liaison prête : les commandes partent maintenant');
        if (redemarrages > 0) message += ' — la carte a redémarré seule $redemarrages fois (alimentation ?)';
        _ecrire('STOP');
        change = true;
      } else if (m.type == TypeMessage.erreur) {
        if (m.texte.contains('traction coupee')) _traction.clear(); // chien de garde de la carte
        message = 'Carte : ${m.texte}';
        change = true;
      }
      if (change) notifyListeners();
      _messages.add(m);
    }
  }

  void _ecrire(String ligne) {
    final t = _transport;
    if (t == null) {
      trace.ajouter(SensTrace.alerte, 'NON ÉCRIT (aucun port ouvert) : $ligne');
      return;
    }
    trace.ajouter(SensTrace.tx, ligne);
    _depuisEnvoi = 0;
    final m = ligne.split(' ');
    if (ligne == 'STOP') {
      _traction.clear();
    } else if (m.length == 4 && m[0] == 'SEC') {
      m[2] == '0' ? _traction.remove(m[1]) : _traction.add(m[1]);
    }
    t.ecrire('$ligne\n').catchError((Object e) {
      trace.ajouter(SensTrace.alerte, 'Écriture impossible : $e');
      _perdre('Écriture impossible : $e');
    });
  }

  /// Envoie une commande ; retourne faux si la carte n'est pas prête.
  bool envoyer(String commande) {
    if (!prete) {
      trace.ajouter(SensTrace.alerte,
          'NON ENVOYÉ (liaison ${etat == EtatLiaison.coupee ? 'coupée' : 'pas prête'}${muette ? ', carte muette' : ''}) : $commande');
      return false;
    }
    _ecrire(commande);
    return true;
  }

  /// Débogage : envoie une ligne telle quelle dès qu'un port est ouvert, même
  /// si la carte n'a pas encore dit « PRET ». Retourne faux si rien n'est ouvert.
  bool envoyerBrut(String ligne) {
    final l = ligne.trim();
    if (l.isEmpty) return false;
    if (_transport == null) {
      trace.ajouter(SensTrace.alerte, 'NON ENVOYÉ (aucun port ouvert) : $l');
      return false;
    }
    _ecrire(l);
    return true;
  }

  void _perdre(String raison) {
    trace.ajouter(SensTrace.alerte, 'Liaison perdue : $raison');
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
    muette = false;
    _enBoucle = false;
    _traction.clear();
    lecteurNfc = null;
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
    trace.ajouter(SensTrace.info, 'Déconnecté');
    message = 'Non connecté';
    notifyListeners();
  }
}
