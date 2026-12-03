// Keeps the app's palette (#228), Koalino purple or the system's accent colour, in a one-line
// file in the app's data directory, `ui-palette`, the same way the app language is kept
// (`app_language_store.dart`). Flutter owns this setting; the Rust core never reads it.

import 'dart:io';

import 'package:note_taker_ui/infrastructure/app_configuration.dart';

/// Reads and writes the palette choice.
abstract interface class AppPaletteStore {
  /// Returns the stored palette name, or `null` when none is stored or it cannot be read.
  Future<String?> read();

  /// Stores `name`. Failures are swallowed: the choice then lasts for this run only.
  Future<void> write(String name);
}

/// Stores the choice in `<data directory>/ui-palette`.
final class FileAppPaletteStore implements AppPaletteStore {
  /// Creates the store; `directory` returns the folder to use (the app's data directory unless
  /// replaced in tests).
  const FileAppPaletteStore({this.directory = appDataDirectory});

  /// Returns the folder holding the file.
  final Future<Directory> Function() directory;

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}ui-palette');

  /// Side effects: Reads the file.
  @override
  Future<String?> read() async {
    try {
      final String text = (await (await _file()).readAsString()).trim();
      return text.isEmpty ? null : text;
    } on Object {
      return null;
    }
  }

  /// Side effects: Creates the data directory if needed, then writes the file.
  @override
  Future<void> write(String name) async {
    try {
      final File file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString('$name\n', flush: true);
    } on Object {
      return;
    }
  }
}
