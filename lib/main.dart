import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/debug_flottant.dart';
import 'screens/projets_screen.dart';
import 'services/liaison.dart';
import 'services/plein_ecran.dart';
import 'services/reglages.dart';
import 'services/secrets.dart';
import 'theme/theme.dart';
import 'version.dart';
import 'tutoriel/ancres.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  // V7.1 : clés et connexions sorties de « Documents ».
  await Secrets.migrer().catchError((Object _) {});
  await chargerModeTheme();
  await chargerReglages();
  await preparerFenetre();
  await Liaison.instance.charger().catchError((Object _) {});
  runApp(const ReseauxApp());
}

class ReseauxApp extends StatelessWidget {
  const ReseauxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: modeTheme,
      builder: (context, mode, _) => MaterialApp(
        title: kNomApp,
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: construireTheme(Brightness.light),
        darkTheme: construireTheme(Brightness.dark),
        builder: coucheDebug,
        navigatorObservers: [ObservateurTuto()],
        home: const ProjetsScreen(),
      ),
    );
  }
}
