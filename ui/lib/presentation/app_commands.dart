// The app's commands in one table (#224): each has a label, an icon and, on computers, a key.
// The shell binds the keys, and the command palette, the keyboard-shortcuts sheet, the ≡ app menu
// (Windows and Linux), the macOS menu bar and the tooltips are all built from this table, so they
// cannot disagree.
//
// Keys use "Mod": ⌘ on Apple systems, Ctrl elsewhere.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';

/// Something the owner can do from anywhere in the app.
enum AppCommand {
  /// Opens the recorder.
  record,

  /// Pauses or resumes the recording; only while one runs.
  pauseOrResume,

  /// Stops the recording, asking first after 10 s; only while one runs (#226).
  stopRecording,

  /// Marks the moment in the recorded meeting's notes; only while one runs (#226).
  markMoment,

  /// Opens the command palette.
  palette,

  /// Goes to Meetings.
  meetings,

  /// Goes to Projects.
  projects,

  /// Goes to People.
  people,

  /// Opens Settings.
  settings,

  /// Shows the keyboard shortcuts.
  shortcuts,

  /// Quits, asking first while recording.
  quit;

  /// The command's name in menus and the palette.
  ///
  /// Outputs: A translated label. Side effects: None.
  String get label => switch (this) {
        AppCommand.record => l10n.startRecording,
        AppCommand.pauseOrResume => l10n.pauseOrResumeRecording,
        AppCommand.stopRecording => l10n.stopRecording,
        AppCommand.markMoment => l10n.markMoment,
        AppCommand.palette => l10n.openTheCommandPalette,
        AppCommand.meetings => l10n.meetings,
        AppCommand.projects => l10n.projects,
        AppCommand.people => l10n.people,
        AppCommand.settings => l10n.settings,
        AppCommand.shortcuts => l10n.keyboardShortcuts,
        AppCommand.quit => l10n.quit,
      };

  /// The command's icon.
  IconData get icon => switch (this) {
        AppCommand.record => Icons.mic,
        AppCommand.pauseOrResume => Icons.pause,
        AppCommand.stopRecording => Icons.stop,
        AppCommand.markMoment => Icons.star_outline,
        AppCommand.palette => Icons.search,
        AppCommand.meetings => Icons.event_note_outlined,
        AppCommand.projects => Icons.folder_outlined,
        AppCommand.people => Icons.people_outline,
        AppCommand.settings => Icons.settings_outlined,
        AppCommand.shortcuts => Icons.keyboard_outlined,
        AppCommand.quit => Icons.logout,
      };

  /// The key with a modifier that runs the command, or `null` when it has none. Single keys
  /// (R, ?) are added by the shell and never fire while typing.
  ///
  /// Outputs: The activator for this platform. Side effects: None.
  SingleActivator? get activator => switch (this) {
        AppCommand.record => mod(LogicalKeyboardKey.keyR, shift: true),
        AppCommand.pauseOrResume => mod(LogicalKeyboardKey.keyP, shift: true),
        AppCommand.stopRecording => mod(LogicalKeyboardKey.keyS, shift: true),
        // ⌘M minimizes on a Mac, so every recording key is Mod+Shift.
        AppCommand.markMoment => mod(LogicalKeyboardKey.keyM, shift: true),
        AppCommand.palette => mod(LogicalKeyboardKey.keyK),
        AppCommand.meetings => mod(LogicalKeyboardKey.digit1),
        AppCommand.projects => mod(LogicalKeyboardKey.digit2),
        AppCommand.people => mod(LogicalKeyboardKey.digit3),
        AppCommand.settings => mod(LogicalKeyboardKey.comma),
        AppCommand.shortcuts => mod(LogicalKeyboardKey.slash),
        AppCommand.quit => mod(LogicalKeyboardKey.keyQ),
      };
}

/// The modifier-based shortcut for `key`: ⌘ on Apple systems, Ctrl elsewhere.
///
/// Inputs: The key and whether Shift is part of it. Outputs: The activator. Side effects: None.
SingleActivator mod(LogicalKeyboardKey key, {bool shift = false}) =>
    usesCommandKey
        ? SingleActivator(key, meta: true, shift: shift)
        : SingleActivator(key, control: true, shift: shift);

/// How `activator` is written on this platform: "Ctrl+Shift+R" on Windows and Linux, "⇧⌘R" on
/// macOS.
///
/// Inputs: The activator. Outputs: Its label. Side effects: None.
String shortcutLabel(SingleActivator activator) {
  final String key = _keyName(activator.trigger);
  if (usesCommandKey) {
    return <String>[
      if (activator.control) '⌃',
      if (activator.alt) '⌥',
      if (activator.shift) '⇧',
      if (activator.meta) '⌘',
      key,
    ].join();
  }
  return <String>[
    if (activator.control) 'Ctrl',
    if (activator.alt) 'Alt',
    if (activator.shift) 'Shift',
    if (activator.meta) 'Super',
    key,
  ].join('+');
}

String _keyName(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.comma) return ',';
  if (key == LogicalKeyboardKey.slash) return '/';
  if (key == LogicalKeyboardKey.escape) return 'Esc';
  if (key == LogicalKeyboardKey.arrowLeft) return '←';
  if (key == LogicalKeyboardKey.bracketLeft) return '[';
  return key.keyLabel.toUpperCase();
}

/// `label` followed by the command's key on computers, for a tooltip: "Meetings (Ctrl+1)".
///
/// Inputs: The text and the command. Outputs: The tooltip text; phones get `label` alone.
/// Side effects: None.
String withShortcut(String label, AppCommand command) {
  final SingleActivator? activator = command.activator;
  if (!isDesktopPlatform || activator == null) {
    return label;
  }
  return '$label (${shortcutLabel(activator)})';
}
