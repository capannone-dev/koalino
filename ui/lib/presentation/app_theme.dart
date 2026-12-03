// Defines the app's Material 3 light and dark themes from one seed colour.
//
// Phones use Material's defaults. Computers (#228) get a desktop variant: neutral greys for
// surfaces with the seed colour kept for accents (the primary button, the selected item, focus,
// links), 6 px corners instead of pills, compact density, a shorter tooltip delay and fading
// pages. The seed is Koalino purple or the system's accent colour (`AppPaletteController`).

import 'package:flutter/material.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';

/// The brand colour both schemes are generated from: the logo's purple, as in
/// `branding/tokens.json` (#206), which the web dashboard and the browser extension also follow.
const Color noteTakerSeedColor = Color(0xFF571775);

/// The corner radius of buttons, fields and cards on computers.
const double desktopCornerRadius = 6;

/// Builds the app theme for `brightness`.
///
/// Inputs: The brightness the system asks for, and the `seed` colour (Koalino purple unless the
/// owner chose the system's accent). Outputs: A Material 3 theme whose colour scheme is generated
/// from the seed, so light and dark use matching tones and contrast; on computers, the desktop
/// variant described in the file header. Side effects: None.
ThemeData noteTakerTheme(Brightness brightness,
    {Color seed = noteTakerSeedColor}) {
  final ColorScheme brand =
      ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  if (!isDesktopPlatform) {
    return ThemeData(colorScheme: brand, useMaterial3: true);
  }
  // Neutral tones of the same seed: greys with a faint tint, so panes read as surfaces and the
  // accent stands out only where it means something.
  final ColorScheme neutral = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.neutral);
  final ColorScheme scheme = brand.copyWith(
    surface: neutral.surface,
    surfaceContainerLowest: neutral.surfaceContainerLowest,
    surfaceContainerLow: neutral.surfaceContainerLow,
    surfaceContainer: neutral.surfaceContainer,
    surfaceContainerHigh: neutral.surfaceContainerHigh,
    surfaceContainerHighest: neutral.surfaceContainerHighest,
    onSurfaceVariant: neutral.onSurfaceVariant,
    outlineVariant: neutral.outlineVariant,
  );
  const RoundedRectangleBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(desktopCornerRadius)));
  const PageTransitionsTheme fade = PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
    },
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    // Pages fade on computers instead of sliding like a phone's (#224).
    pageTransitionsTheme: fade,
    // The app bar's last action keeps a gap from the window's edge (#223).
    appBarTheme: const AppBarThemeData(
        actionsPadding: EdgeInsetsDirectional.only(end: 8)),
    filledButtonTheme:
        FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape)),
    outlinedButtonTheme:
        OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: shape)),
    textButtonTheme:
        TextButtonThemeData(style: TextButton.styleFrom(shape: shape)),
    elevatedButtonTheme:
        ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: shape)),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(shape: shape)),
    cardTheme: const CardThemeData(elevation: 0, shape: shape),
    dialogTheme: const DialogThemeData(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)))),
    inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(desktopCornerRadius)))),
    tooltipTheme:
        const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}
