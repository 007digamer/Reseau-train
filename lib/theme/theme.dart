// Thème unique de l'application « Réseaux » : palette (clair / sombre),
// typographie, composants et couleurs du plan. Aucun autre fichier ne définit
// de couleur en dur : tout passe par Pal.of(context) ou par ce fichier.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/storage.dart';

/// Police des titres : sérif système (Georgia sous Windows, Noto Serif sous Android).
String get kPoliceTitres =>
    defaultTargetPlatform == TargetPlatform.windows ? 'Georgia' : 'serif';

/// Rayon des coins (unique dans toute l'appli).
const double kRayon = 6;

/// Jetons de couleur. Accès : Pal.of(context).
@immutable
class Pal extends ThemeExtension<Pal> {
  const Pal({
    required this.sombre,
    required this.fond,
    required this.surface,
    required this.surfaceAlt,
    required this.bordure,
    required this.bordureForte,
    required this.texte,
    required this.texteDoux,
    required this.texteFaible,
    required this.accent,
    required this.accentDoux,
    required this.surAccent,
    required this.danger,
    required this.attention,
    required this.succes,
    required this.canvas,
    required this.grille1,
    required this.grille2,
    required this.grille3,
    required this.supportFond,
    required this.supportBord,
    required this.supportAVerifier,
    required this.rail,
    required this.railInactif,
    required this.traverse,
    required this.ballastNeutre,
    required this.selection,
    required this.extremiteLibre,
    required this.snap,
    required this.pont,
    required this.tunnel,
    required this.coupureDouble,
    required this.coupureSimple,
    required this.alim,
    required this.alimSymbole,
    required this.etiquetteFond,
    required this.etiquetteTexte,
    required this.fosse,
    required this.sections,
  });

  final bool sombre;
  // Interface
  final Color fond, surface, surfaceAlt, bordure, bordureForte;
  final Color texte, texteDoux, texteFaible;
  final Color accent, accentDoux, surAccent;
  final Color danger, attention, succes;
  // Plan
  final Color canvas, grille1, grille2, grille3;
  final Color supportFond, supportBord, supportAVerifier;
  final Color rail, railInactif, traverse, ballastNeutre;
  final Color selection, extremiteLibre, snap, pont, tunnel;
  final Color coupureDouble, coupureSimple, alim, alimSymbole;
  final Color etiquetteFond, etiquetteTexte, fosse;
  final List<Color> sections;

  static Pal of(BuildContext context) =>
      Theme.of(context).extension<Pal>() ?? clair;

  static const Pal clair = Pal(
    sombre: false,
    fond: Color(0xFFFAF9F5),
    surface: Color(0xFFF4F2EC),
    surfaceAlt: Color(0xFFEAE7DF),
    bordure: Color(0xFFE2DED4),
    bordureForte: Color(0xFFCBC6B9),
    texte: Color(0xFF1F1E1B),
    texteDoux: Color(0xFF5F5C55),
    texteFaible: Color(0xFF908C82),
    accent: Color(0xFFAE5F40),
    accentDoux: Color(0xFFF0E2D9),
    surAccent: Color(0xFFFFFFFF),
    danger: Color(0xFFAF4A3D),
    attention: Color(0xFFA2701F),
    succes: Color(0xFF4F7A55),
    canvas: Color(0xFFFCFBF8),
    grille1: Color(0xFFF1EFE9),
    grille2: Color(0xFFE7E4DC),
    grille3: Color(0xFFD9D5CA),
    supportFond: Color(0x12857F72),
    supportBord: Color(0xFFB9B3A6),
    supportAVerifier: Color(0xFFC08A3E),
    rail: Color(0xFF3A3833),
    railInactif: Color(0xFFB7B2A7),
    traverse: Color(0xFFA89C8A),
    ballastNeutre: Color(0xFFD3CEC4),
    selection: Color(0x40AE5F40),
    extremiteLibre: Color(0xFFC2553F),
    snap: Color(0xFF4F7A55),
    pont: Color(0xFF8C7B6B),
    tunnel: Color(0xFF3A3833),
    coupureDouble: Color(0xFFAF4A3D),
    coupureSimple: Color(0xFFC08A3E),
    alim: Color(0xFFD7A93E),
    alimSymbole: Color(0xFF2A2824),
    etiquetteFond: Color(0xE6FFFFFF),
    etiquetteTexte: Color(0xFF1F1E1B),
    fosse: Color(0xFFE9E5DC),
    sections: [
      Color(0xFF7FA27F), Color(0xFF6F93B5), Color(0xFFC99A5B), Color(0xFFB97A86),
      Color(0xFF8E7FB0), Color(0xFF5FA3A0), Color(0xFFA9A55E), Color(0xFFC07F62),
      Color(0xFF6C7BAF), Color(0xFF93AE6E), Color(0xFFC9A94D), Color(0xFF9A8270),
    ],
  );

  static const Pal fonce = Pal(
    sombre: true,
    fond: Color(0xFF1E1E1E),
    surface: Color(0xFF252525),
    surfaceAlt: Color(0xFF2F2F2F),
    bordure: Color(0xFF343434),
    bordureForte: Color(0xFF474747),
    texte: Color(0xFFDCDDDE),
    texteDoux: Color(0xFFA5A5A5),
    texteFaible: Color(0xFF727272),
    accent: Color(0xFFCF8B6B),
    accentDoux: Color(0xFF3B2F29),
    surAccent: Color(0xFF1E1E1E),
    danger: Color(0xFFD06B5F),
    attention: Color(0xFFD0A35F),
    succes: Color(0xFF7FAF85),
    canvas: Color(0xFF1A1A1A),
    grille1: Color(0xFF212121),
    grille2: Color(0xFF282828),
    grille3: Color(0xFF323232),
    supportFond: Color(0x10FFFFFF),
    supportBord: Color(0xFF575757),
    supportAVerifier: Color(0xFFB9874A),
    rail: Color(0xFFD8D8D8),
    railInactif: Color(0xFF5E5E5E),
    traverse: Color(0xFF5C5047),
    ballastNeutre: Color(0xFF3D3D3D),
    selection: Color(0x45CF8B6B),
    extremiteLibre: Color(0xFFD06B5F),
    snap: Color(0xFF7FAF85),
    pont: Color(0xFF9C8B7B),
    tunnel: Color(0xFF000000),
    coupureDouble: Color(0xFFD06B5F),
    coupureSimple: Color(0xFFD0A35F),
    alim: Color(0xFFD9B44A),
    alimSymbole: Color(0xFF1B1B1B),
    etiquetteFond: Color(0xE0252525),
    etiquetteTexte: Color(0xFFDCDDDE),
    fosse: Color(0xFF2A2A2A),
    sections: [
      Color(0xFF86AD86), Color(0xFF7A9EC0), Color(0xFFCFA466), Color(0xFFC28892),
      Color(0xFF9A8CBB), Color(0xFF6CAEAB), Color(0xFFB2AE6A), Color(0xFFC98B6F),
      Color(0xFF7987B9), Color(0xFF9EB97A), Color(0xFFD1B25B), Color(0xFFA68F7D),
    ],
  );

  @override
  Pal copyWith() => this;

  @override
  Pal lerp(covariant ThemeExtension<Pal>? other, double t) =>
      (other is Pal && t >= 0.5) ? other : this;
}

/// Construit le ThemeData (clair ou sombre).
ThemeData construireTheme(Brightness b) {
  final p = b == Brightness.dark ? Pal.fonce : Pal.clair;
  final cs = ColorScheme(
    brightness: b,
    primary: p.accent,
    onPrimary: p.surAccent,
    primaryContainer: p.accentDoux,
    onPrimaryContainer: p.texte,
    secondary: p.texteDoux,
    onSecondary: p.fond,
    secondaryContainer: p.surfaceAlt,
    onSecondaryContainer: p.texte,
    tertiary: p.succes,
    onTertiary: p.fond,
    error: p.danger,
    onError: p.surAccent,
    surface: p.fond,
    onSurface: p.texte,
    onSurfaceVariant: p.texteDoux,
    surfaceContainerLowest: p.fond,
    surfaceContainerLow: p.fond,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.surface,
    surfaceContainerHighest: p.surfaceAlt,
    outline: p.bordureForte,
    outlineVariant: p.bordure,
    shadow: Colors.transparent,
    scrim: const Color(0x66000000),
    surfaceTint: Colors.transparent,
    inverseSurface: p.texte,
    onInverseSurface: p.fond,
    inversePrimary: p.accentDoux,
  );

  TextStyle t(double taille,
          {FontWeight poids = FontWeight.w400,
          Color? couleur,
          double espacement = 0,
          bool titre = false,
          double hauteur = 1.35}) =>
      TextStyle(
        fontSize: taille,
        fontWeight: poids,
        color: couleur ?? p.texte,
        letterSpacing: espacement,
        height: hauteur,
        fontFamily: titre ? kPoliceTitres : null,
      );

  final texte = TextTheme(
    displaySmall: t(32, titre: true, espacement: -0.3, hauteur: 1.15),
    headlineSmall: t(22, titre: true, hauteur: 1.2),
    titleLarge: t(18, titre: true, poids: FontWeight.w500, hauteur: 1.25),
    titleMedium: t(15, poids: FontWeight.w600),
    titleSmall: t(13.5, poids: FontWeight.w600),
    bodyLarge: t(15),
    bodyMedium: t(14),
    bodySmall: t(12.5, couleur: p.texteDoux),
    labelLarge: t(13.5, poids: FontWeight.w500),
    labelMedium: t(12, poids: FontWeight.w500, couleur: p.texteDoux),
    labelSmall: t(10.5, poids: FontWeight.w600, couleur: p.texteFaible, espacement: 0.8),
  );

  final bordure = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(kRayon),
    side: BorderSide(color: p.bordure),
  );
  final petitBouton = WidgetStateProperty.all(
      const EdgeInsets.symmetric(horizontal: 12, vertical: 8));
  final formeBouton = WidgetStateProperty.all(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRayon)));
  final survol = WidgetStateProperty.resolveWith<Color?>((s) {
    if (s.contains(WidgetState.pressed)) return p.surfaceAlt;
    if (s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)) {
      return p.surfaceAlt.withAlpha(0xB0);
    }
    return null;
  });

  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: cs,
    extensions: [p],
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: p.surfaceAlt.withAlpha(0x90),
    focusColor: p.surfaceAlt,
    scaffoldBackgroundColor: p.fond,
    canvasColor: p.surface,
    dividerColor: p.bordure,
    textTheme: texte,
    primaryTextTheme: texte,
    iconTheme: IconThemeData(color: p.texteDoux, size: 20),
    dividerTheme: DividerThemeData(color: p.bordure, thickness: 1, space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: p.fond,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRayon + 2),
          side: BorderSide(color: p.bordureForte)),
      titleTextStyle: texte.titleLarge,
      contentTextStyle: texte.bodyMedium,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.fond,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRayon),
          side: BorderSide(color: p.bordureForte)),
      textStyle: texte.bodyMedium,
      labelTextStyle: WidgetStateProperty.all(texte.bodyMedium),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
          color: p.texte, borderRadius: BorderRadius.circular(4)),
      textStyle: TextStyle(color: p.fond, fontSize: 12),
      waitDuration: const Duration(milliseconds: 500),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.texte,
      contentTextStyle: TextStyle(color: p.fond, fontSize: 13.5),
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      width: 520,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRayon)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? p.texteFaible : p.texte),
        overlayColor: survol,
        padding: petitBouton,
        shape: formeBouton,
        textStyle: WidgetStateProperty.all(texte.labelLarge),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? p.texteFaible : p.texte),
        overlayColor: survol,
        side: WidgetStateProperty.all(BorderSide(color: p.bordureForte)),
        padding: petitBouton,
        shape: formeBouton,
        textStyle: WidgetStateProperty.all(texte.labelLarge),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? p.surfaceAlt : p.texte),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? p.texteFaible : p.fond),
        elevation: WidgetStateProperty.all(0),
        padding: petitBouton,
        shape: formeBouton,
        textStyle: WidgetStateProperty.all(texte.labelLarge),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? p.texteFaible : p.texteDoux),
        overlayColor: survol,
        shape: formeBouton,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: p.surfaceAlt,
      disabledColor: Colors.transparent,
      side: BorderSide(color: p.bordure),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRayon)),
      labelStyle: texte.labelMedium?.copyWith(color: p.texte),
      secondaryLabelStyle: texte.labelMedium?.copyWith(color: p.texte),
      showCheckmark: false,
      elevation: 0,
      pressElevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.texte : Colors.transparent),
      checkColor: WidgetStateProperty.all(p.fond),
      side: BorderSide(color: p.bordureForte, width: 1.2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.fond : p.texteFaible),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.texte : p.surfaceAlt),
      trackOutlineColor: WidgetStateProperty.all(p.bordureForte),
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      iconColor: p.texteDoux,
      textColor: p.texte,
      selectedColor: p.texte,
      selectedTileColor: p.surfaceAlt,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRayon)),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(4),
      thumbColor: WidgetStateProperty.all(p.bordureForte),
      radius: const Radius.circular(2),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.texteDoux, linearTrackColor: p.surfaceAlt),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accent,
      selectionColor: p.accent.withAlpha(0x40),
      selectionHandleColor: p.accent,
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: p.attention,
      textColor: p.surAccent,
      smallSize: 6,
      largeSize: 15,
      textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
    ),
  );
}

/// Décoration unique des champs de saisie (bordure fine, pas de remplissage).
InputDecoration decoChamp(BuildContext context,
    {String? label, String? suffixe, String? indice, bool dense = true}) {
  final p = Pal.of(context);
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(kRayon),
      borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    labelText: label,
    suffixText: suffixe,
    hintText: indice,
    isDense: dense,
    filled: false,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    labelStyle: TextStyle(color: p.texteDoux, fontSize: 13),
    floatingLabelStyle: TextStyle(color: p.texteDoux, fontSize: 12),
    suffixStyle: TextStyle(color: p.texteFaible, fontSize: 12.5),
    hintStyle: TextStyle(color: p.texteFaible, fontSize: 13),
    border: b(p.bordure),
    enabledBorder: b(p.bordure),
    focusedBorder: b(p.bordureForte, 1.2),
    errorBorder: b(p.danger),
    focusedErrorBorder: b(p.danger, 1.2),
  );
}

/// Mode de thème courant (système / clair / sombre), persisté.
final ValueNotifier<ThemeMode> modeTheme = ValueNotifier(ThemeMode.system);

Future<void> chargerModeTheme() async {
  final p = await Storage.lireParametres();
  modeTheme.value = switch (p['theme']) {
    'clair' => ThemeMode.light,
    'sombre' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

Future<void> basculerModeTheme() async {
  final suivant = switch (modeTheme.value) {
    ThemeMode.system => ThemeMode.light,
    ThemeMode.light => ThemeMode.dark,
    ThemeMode.dark => ThemeMode.system,
  };
  modeTheme.value = suivant;
  final p = await Storage.lireParametres();
  p['theme'] = switch (suivant) {
    ThemeMode.light => 'clair',
    ThemeMode.dark => 'sombre',
    ThemeMode.system => 'systeme',
  };
  await Storage.sauverParametres(p);
}

String libelleModeTheme(ThemeMode m) => switch (m) {
      ThemeMode.system => 'Thème : système',
      ThemeMode.light => 'Thème : clair',
      ThemeMode.dark => 'Thème : sombre',
    };
