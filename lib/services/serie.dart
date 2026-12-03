// V2 — Transport série USB : Android (usb_serial) et ordinateur
// (flutter_libserialport : Windows, Linux, macOS).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:usb_serial/usb_serial.dart';

import 'nfc.dart';

TransportSerie creerTransportSerie() =>
    Platform.isAndroid ? _TransportAndroid() : _TransportBureau();

class _TransportAndroid implements TransportSerie {
  UsbPort? _port;
  StreamSubscription<Uint8List>? _abo;
  final _ctl = StreamController<String>.broadcast();
  final List<UsbDevice> _devices = [];

  @override
  Future<List<PortSerie>> lister() async {
    _devices
      ..clear()
      ..addAll(await UsbSerial.listDevices());
    return [
      for (var i = 0; i < _devices.length; i++)
        PortSerie('$i', _devices[i].productName ?? _devices[i].deviceName),
    ];
  }

  @override
  Future<void> ouvrir(PortSerie p, int baud) async {
    await fermer();
    final dev = _devices[int.parse(p.id)];
    final port = await dev.create();
    if (port == null) throw 'Port USB inaccessible (permission refusée ?)';
    if (!await port.open()) throw 'Ouverture du port USB impossible';
    await port.setDTR(true);
    await port.setRTS(true);
    await port.setPortParameters(baud, UsbPort.DATABITS_8, UsbPort.STOPBITS_1, UsbPort.PARITY_NONE);
    _port = port;
    _abo = port.inputStream?.listen((d) => _ctl.add(utf8.decode(d, allowMalformed: true)));
  }

  @override
  Stream<String> get texte => _ctl.stream;

  @override
  Future<void> fermer() async {
    await _abo?.cancel();
    _abo = null;
    await _port?.close();
    _port = null;
  }
}

class _TransportBureau implements TransportSerie {
  SerialPort? _port;
  SerialPortReader? _lecteur;
  StreamSubscription<Uint8List>? _abo;
  final _ctl = StreamController<String>.broadcast();

  @override
  Future<List<PortSerie>> lister() async {
    final noms = SerialPort.availablePorts;
    final res = <PortSerie>[];
    for (final n in noms) {
      final p = SerialPort(n);
      final desc = p.description ?? p.productName ?? '';
      p.dispose();
      res.add(PortSerie(n, desc.isEmpty ? n : '$n — $desc'));
    }
    return res;
  }

  @override
  Future<void> ouvrir(PortSerie p, int baud) async {
    await fermer();
    final port = SerialPort(p.id);
    if (!port.openRead()) {
      final e = SerialPort.lastError;
      port.dispose();
      throw 'Ouverture impossible : ${e?.message ?? p.id}';
    }
    port.config = SerialPortConfig()
      ..baudRate = baud
      ..bits = 8
      ..parity = SerialPortParity.none
      ..stopBits = 1;
    _port = port;
    _lecteur = SerialPortReader(port);
    _abo = _lecteur!.stream.listen((d) => _ctl.add(utf8.decode(d, allowMalformed: true)));
  }

  @override
  Stream<String> get texte => _ctl.stream;

  @override
  Future<void> fermer() async {
    await _abo?.cancel();
    _abo = null;
    _lecteur?.close();
    _lecteur = null;
    _port?.close();
    _port?.dispose();
    _port = null;
  }
}
