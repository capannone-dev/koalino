// Keeps Koalino present outside its window on computers (#226): the tray icon follows the
// recording (a red dot and "Recording 00:12 — Weekly sync" while recording, its menu pausing,
// stopping or marking), and the computer is kept from sleeping while a meeting is recorded. It
// also finds out whether the desktop shows tray icons at all, so the app can suggest GNOME's
// AppIndicator extension.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/recording_screen.dart'
    show formatRecordedTime;

/// Follows the recording into the tray and the system's sleep. See the file header.
final class DesktopPresenceController {
  /// Creates the controller.
  ///
  /// Inputs: The runner's `window` and the `recording`; `trayCheckDelay`, how long after showing
  /// the icon to ask whether the desktop shows it.
  /// Outputs: The controller; call `start`. Side effects: None until started.
  DesktopPresenceController({
    required DesktopWindow window,
    required RecordingController recording,
    Duration trayCheckDelay = const Duration(seconds: 2),
  })  : _window = window,
        _recording = recording,
        _trayCheckDelay = trayCheckDelay;

  final DesktopWindow _window;
  final RecordingController _recording;
  final Duration _trayCheckDelay;

  /// `true` once it is known that the desktop shows no tray icon.
  final ValueNotifier<bool> trayMissing = ValueNotifier<bool>(false);

  Timer? _ticker;
  Timer? _trayCheck;
  bool _inhibiting = false;
  DesktopTray? _shown;

  /// Shows the tray icon and starts following the recording.
  ///
  /// Side effects: Talks to the runner; checks the tray host after `trayCheckDelay`.
  void start() {
    _recording.addListener(_update);
    _update();
    _trayCheck = Timer(_trayCheckDelay, () async {
      trayMissing.value = !await _window.trayShown();
    });
  }

  /// The tray's state now.
  DesktopTrayState get _state => switch (_recording.state) {
        RecordingUiState.recording => DesktopTrayState.recording,
        RecordingUiState.paused => DesktopTrayState.paused,
        RecordingUiState.stopping => DesktopTrayState.stopping,
        _ => DesktopTrayState.idle,
      };

  void _update() {
    final DesktopTrayState state = _state;
    final String time = formatRecordedTime(_recording.recordedTime);
    final String title = _recording.activeTitle ?? l10n.recordingNow;
    final DesktopTray tray = (
      state: state,
      tooltip: switch (state) {
        DesktopTrayState.recording => l10n.trayRecording(time, title),
        DesktopTrayState.paused => l10n.trayPaused(time, title),
        DesktopTrayState.stopping => l10n.finishingTranscription,
        DesktopTrayState.idle => 'Koalino',
      },
      labels: <String, String>{
        'open': l10n.openKoalino,
        'record': l10n.newRecording,
        'pause': l10n.pause,
        'resume': l10n.resume,
        'stop': l10n.stopRecording,
        'mark': l10n.markMoment,
        'quit': l10n.quit,
      },
    );
    if (tray != _shown) {
      _shown = tray;
      unawaited(_window.setTray(tray));
    }
    // The tooltip's time moves every second while recording.
    if (state == DesktopTrayState.recording) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _update());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
    final bool inhibit = state != DesktopTrayState.idle;
    if (inhibit != _inhibiting) {
      _inhibiting = inhibit;
      unawaited(_window.inhibitSleep(inhibit));
    }
  }

  /// Stops following. Side effects: Cancels the timers; releases the sleep inhibition.
  void dispose() {
    _recording.removeListener(_update);
    _ticker?.cancel();
    _trayCheck?.cancel();
    if (_inhibiting) {
      unawaited(_window.inhibitSleep(false));
    }
    trayMissing.dispose();
  }
}
