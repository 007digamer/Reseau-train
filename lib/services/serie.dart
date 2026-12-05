// V2 — Transport série USB : Android (usb_serial) et Windows (PowerShell,
// sans plugin natif).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
    _abo = port.inputStream?.listen((d) => _ctl.add(utf8.decode(d, allowMalformed: true)),
        onError: (Object e) => _ctl.addError(e), onDone: () => _ctl.addError('Carte USB débranchée'));
  }

  @override
  Stream<String> get texte => _ctl.stream;

  @override
  Future<void> ecrire(String t) async => _port?.write(Uint8List.fromList(utf8.encode(t)));

  @override
  Future<void> fermer() async {
    await _abo?.cancel();
    _abo = null;
    await _port?.close();
    _port = null;
  }
}

/// Windows : port COM via PowerShell / .NET (System.IO.Ports), sans plugin
/// natif. Les lignes reçues sont relayées sur la sortie standard ; les lignes
/// à envoyer arrivent sur l'entrée standard.
class _TransportBureau implements TransportSerie {
  Process? _proc;
  StreamSubscription<String>? _abo;
  final _ctl = StreamController<String>.broadcast();

  @override
  Future<List<PortSerie>> lister() async {
    if (!Platform.isWindows) return [];
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      r"[System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object"
    ]);
    return [
      for (final l in const LineSplitter().convert('${r.stdout}'))
        if (RegExp(r'^COM\d+$').hasMatch(l.trim())) PortSerie(l.trim(), l.trim()),
    ];
  }

  @override
  Future<void> ouvrir(PortSerie p, int baud) async {
    await fermer();
    if (!Platform.isWindows) throw 'Port série : Windows et Android uniquement';
    if (!RegExp(r'^COM\d+$').hasMatch(p.id)) throw 'Nom de port invalide';
    final script = "\$p = New-Object System.IO.Ports.SerialPort '${p.id}',$baud,'None',8,'one'; "
        "\$p.DtrEnable = \$true; \$p.NewLine = \"`n\"; \$p.Open(); "
        "[Console]::Out.WriteLine('@@OPEN'); [Console]::Out.Flush(); "
        "\$r = New-Object System.IO.StreamReader([Console]::OpenStandardInput()); "
        "\$t = \$r.ReadLineAsync(); \$b = ''; "
        "while (\$true) { "
        "if (\$t.IsCompleted) { if (\$t.Result -eq \$null) { break }; \$p.WriteLine(\$t.Result); \$t = \$r.ReadLineAsync() }; "
        "\$b += \$p.ReadExisting(); "
        "while ((\$i = \$b.IndexOf(\"`n\")) -ge 0) { [Console]::Out.WriteLine(\$b.Substring(0, \$i).TrimEnd(\"`r\")); \$b = \$b.Substring(\$i + 1) }; "
        "[Console]::Out.Flush(); Start-Sleep -Milliseconds 20 }; "
        "\$p.Close()";
    final proc = await Process.start('powershell', ['-NoProfile', '-Command', script]);
    _proc = proc;
    final ouvert = Completer<void>();
    final err = StringBuffer();
    proc.stderr.transform(utf8.decoder).listen(err.write);
    proc.exitCode.then((_) {
      if (!ouvert.isCompleted) {
        ouvert.completeError('Ouverture impossible : ${err.toString().trim().split('\n').first}');
      } else if (identical(proc, _proc)) {
        _ctl.addError('Port série fermé (carte débranchée ?)');
      }
    });
    _abo = proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (l.trim() == '@@OPEN') {
        if (!ouvert.isCompleted) ouvert.complete();
      } else {
        _ctl.add('$l\n');
      }
    });
    await ouvert.future.timeout(const Duration(seconds: 8), onTimeout: () {
      throw 'Ouverture du port trop longue';
    });
  }

  @override
  Stream<String> get texte => _ctl.stream;

  @override
  Future<void> ecrire(String t) async {
    _proc?.stdin.write(t);
    await _proc?.stdin.flush();
  }

  @override
  Future<void> fermer() async {
    await _abo?.cancel();
    _abo = null;
    _proc?.kill();
    _proc = null;
  }
}
