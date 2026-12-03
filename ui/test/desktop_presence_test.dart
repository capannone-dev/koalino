// Specifies Koalino's presence outside its window (#226): the tray icon follows the recording,
// with the time in its tooltip; the computer is kept awake while recording; and a desktop
// without a tray (GNOME without the extension) is noticed.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/desktop_presence_controller.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';

import 'desktop_app_frame_test.dart' show FakeDesktopWindow;
import 'recording_screen_test.dart' show FakeRecordingBridge;

void main() {
  test('the tray and the sleep inhibition follow the recording', () {
    fakeAsync((FakeAsync async) {
      DateTime now = DateTime(2026, 12, 3, 10);
      final FakeDesktopWindow window = FakeDesktopWindow();
      final RecordingController recording = RecordingController(
          recordingBridge: FakeRecordingBridge(startResult: true),
          now: () => now);
      final DesktopPresenceController presence =
          DesktopPresenceController(window: window, recording: recording)
            ..start();
      async.flushMicrotasks();
      expect(window.trays.single.state, DesktopTrayState.idle);
      expect(window.trays.single.labels['record'], 'New recording');
      expect(window.inhibitions, isEmpty);

      recording.startRecording(title: 'Weekly sync');
      async.flushMicrotasks();
      expect(window.trays.last.state, DesktopTrayState.recording);
      expect(window.trays.last.tooltip, 'Recording 0:00:00 — Weekly sync');
      expect(window.inhibitions, <bool>[true]);

      now = now.add(const Duration(seconds: 12));
      async.elapse(const Duration(seconds: 1));
      expect(window.trays.last.tooltip, 'Recording 0:00:12 — Weekly sync');

      recording.pauseRecording();
      async.flushMicrotasks();
      expect(window.trays.last.state, DesktopTrayState.paused);
      expect(window.inhibitions, <bool>[true], reason: 'still a recording');

      recording.stopRecording();
      async.flushMicrotasks();
      expect(window.trays.last.state, DesktopTrayState.idle);
      expect(window.inhibitions, <bool>[true, false]);
      presence.dispose();
    });
  });

  test('a desktop without a tray is noticed', () {
    fakeAsync((FakeAsync async) {
      final FakeDesktopWindow window = FakeDesktopWindow()..trayIsShown = false;
      final DesktopPresenceController presence = DesktopPresenceController(
          window: window,
          recording: RecordingController(
              recordingBridge: FakeRecordingBridge(startResult: true)))
        ..start();
      expect(presence.trayMissing.value, isFalse);
      async.elapse(const Duration(seconds: 3));
      expect(presence.trayMissing.value, isTrue);
      presence.dispose();
    });
  });
}
