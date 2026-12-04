// Specifies the app's palette (#228): Koalino purple or the system's accent colour, chosen on the
// first-run Colours page (computers only) and in Settings, stored between runs, applied at once,
// and Koalino purple whenever the desktop shares no accent. Any seed keeps readable buttons.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/app_palette_controller.dart';
import 'package:note_taker_ui/infrastructure/app_palette_store.dart';
import 'package:note_taker_ui/infrastructure/seen_tips_store.dart';
import 'package:note_taker_ui/presentation/app_theme.dart';
import 'package:note_taker_ui/presentation/first_run_flow.dart';
import 'package:note_taker_ui/presentation/palette_choice.dart';

/// Keeps the palette in memory, counting writes.
final class MemoryPaletteStore implements AppPaletteStore {
  MemoryPaletteStore([this.stored]);

  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String name) async => stored = name;
}

const Color _blue = Color(0xFF0078D4);

Future<AppPaletteController> _controller(
    {String? stored, Color? accent}) async {
  final AppPaletteController controller = AppPaletteController(
      store: MemoryPaletteStore(stored), readAccent: () async => accent);
  await controller.load();
  return controller;
}

Future<void> _pumpFlow(
    WidgetTester tester, AppPaletteController palette) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: FirstRunFlow(
      store: MemorySeenTipsStore(),
      paletteController: palette,
      child: const Scaffold(body: Text('The app')),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the controller stores the choice and falls back to purple',
      (WidgetTester tester) async {
    final AppPaletteController fresh = await _controller(accent: _blue);
    expect(fresh.palette, AppPalette.koalino, reason: 'the default');
    expect(fresh.seed, noteTakerSeedColor);
    await fresh.choose(AppPalette.system);
    expect(fresh.seed, _blue);

    final AppPaletteController stored =
        await _controller(stored: 'system', accent: null);
    expect(stored.palette, AppPalette.system);
    expect(stored.seed, noteTakerSeedColor,
        reason: 'no accent shared: Koalino purple applies');
    final AppPaletteController broken =
        await _controller(stored: 'rainbow', accent: _blue);
    expect(broken.palette, AppPalette.koalino);
    fresh.dispose();
    stored.dispose();
    broken.dispose();
  });

  testWidgets('the theme is light, dark or the system\'s, and stored',
      (WidgetTester tester) async {
    final MemoryPaletteStore themes = MemoryPaletteStore('dark');
    final AppPaletteController palette = AppPaletteController(
        store: MemoryPaletteStore(),
        themeStore: themes,
        readAccent: () async => null);
    await palette.load();
    expect(palette.themeMode, ThemeMode.dark);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ThemeModeChoice(controller: palette))));
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(palette.themeMode, ThemeMode.light);
    expect(themes.stored, 'light');
    final AppPaletteController fresh = AppPaletteController(
        store: MemoryPaletteStore(),
        themeStore: MemoryPaletteStore(),
        readAccent: () async => null);
    await fresh.load();
    expect(fresh.themeMode, ThemeMode.system, reason: 'the default');
    palette.dispose();
    fresh.dispose();
  });

  testWidgets('computers choose the colours at first start',
      (WidgetTester tester) async {
    final AppPaletteController palette = await _controller(accent: _blue);
    await _pumpFlow(tester, palette);
    await tester.tap(find.byKey(firstRunNextKey));
    await tester.pumpAndSettle();
    expect(find.text("Choose Koalino's colours"), findsOneWidget);
    await tester.tap(find.byKey(paletteCardKey(AppPalette.system)));
    await tester.pumpAndSettle();
    expect(palette.palette, AppPalette.system, reason: 'applied at once');
    palette.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a desktop without an accent offers only purple',
      (WidgetTester tester) async {
    final AppPaletteController palette = await _controller(accent: null);
    await _pumpFlow(tester, palette);
    await tester.tap(find.byKey(firstRunNextKey));
    await tester.pumpAndSettle();
    expect(find.text('Your desktop does not share an accent colour.'),
        findsOneWidget);
    await tester.tap(find.byKey(paletteCardKey(AppPalette.system)));
    await tester.pumpAndSettle();
    expect(palette.palette, AppPalette.koalino);
    palette.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('phones are not asked', (WidgetTester tester) async {
    final AppPaletteController palette = await _controller(accent: _blue);
    await _pumpFlow(tester, palette);
    expect(find.text("Choose Koalino's colours"), findsNothing);
    await tester.tap(find.byKey(firstRunNextKey));
    await tester.pumpAndSettle();
    expect(find.text('The app'), findsOneWidget,
        reason: 'the welcome page was the only one');
    palette.dispose();
  });

  test('buttons stay readable whatever the accent', () {
    double luminance(Color color) => color.computeLuminance();
    double contrast(Color a, Color b) {
      final double high =
          luminance(a) > luminance(b) ? luminance(a) : luminance(b);
      final double low =
          luminance(a) > luminance(b) ? luminance(b) : luminance(a);
      return (high + 0.05) / (low + 0.05);
    }

    for (final Color seed in <Color>[
      const Color(0xFFFFFF66), // pale yellow
      const Color(0xFFCCCCCC), // light grey
      const Color(0xFF000000),
      const Color(0xFF00FF00),
      _blue,
      noteTakerSeedColor,
    ]) {
      for (final Brightness brightness in Brightness.values) {
        final ColorScheme scheme =
            noteTakerTheme(brightness, seed: seed).colorScheme;
        expect(contrast(scheme.primary, scheme.onPrimary),
            greaterThanOrEqualTo(4.5),
            reason: '$seed $brightness');
      }
    }
  });

  testWidgets('computers get neutral surfaces and square-ish buttons',
      (WidgetTester tester) async {
    final ThemeData desktop = noteTakerTheme(Brightness.light);
    final ColorScheme neutral = ColorScheme.fromSeed(
        seedColor: noteTakerSeedColor,
        dynamicSchemeVariant: DynamicSchemeVariant.neutral);
    expect(desktop.colorScheme.surface, neutral.surface);
    expect(desktop.visualDensity, VisualDensity.compact);
    final OutlinedBorder? shape =
        desktop.filledButtonTheme.style?.shape?.resolve(<WidgetState>{});
    expect((shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(desktopCornerRadius));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
