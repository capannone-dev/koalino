// Specifies the recorder on computers (#226): Record opens a popover where the title is typed at
// once and Enter starts; a recording shows as a strip with the microphone level; Ctrl+Shift+S
// stops, asking first after 10 s; the side panel's notes and Ctrl+Shift+M write timed lines into
// the meeting's notes. Phones keep the recorder page.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/meeting_edit_controller.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/infrastructure/meeting_edit_bridge.dart';
import 'package:note_taker_ui/presentation/desktop_recorder.dart';
import 'package:note_taker_ui/presentation/home_shell.dart';
import 'package:note_taker_ui/presentation/level_meter.dart';

import 'fake_llm_core.dart';
import 'recording_screen_test.dart' show FakeRecordingBridge;

/// The test's clock, moved forward by the tests.
DateTime _clock = DateTime(2026, 12, 3, 10);

typedef _Setup = ({
  FakeRecordingBridge bridge,
  RecordingController controller,
  FakeLlmCore core,
});

Future<_Setup> _pump(WidgetTester tester, {double level = 0.5}) async {
  _clock = DateTime(2026, 12, 3, 10);
  final FakeRecordingBridge bridge = FakeRecordingBridge(startResult: true);
  final RecordingController controller =
      RecordingController(recordingBridge: bridge, now: () => _clock);
  final FakeLlmCore core = FakeLlmCore();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: HomeShell(
      recordingScreenBuilder: (BuildContext context) =>
          const Text('Recorder page'),
      meetingsScreenBuilder: (BuildContext context) =>
          const Text('Meetings screen'),
      voicesScreenBuilder: (BuildContext context) => const Text('People'),
      recordingController: controller,
      desktopRecorder: DesktopRecorderParts(
        editController:
            MeetingEditController(bridge: MeetingEditBridge(call: core.call)),
        activeMeetingId: () async => 'meeting-live',
        readLevel: () => level,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return (bridge: bridge, controller: controller, core: core);
}

Future<void> _ctrlShift(WidgetTester tester, LogicalKeyboardKey key) async {
  // ⌘ on a Mac, Ctrl elsewhere.
  final LogicalKeyboardKey modifier =
      defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

/// The notes texts the core was asked to store, in order.
List<String> _savedNotes(FakeLlmCore core) => <String>[
      for (final (String function, List<String?> arguments) in core.calls)
        if (function == 'note_taker_meeting_edit')
          if (jsonDecode(arguments.single!)
              case {'command': 'set_notes', 'text': final String text})
            text,
    ];

void main() {
  testWidgets('Record opens a popover; Enter starts with the typed title',
      (WidgetTester tester) async {
    final _Setup setup = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('rail-record')));
    await tester.pumpAndSettle();
    expect(find.text('Recorder page'), findsNothing);
    expect(find.byKey(recordStartTitleKey), findsOneWidget);
    // The title field has the keyboard at once.
    await tester.enterText(find.byKey(recordStartTitleKey), 'Weekly sync');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(setup.bridge.requestedTitles, <String?>['Weekly sync']);
    expect(find.byKey(recordStartTitleKey), findsNothing);
    expect(find.byKey(recordingStripKey), findsOneWidget);
    expect(find.text('Weekly sync'), findsOneWidget);
    expect(find.byType(LevelMeter), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Escape closes the popover without recording',
      (WidgetTester tester) async {
    final _Setup setup = await _pump(tester);
    await _ctrlShift(tester, LogicalKeyboardKey.keyR);
    expect(find.byKey(recordStartTitleKey), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(recordStartTitleKey), findsNothing);
    expect(setup.bridge.requestedTitles, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Ctrl+Shift+S stops at once early, and asks after 10 s',
      (WidgetTester tester) async {
    final _Setup setup = await _pump(tester);
    await setup.controller.startRecording(title: 'Short');
    await tester.pumpAndSettle();
    await _ctrlShift(tester, LogicalKeyboardKey.keyS);
    expect(setup.bridge.lifecycleCommands, <String>['stop']);

    await setup.controller.startRecording(title: 'Long');
    _clock = _clock.add(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    await _ctrlShift(tester, LogicalKeyboardKey.keyS);
    expect(find.text('Stop recording?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(setup.bridge.lifecycleCommands, <String>['stop']);
    await _ctrlShift(tester, LogicalKeyboardKey.keyS);
    await tester.tap(find.widgetWithText(FilledButton, 'Stop recording'));
    await tester.pumpAndSettle();
    expect(setup.bridge.lifecycleCommands, <String>['stop', 'stop']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('notes typed in the side panel and marks go into the notes',
      (WidgetTester tester) async {
    final _Setup setup = await _pump(tester);
    setup.core
      ..answer('edit:notes', <String, Object?>{'ok': true, 'notes': 'Agenda'})
      ..answer('edit:set_notes', <String, Object?>{
        'ok': true,
        'notes': 'Agenda\n\n**02:05** Budget approved'
      })
      ..answer('edit:set_notes', <String, Object?>{
        'ok': true,
        'notes': 'Agenda\n\n**02:05** Budget approved\n\n★ **02:05**'
      });
    await setup.controller.startRecording(title: 'Weekly sync');
    _clock = _clock.add(const Duration(minutes: 2, seconds: 5));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('recording-panel-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(recordingPanelKey), findsOneWidget);
    await tester.enterText(find.byKey(quickNoteFieldKey), 'Budget approved');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await _ctrlShift(tester, LogicalKeyboardKey.keyM);
    expect(_savedNotes(setup.core), <String>[
      'Agenda\n\n**02:05** Budget approved',
      'Agenda\n\n**02:05** Budget approved\n\n★ **02:05**',
    ]);
    expect(find.text('Moment marked at 02:05'), findsOneWidget);
    await setup.controller.stopRecording();
    await tester.pumpAndSettle();
    expect(find.byKey(recordingPanelKey), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('phones keep the recorder page', (WidgetTester tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('rail-record')));
    await tester.pumpAndSettle();
    expect(find.text('Recorder page'), findsOneWidget);
    expect(find.byKey(recordStartTitleKey), findsNothing);
  });

  testWidgets('the level meter lights bars as the level rises',
      (WidgetTester tester) async {
    double level = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: StatefulBuilder(
                    builder: (BuildContext context, StateSetter setState) =>
                        LevelMeter(active: true, read: () => level))))));
    level = 0.5;
    await tester.pump(levelMeterInterval * 2);
    final Color lit = tester
        .widget<Container>(find.byKey(const ValueKey<String>('level-bar-0')))
        .decoration
        .let((Decoration? d) => (d! as BoxDecoration).color!);
    final Color unlit = tester
        .widget<Container>(find.byKey(const ValueKey<String>('level-bar-7')))
        .decoration
        .let((Decoration? d) => (d! as BoxDecoration).color!);
    expect(lit, isNot(unlit));
    expect(litBars(0.5, 8), 4);
    expect(litBars(0, 8), 0);
    expect(litBars(1, 8), 8);
    await tester.pumpWidget(const SizedBox());
  });

  test('times in notes are short under an hour', () {
    expect(formatMarkTime(const Duration(minutes: 12, seconds: 41)), '12:41');
    expect(formatMarkTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03');
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
