// Specifies the meeting page on computers (#225): the title is renamed in place (double-click,
// Enter saves, Escape cancels), a wide pane puts Summary, Notes and Files beside the transcript,
// Ctrl/⌘+F finds text in the transcript, and a passage's buttons show under the pointer.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/meeting_edit_controller.dart';
import 'package:note_taker_ui/controllers/meeting_list_controller.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/infrastructure/meeting_edit_bridge.dart';
import 'package:note_taker_ui/presentation/hover_reveal.dart';
import 'package:note_taker_ui/presentation/meeting_detail_screen.dart';
import 'package:note_taker_ui/presentation/rename_meeting_dialog.dart';
import 'package:note_taker_ui/presentation/transcript_find.dart';

import 'fake_llm_core.dart';
import 'fake_meeting_bridge.dart';

Future<FakeMeetingBridge> _pump(WidgetTester tester,
    {Size size = const Size(900, 800), bool withEdits = false}) async {
  final FakeMeetingBridge bridge = FakeMeetingBridge(
      meetings: <MeetingSummary>[titledMeeting],
      details: <String, MeetingDetail>{'meeting-titled': titledMeetingDetail});
  final MeetingListController controller =
      MeetingListController(meetingBridge: bridge);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: MeetingDetailScreen(
      controller: controller,
      meetingId: 'meeting-titled',
      editController: withEdits
          ? MeetingEditController(
              bridge: MeetingEditBridge(call: FakeLlmCore().call))
          : null,
    ),
  ));
  await tester.pumpAndSettle();
  return bridge;
}

void main() {
  group('the title is renamed in place (#225)', () {
    testWidgets('double-click, type, Enter saves', (WidgetTester tester) async {
      final FakeMeetingBridge bridge = await _pump(tester);
      await tester.tap(find.byKey(editableMeetingTitleKey));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(editableMeetingTitleKey));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(editableMeetingTitleFieldKey), 'Roadmap review');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(bridge.renameRequests.single.newTitle, 'Roadmap review');
      expect(find.byKey(editableMeetingTitleFieldKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('Escape cancels; an empty title is refused',
        (WidgetTester tester) async {
      final FakeMeetingBridge bridge = await _pump(tester);
      await tester.tap(find.byKey(editableMeetingTitleKey));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(editableMeetingTitleKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(editableMeetingTitleFieldKey), '  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(editableMeetingTitleFieldKey), findsOneWidget,
          reason: 'stays open with the reason');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(editableMeetingTitleFieldKey), findsNothing);
      expect(find.text('Project Sync'), findsOneWidget);
      expect(bridge.renameRequests, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('a wide pane shows Files beside the transcript (#225)',
      (WidgetTester tester) async {
    await _pump(tester, size: const Size(1400, 800));
    expect(find.byKey(meetingSidePanelKey), findsOneWidget);
    expect(find.text('Hello team.'), findsOneWidget,
        reason: 'the transcript is always on screen');
    expect(find.byKey(meetingFilesTabKey), findsOneWidget);
    expect(find.byKey(meetingTranscriptTabKey), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a narrower pane keeps tabs', (WidgetTester tester) async {
    await _pump(tester);
    expect(find.byKey(meetingSidePanelKey), findsNothing);
    expect(find.byKey(meetingTranscriptTabKey), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Ctrl+F finds text in the transcript (#225)',
      (WidgetTester tester) async {
    await _pump(tester, size: const Size(1400, 800));
    await tester.tap(find.text('Hello team.'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(transcriptFindFieldKey), findsOneWidget);
    await tester.enterText(find.byKey(transcriptFindFieldKey), 'week');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    await tester.enterText(find.byKey(transcriptFindFieldKey), 'nowhere');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(transcriptFindFieldKey), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  test('matches are marked without changing the text', () {
    const TextStyle mark = TextStyle(fontWeight: FontWeight.bold);
    final List<TextSpan> spans =
        markMatches('See you next Week, week.', 'week', mark);
    expect(spans.map((TextSpan span) => span.text).join(),
        'See you next Week, week.');
    expect(<String?>[
      for (final TextSpan span in spans)
        if (span.style == mark) span.text
    ], <String>[
      'Week',
      'week'
    ]);
  });

  testWidgets("a passage's Correct button shows under the pointer (#225)",
      (WidgetTester tester) async {
    await _pump(tester, withEdits: true);
    await tester.tap(find.byKey(meetingTranscriptTabKey));
    await tester.pumpAndSettle();
    double opacityOf(Finder button) => tester
        .widget<AnimatedOpacity>(
            find.ancestor(of: button, matching: find.byType(AnimatedOpacity)))
        .opacity;
    final Finder correct = find.byKey(const ValueKey<String>('correct-0'));
    expect(find.byType(RevealedAction), findsWidgets);
    expect(opacityOf(correct), 0);
    final TestGesture mouse =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Hello team.')));
    await tester.pumpAndSettle();
    expect(opacityOf(correct), 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
