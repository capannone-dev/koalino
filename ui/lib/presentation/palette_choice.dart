// The theme choice (#230): System, Light or Dark, as a segmented button. The palette choice
// (#228): two cards, Koalino purple and the system's accent colour, each with a
// small preview of the app drawn in its colours. Shown on the first-run Colours page and in
// Settings → General. Choosing applies at once; arrow keys (WidgetsApp's directional focus) move
// between the cards and Enter or Space chooses. The system card is disabled, with the reason, when the desktop shares no accent.

import 'package:flutter/material.dart';
import 'package:note_taker_ui/controllers/app_palette_controller.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_theme.dart';

/// The card of a palette, for tests.
Key paletteCardKey(AppPalette palette) =>
    ValueKey<String>('palette-${palette.name}');

/// See the file header.
final class PaletteChoice extends StatelessWidget {
  /// Creates the choice over `controller`.
  ///
  /// Side effects: Choosing calls `controller.choose`, which stores the palette.
  const PaletteChoice({required this.controller, super.key});

  final AppPaletteController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) {
          final Color? accent = controller.systemAccent;
          return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: <Widget>[
              _PaletteCard(
                key: paletteCardKey(AppPalette.koalino),
                label: l10n.paletteKoalino,
                seed: noteTakerSeedColor,
                selected: controller.palette == AppPalette.koalino,
                onChosen: () => controller.choose(AppPalette.koalino),
              ),
              _PaletteCard(
                key: paletteCardKey(AppPalette.system),
                label: l10n.paletteSystem,
                seed: accent,
                note: accent == null ? l10n.noSystemAccent : null,
                selected:
                    accent != null && controller.palette == AppPalette.system,
                onChosen: accent == null
                    ? null
                    : () => controller.choose(AppPalette.system),
              ),
            ],
          );
        },
      );
}

final class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    required this.label,
    required this.seed,
    required this.selected,
    required this.onChosen,
    this.note,
    super.key,
  });

  final String label;
  final Color? seed;
  final bool selected;
  final VoidCallback? onChosen;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme preview = ColorScheme.fromSeed(
        seedColor: seed ?? theme.colorScheme.outline,
        brightness: theme.brightness);
    final bool enabled = onChosen != null;
    return Semantics(
      selected: selected,
      enabled: enabled,
      button: true,
      child: SizedBox(
        width: 220,
        child: Material(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
                width: selected ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onChosen,
            child: Opacity(
              opacity: enabled ? 1 : 0.5,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _Preview(colors: preview),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                            color: selected ? theme.colorScheme.primary : null),
                        const SizedBox(width: 8),
                        Expanded(
                            child:
                                Text(label, style: theme.textTheme.titleSmall)),
                      ],
                    ),
                    if (note case final String note) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(note,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny drawing of the app: a rail with a selected item, a list with a selected row, and a
/// primary button.
final class _Preview extends StatelessWidget {
  const _Preview({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, Color color) => Container(
        width: width,
        height: 6,
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(3)));
    return ExcludeSemantics(
      child: Container(
        height: 92,
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 28,
              color: colors.surfaceContainer,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: <Widget>[
                  Container(
                      width: 16,
                      height: 10,
                      decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(5))),
                  const SizedBox(height: 8),
                  bar(12, colors.outlineVariant),
                  const SizedBox(height: 8),
                  bar(12, colors.outlineVariant),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(4)),
                      child: bar(80, colors.onSecondaryContainer),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                        padding: const EdgeInsets.only(left: 5),
                        child: bar(60, colors.outlineVariant)),
                    const Spacer(),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        width: 48,
                        height: 16,
                        decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The theme's segmented button, for tests.
const Key themeModeChoiceKey = ValueKey<String>('theme-mode-choice');

/// System, Light or Dark (#230), applied at once.
final class ThemeModeChoice extends StatelessWidget {
  /// Creates the choice over `controller`.
  ///
  /// Side effects: Choosing calls `controller.chooseThemeMode`, which stores the theme.
  const ThemeModeChoice({required this.controller, super.key});

  final AppPaletteController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) =>
            SegmentedButton<ThemeMode>(
          key: themeModeChoiceKey,
          showSelectedIcon: false,
          segments: <ButtonSegment<ThemeMode>>[
            ButtonSegment<ThemeMode>(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(l10n.themeSystem)),
            ButtonSegment<ThemeMode>(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(l10n.themeLight)),
            ButtonSegment<ThemeMode>(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(l10n.themeDark)),
          ],
          selected: <ThemeMode>{controller.themeMode},
          onSelectionChanged: (Set<ThemeMode> chosen) =>
              controller.chooseThemeMode(chosen.single),
        ),
      );
}
