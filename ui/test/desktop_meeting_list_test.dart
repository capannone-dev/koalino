// Specifies the meeting list on computers (#225): date group headers, an instant title filter,
// the newest meeting chosen at once beside the list, arrow keys moving the selection, Ctrl-click
// and Shift-click choosing several meetings, Delete asking first, and F2 renaming.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/meeting_list_controller.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/presentation/desktop_meeting_list.dart';
import 'package:note_taker_ui/presentation/meeting_list_screen.dart';

import 'fake_meeting_bridge.dart';

MeetingSummary _meeting(String id, String title, DateTime when) =>
    MeetingSummary(
        meetingId: id, title: title, createdAt: when, durationMs: 120000);

/// Three meetings, oldest first as the core lists them: two last month, one today.
List<MeetingSummary> _meetings() {
  final DateTime now = DateTime.now();
  return <MeetingSummary>[
    _meeting('m-old', 'Budget review', DateTime(now.year - 1, 3, 4, 10)),
    _meeting('m-mid', 'Design sync', DateTime(now.year - 1, 3, 9, 10)),
    _meeting(
        'm-new', 'Weekly standup', now.subtract(const Duration(minutes: 5))),
  ];
}

Future<MeetingListController> _pump(WidgetTester tester,
    {Size size = const Size(1280, 800)}) async {
  final List<MeetingSummary> meetings = _meetings();
  final MeetingListController controller = MeetingListController(
    meetingBridge:
        FakeMeetingBridge(meetings: meetings, details: <String, MeetingDetail>{
      for (final MeetingSummary meeting in meetings)
        meeting.meetingId: MeetingDetail(
            summary: meeting,
            transcript: null,
            segments: const <MeetingTranscriptSegment>[]),
    }),
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester
      .pumpWidget(MaterialApp(home: MeetingListScreen(controller: controller)));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('groups by date and chooses the newest meeting beside the list',
      (WidgetTester tester) async {
    final MeetingListController controller = await _pump(tester);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.textContaining('MARCH'), findsOneWidget);
    expect(controller.selectedMeetingId, 'm-new');
    expect(find.byTooltip('Refresh'), findsNothing,
        reason: 'F5 and the ⋯ menu reload instead');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the filter narrows the list as the owner types',
      (WidgetTester tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(meetingFilterFieldKey), 'sync');
    await tester.pumpAndSettle();
    expect(find.text('Design sync'), findsWidgets);
    expect(find.text('Budget review'), findsNothing);
    await tester.enterText(find.byKey(meetingFilterFieldKey), 'zzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No meeting title matches'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Ctrl+F and / go to the filter', (WidgetTester tester) async {
    await _pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final EditableText field = tester.widget<EditableText>(find.descendant(
        of: find.byKey(meetingFilterFieldKey),
        matching: find.byType(EditableText)));
    expect(field.focusNode.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('arrow keys, Home and End move the meeting shown',
      (WidgetTester tester) async {
    final MeetingListController controller = await _pump(tester);
    await tester.tap(find.text('Weekly standup').first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(controller.selectedMeetingId, 'm-mid');
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(controller.selectedMeetingId, 'm-old');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(controller.selectedMeetingId, 'm-new');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(controller.selectedMeetingId, 'm-new', reason: 'stops at the top');
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('Delete asks before deleting; F2 renames',
      (WidgetTester tester) async {
    await _pump(tester);
    await tester.tap(find.text('Weekly standup').first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete Weekly standup?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    expect(find.text('Rename meeting'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Ctrl-click and Shift-click choose several meetings',
      (WidgetTester tester) async {
    await _pump(tester);
    await tester.tap(find.text('Weekly standup').first);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Budget review'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(meetingSelectionBarKey), findsOneWidget);
    expect(find.text('3 selected'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Design sync'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a narrow window opens the meeting as a page on Enter',
      (WidgetTester tester) async {
    final MeetingListController controller =
        await _pump(tester, size: const Size(720, 700));
    expect(controller.selectedMeetingId, isNull,
        reason: 'nothing is shown beside the list');
    // ↓ in the filter goes into the list, and ↓ again chooses the first meeting.
    await tester.tap(find.byKey(meetingFilterFieldKey));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(controller.selectedMeetingId, 'm-new');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(meetingFilterFieldKey), findsNothing,
        reason: 'the meeting page is in front');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
