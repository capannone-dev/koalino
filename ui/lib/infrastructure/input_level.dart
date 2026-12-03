// Reads the recording's input level from the Rust core (`note_taker_input_level`, #226) for the
// level meter on computers. The core keeps the level in an atomic, so the call never waits and
// runs on the UI thread. Only the number crosses: no audio.

import 'dart:ffi';

import 'package:note_taker_ui/infrastructure/core_library.dart';

/// Reads the current input level: 0–1 (−60 to 0 dBFS), 0 while paused, below 0 with no
/// recording.
typedef InputLevelReader = double Function();

/// The core's reader, looked up once; `null` when the core library cannot be opened.
InputLevelReader? _coreReader;

/// Reads the level from the core.
///
/// Outputs: The level, or −1 when the core is unavailable. Side effects: Opens the core library
/// on first use; afterwards reads one atomic.
double readInputLevel() {
  try {
    _coreReader ??= openCoreLibrary()
        .lookupFunction<Float Function(), double Function()>(
            'note_taker_input_level');
  } on Object {
    return -1;
  }
  return _coreReader?.call() ?? -1;
}
