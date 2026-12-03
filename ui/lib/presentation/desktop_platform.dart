// Tells the presentation layer whether it runs on a computer (Linux, Windows, macOS), so screens
// can follow desktop conventions (pointer wording, keyboard shortcuts, denser layouts) while
// phones keep their touch layouts (#223).
//
// It reads `defaultTargetPlatform`, not `dart:io`'s `Platform`, so widget tests can switch it
// with `debugDefaultTargetPlatformOverride` (Flutter's tests default to Android).

import 'package:flutter/foundation.dart';

/// Whether the app runs on a desktop operating system.
///
/// Inputs: None. Outputs: `true` on Linux, Windows and macOS (or under a matching test override).
/// Side effects: None.
bool get isDesktopPlatform => switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.windows ||
      TargetPlatform.macOS =>
        true,
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia =>
        false,
    };

/// Whether shortcuts use ⌘ (Apple systems) rather than Ctrl.
///
/// Inputs: None. Outputs: `true` on macOS and iOS. Side effects: None.
bool get usesCommandKey =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;
