// Plein écran réel : barres système masquées (Android) ou fenêtre plein écran
// (Windows).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

Future<void> preparerFenetre() async {
  if (Platform.isWindows) await windowManager.ensureInitialized();
}

Future<void> reglerPleinEcran(bool plein) async {
  try {
    await SystemChrome.setEnabledSystemUIMode(
        plein ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    if (Platform.isWindows) await windowManager.setFullScreen(plein);
  } catch (_) {
    // plateforme sans prise en charge (tests)
  }
}
