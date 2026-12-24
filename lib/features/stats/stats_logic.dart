import 'dart:math' as math;

import '../../core/db/database.dart';

/// Minutes practised on one calendar day.
class DayMinutes {
  const DayMinutes(this.day, this.minutes);

  /// Local midnight of the day.
  final DateTime day;
  final int minutes;

  @override
  bool operator ==(Object other) =>
      other is DayMinutes && other.day == day && other.minutes == minutes;

  @override
  int get hashCode => Object.hash(day, minutes);

  @override
  String toString() => 'DayMinutes($day, $minutes)';
}

/// Everything the stats screen shows above the session list.
class StatsSummary {
  const StatsSummary({
    required this.weekMinutes,
    required this.totalMinutes,
    required this.notesPlayed,
    required this.sessionCount,
    required this.averageAccuracy,
    required this.currentStreak,
    required this.bestStreak,
    required this.week,
    required this.practisedDays,
  });

  /// Minutes in the last seven days ending today: the sum of [week].
  final int weekMinutes;
  final int totalMinutes;
  final int notesPlayed;
  final int sessionCount;

  /// 0..1 over the sessions that were scored; null when none were.
  final double? averageAccuracy;

  /// Days in a row with a session, counted back from today (or from
  /// yesterday when nothing has been logged today yet).
  final int currentStreak;

  /// The longest run of days in a row there has ever been.
  final int bestStreak;

  /// The last seven days, oldest first, ending today.
  final List<DayMinutes> week;

  /// Local midnight of every day that has at least one session.
  final Set<DateTime> practisedDays;
}

/// Local midnight of the day [time] falls on.
DateTime dayOf(DateTime time) {
  final local = time.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// The day [days] after [day] (before it, when negative). Steps through the
/// calendar rather than adding 24 hours, so daylight saving changes can't
/// skip or repeat a day.
DateTime addDays(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);

/// Whole minutes for a number of seconds. Anything above zero counts as at
/// least one minute, so a short session never shows as "0 min".
int minutesFromSeconds(int seconds) => seconds <= 0 ? 0 : math.max(1, (seconds / 60).round());

/// Days that have at least one session.
Set<DateTime> practisedDays(List<PracticeSessionRow> sessions) => {
  for (final s in sessions) dayOf(s.startedAt),
};

/// Minutes per day, for every day that has a session.
Map<DateTime, int> minutesByDay(List<PracticeSessionRow> sessions) {
  final seconds = <DateTime, int>{};
  for (final s in sessions) {
    seconds.update(
      dayOf(s.startedAt),
      (v) => v + s.durationSeconds,
      ifAbsent: () => s.durationSeconds,
    );
  }
  return seconds.map((day, total) => MapEntry(day, minutesFromSeconds(total)));
}

/// Minutes for each of the last seven days, oldest first, ending on the day
/// of [now].
List<DayMinutes> lastSevenDays(List<PracticeSessionRow> sessions, DateTime now) {
  final byDay = minutesByDay(sessions);
  final today = dayOf(now);
  return [
    for (var back = 6; back >= 0; back--)
      DayMinutes(addDays(today, -back), byDay[addDays(today, -back)] ?? 0),
  ];
}

/// Days in a row with a session, counted back from the day of [now]. A day
/// that has no session yet doesn't break the streak until it is over, so the
/// count starts from yesterday when today is still empty.
int currentStreak(List<PracticeSessionRow> sessions, DateTime now) {
  final days = practisedDays(sessions);
  var day = dayOf(now);
  if (!days.contains(day)) day = addDays(day, -1);
  var streak = 0;
  while (days.contains(day)) {
    streak++;
    day = addDays(day, -1);
  }
  return streak;
}

/// The longest run of consecutive days with a session.
int bestStreak(List<PracticeSessionRow> sessions) {
  final days = practisedDays(sessions);
  var best = 0;
  for (final day in days) {
    // Only count from the first day of each run.
    if (days.contains(addDays(day, -1))) continue;
    var length = 1;
    while (days.contains(addDays(day, length))) {
      length++;
    }
    best = math.max(best, length);
  }
  return best;
}

/// Mean accuracy (0..1) of the sessions that have one, or null.
double? averageAccuracy(List<PracticeSessionRow> sessions) {
  var sum = 0.0, count = 0;
  for (final s in sessions) {
    final accuracy = s.accuracy;
    if (accuracy == null) continue;
    sum += accuracy;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// All the numbers for the stats screen. [now] decides what "today" and
/// "this week" mean.
StatsSummary summarizeSessions(List<PracticeSessionRow> sessions, DateTime now) {
  final week = lastSevenDays(sessions, now);
  final byDay = minutesByDay(sessions);
  return StatsSummary(
    weekMinutes: week.fold(0, (sum, d) => sum + d.minutes),
    // Summed per day, like the chart, so "all time" can never come out
    // smaller than "this week" through rounding.
    totalMinutes: byDay.values.fold(0, (sum, m) => sum + m),
    notesPlayed: sessions.fold(0, (sum, s) => sum + s.notesPlayed),
    sessionCount: sessions.length,
    averageAccuracy: averageAccuracy(sessions),
    currentStreak: currentStreak(sessions, now),
    bestStreak: bestStreak(sessions),
    week: week,
    practisedDays: byDay.keys.toSet(),
  );
}

/// The cells of a month calendar, row by row: null for the blanks before the
/// 1st and after the last day, so the length is always a multiple of seven.
///
/// [firstDayOfWeek] is the weekday the rows start on, as an index where
/// 0 is Sunday and 1 is Monday (`MaterialLocalizations.firstDayOfWeekIndex`).
List<DateTime?> monthCells(DateTime month, {required int firstDayOfWeek}) {
  final first = DateTime(month.year, month.month);
  final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
  // DateTime.weekday is 1 (Monday) .. 7 (Sunday); % 7 puts Sunday at 0.
  final leading = (first.weekday % 7 - firstDayOfWeek) % 7;
  final cells = <DateTime?>[
    for (var i = 0; i < leading; i++) null,
    for (var d = 1; d <= daysInMonth; d++) DateTime(month.year, month.month, d),
  ];
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return cells;
}

/// The first day of the month [months] after the month of [month].
DateTime addMonths(DateTime month, int months) => DateTime(month.year, month.month + months);

/// True when [a] and [b] fall in the same calendar month.
bool sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;
