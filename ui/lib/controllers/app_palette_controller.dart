// Holds the app's palette (#228): Koalino purple, or the accent colour the desktop shares (Windows'
// accent, macOS' accent, the XDG portal's `accent-color` on GNOME 47+ and KDE). Computers ask at
// first start; Settings → General changes it. The accent is read again whenever the window
// comes back to the front, so a change made in the system's settings shows on return. It also
// holds the theme (#230): light, dark, or the system's (the default).

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/widgets.dart';
import 'package:note_taker_ui/infrastructure/app_palette_store.dart';
import 'package:note_taker_ui/presentation/app_theme.dart';

/// The palettes the app can use.
enum AppPalette {
  /// The brand purple, `noteTakerSeedColor`.
  koalino,

  /// The desktop's accent colour; Koalino purple while the desktop shares none.
  system,
}

/// Reads the desktop's accent colour: `null` when it shares none.
typedef AccentReader = Future<Color?> Function();

/// The palette choice and the system's accent colour.
final class AppPaletteController extends ChangeNotifier
    with WidgetsBindingObserver {
  /// Creates the controller over `store`, reading the accent through `readAccent`.
  ///
  /// Inputs: The store and the accent reader. Outputs: A controller on Koalino purple until
  /// [load] reads a choice. Side effects: None until [load].
  AppPaletteController(
      {required AppPaletteStore store,
      required AccentReader readAccent,
      AppPaletteStore? themeStore})
      : _store = store,
        _themeStore = themeStore,
        _readAccent = readAccent;

  final AppPaletteStore _store;

  /// Keeps the theme (`ui-theme`); without it the theme follows the system for this run.
  final AppPaletteStore? _themeStore;
  ThemeMode _themeMode = ThemeMode.system;
  final AccentReader _readAccent;
  AppPalette _palette = AppPalette.koalino;
  Color? _accent;
  bool _observing = false;

  /// The chosen palette.
  AppPalette get palette => _palette;

  /// The chosen theme: light, dark, or the system's.
  ThemeMode get themeMode => _themeMode;

  /// The desktop's accent colour, or `null` when it shares none.
  Color? get systemAccent => _accent;

  /// The colour the theme is generated from.
  Color get seed => _palette == AppPalette.system
      ? (_accent ?? noteTakerSeedColor)
      : noteTakerSeedColor;

  /// Reads the stored choice and the accent, then follows the accent while the app runs.
  ///
  /// Inputs: None. Outputs: Completes once both are read; an unreadable choice is Koalino
  /// purple. Side effects: Reads the store and the desktop; observes the app's lifecycle;
  /// notifies listeners.
  Future<void> load() async {
    final String? stored = await _store.read();
    _palette = AppPalette.values.asNameMap()[stored] ?? AppPalette.koalino;
    _themeMode = ThemeMode.values.asNameMap()[await _themeStore?.read()] ??
        ThemeMode.system;
    await refreshAccent();
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
  }

  /// Reads the desktop's accent again.
  ///
  /// Side effects: Calls the reader (a failure counts as no accent); notifies listeners when it
  /// changed.
  Future<void> refreshAccent() async {
    Color? accent;
    try {
      accent = await _readAccent();
    } on Object {
      accent = null;
    }
    if (accent != _accent) {
      _accent = accent;
      notifyListeners();
    }
  }

  /// Picks the palette.
  ///
  /// Side effects: Notifies listeners at once, then writes the store.
  Future<void> choose(AppPalette palette) async {
    _palette = palette;
    notifyListeners();
    await _store.write(palette.name);
  }

  /// Picks the theme.
  ///
  /// Side effects: Notifies listeners at once, then writes the theme store.
  Future<void> chooseThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await _themeStore?.write(mode.name);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshAccent();
    }
  }

  @override
  void dispose() {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
