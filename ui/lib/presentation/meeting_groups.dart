// Groups the meeting list by when meetings happened (#225): Today, Yesterday, Earlier this week,
// then one group per month ("November 2026"). Computers show these as headers in the list, so a
// long list reads like a mail client's or a file manager's.
//
// Pure functions of the meetings and the current time, in local time, so they are unit tested.

import 'package:intl/intl.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/meeting_time.dart';

/// A group of meetings under one header.
typedef MeetingGroup = ({String label, List<MeetingSummary> meetings});

/// The kind of group a meeting falls in, before it is worded.
sealed class MeetingPeriod {
  const MeetingPeriod();
}

/// Today.
final class TodayPeriod extends MeetingPeriod {
  const TodayPeriod();
  @override
  bool operator ==(Object other) => other is TodayPeriod;
  @override
  int get hashCode => 1;
}

/// Yesterday.
final class YesterdayPeriod extends MeetingPeriod {
  const YesterdayPeriod();
  @override
  bool operator ==(Object other) => other is YesterdayPeriod;
  @override
  int get hashCode => 2;
}

/// Earlier in the current week (from its first day, before yesterday).
final class ThisWeekPeriod extends MeetingPeriod {
  const ThisWeekPeriod();
  @override
  bool operator ==(Object other) => other is ThisWeekPeriod;
  @override
  int get hashCode => 3;
}

/// A calendar month, for everything older.
final class MonthPeriod extends MeetingPeriod {
  const MonthPeriod(this.year, this.month);
  final int year;
  final int month;
  @override
  bool operator ==(Object other) =>
      other is MonthPeriod && other.year == year && other.month == month;
  @override
  int get hashCode => Object.hash(year, month);
}

/// The period `instant` falls in, seen from `now`.
///
/// Inputs: The meeting's time and the current time (any zone; compared in local time), and the
/// week's first day as `MaterialLocalizations.firstDayOfWeekIndex` gives it (0 = Sunday,
/// 1 = Monday). Outputs: The period. Side effects: None.
MeetingPeriod meetingPeriodOf(DateTime instant, DateTime now,
    {required int firstDayOfWeekIndex}) {
  final DateTime local = instant.toLocal();
  final DateTime current = now.toLocal();
  final DateTime day = DateTime.utc(local.year, local.month, local.day);
  final DateTime today = DateTime.utc(current.year, current.month, current.day);
  final int daysAgo = today.difference(day).inDays;
  if (daysAgo <= 0) return const TodayPeriod();
  if (daysAgo == 1) return const YesterdayPeriod();
  // DateTime.weekday: Monday = 1 … Sunday = 7; the index: Sunday = 0, Monday = 1 ….
  final int daysSinceWeekStart =
      (today.weekday % 7 - firstDayOfWeekIndex + 7) % 7;
  if (daysAgo <= daysSinceWeekStart) return const ThisWeekPeriod();
  return MonthPeriod(local.year, local.month);
}

/// Splits `newestFirst` into consecutive groups by period, keeping its order.
///
/// Inputs: Meetings newest first, the current time and the week's first day (see
/// [meetingPeriodOf]). Outputs: The groups, each worded in the app's language.
/// Side effects: None.
List<MeetingGroup> groupMeetingsByPeriod(
    List<MeetingSummary> newestFirst, DateTime now,
    {required int firstDayOfWeekIndex}) {
  final List<MeetingGroup> groups = <MeetingGroup>[];
  MeetingPeriod? current;
  for (final MeetingSummary meeting in newestFirst) {
    final MeetingPeriod period = meetingPeriodOf(meeting.createdAt, now,
        firstDayOfWeekIndex: firstDayOfWeekIndex);
    if (period != current) {
      current = period;
      groups.add((label: _labelOf(period, now), meetings: <MeetingSummary>[]));
    }
    groups.last.meetings.add(meeting);
  }
  return groups;
}

String _labelOf(MeetingPeriod period, DateTime now) => switch (period) {
      TodayPeriod() => l10n.today,
      YesterdayPeriod() => l10n.yesterday,
      ThisWeekPeriod() => l10n.earlierThisWeek,
      MonthPeriod(:final int year, :final int month) =>
        year == now.toLocal().year
            ? DateFormat.MMMM(dateLocale()).format(DateTime(year, month))
            : DateFormat.yMMMM(dateLocale()).format(DateTime(year, month)),
    };
