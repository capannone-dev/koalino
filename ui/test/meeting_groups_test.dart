// Specifies the meeting list's date groups on computers (#225): Today, Yesterday, Earlier this
// week (from the locale's first day of the week), then one group per month, with the year only
// for other years.

import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/presentation/meeting_groups.dart';

MeetingSummary _at(String id, DateTime when) => MeetingSummary(
    meetingId: id, title: id, createdAt: when, durationMs: 60000);

void main() {
  // Thursday 3 December 2026, 15:00 local time.
  final DateTime now = DateTime(2026, 12, 3, 15);

  test('today, yesterday, this week and months, in list order', () {
    final List<MeetingSummary> newestFirst = <MeetingSummary>[
      _at('a', DateTime(2026, 12, 3, 9)),
      _at('b', DateTime(2026, 12, 2, 18)),
      _at('c', DateTime(2026, 11, 30, 10)), // Monday of this week
      _at('d', DateTime(2026, 11, 29, 10)), // Sunday: last week
      _at('e', DateTime(2026, 11, 2, 10)),
      _at('f', DateTime(2025, 11, 20, 10)),
    ];
    final List<MeetingGroup> groups =
        groupMeetingsByPeriod(newestFirst, now, firstDayOfWeekIndex: 1);
    expect(<String>[
      for (final MeetingGroup g in groups) g.label
    ], <String>[
      'Today',
      'Yesterday',
      'Earlier this week',
      'November',
      'November 2025'
    ]);
    expect(<int>[for (final MeetingGroup g in groups) g.meetings.length],
        <int>[1, 1, 1, 2, 1]);
  });

  test('a week starting on Sunday keeps Sunday in this week', () {
    expect(
        meetingPeriodOf(DateTime(2026, 11, 29, 10), now,
            firstDayOfWeekIndex: 0),
        const ThisWeekPeriod());
    expect(
        meetingPeriodOf(DateTime(2026, 11, 29, 10), now,
            firstDayOfWeekIndex: 1),
        const MonthPeriod(2026, 11));
  });

  test('on the first day of the week nothing is "earlier this week"', () {
    final DateTime monday = DateTime(2026, 11, 30, 12);
    expect(
        meetingPeriodOf(DateTime(2026, 11, 28, 10), monday,
            firstDayOfWeekIndex: 1),
        const MonthPeriod(2026, 11));
    expect(
        meetingPeriodOf(DateTime(2026, 11, 29, 10), monday,
            firstDayOfWeekIndex: 1),
        const YesterdayPeriod());
  });

  test('a meeting from a moment in the future counts as today', () {
    expect(
        meetingPeriodOf(now.add(const Duration(hours: 2)), now,
            firstDayOfWeekIndex: 1),
        const TodayPeriod());
  });
}
