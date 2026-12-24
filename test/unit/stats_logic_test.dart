import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/features/stats/stats_logic.dart';

var _nextId = 0;

PracticeSessionRow session(
  DateTime at, {
  int seconds = 600,
  int notes = 0,
  double? accuracy,
  String kind = 'practice',
}) => PracticeSessionRow(
  id: 'session-${_nextId++}',
  kind: kind,
  label: '',
  startedAt: at,
  durationSeconds: seconds,
  notesPlayed: notes,
  accuracy: accuracy,
);

void main() {
  // A Thursday afternoon.
  final now = DateTime(2026, 12, 24, 15, 30);

  group('an empty log', () {
    test('gives zeros, no accuracy and seven empty days ending today', () {
      final stats = summarizeSessions(const [], now);
      expect(stats.weekMinutes, 0);
      expect(stats.totalMinutes, 0);
      expect(stats.notesPlayed, 0);
      expect(stats.sessionCount, 0);
      expect(stats.averageAccuracy, isNull);
      expect(stats.currentStreak, 0);
      expect(stats.bestStreak, 0);
      expect(stats.practisedDays, isEmpty);
      expect(stats.week, hasLength(7));
      expect(stats.week.first.day, DateTime(2026, 12, 18));
      expect(stats.week.last.day, DateTime(2026, 12, 24));
      expect(stats.week.every((d) => d.minutes == 0), isTrue);
    });
  });

  group('current streak', () {
    test('counts back from today across consecutive days', () {
      final sessions = [
        session(DateTime(2026, 12, 24, 9)),
        session(DateTime(2026, 12, 23, 21)),
        session(DateTime(2026, 12, 22, 7)),
      ];
      expect(currentStreak(sessions, now), 3);
    });

    test('stops at the first gap', () {
      final sessions = [
        session(DateTime(2026, 12, 24, 9)),
        session(DateTime(2026, 12, 23, 9)),
        // Nothing on the 22nd.
        session(DateTime(2026, 12, 21, 9)),
        session(DateTime(2026, 12, 20, 9)),
      ];
      expect(currentStreak(sessions, now), 2);
    });

    test('counts from yesterday while today is still empty', () {
      final sessions = [session(DateTime(2026, 12, 23, 9)), session(DateTime(2026, 12, 22, 9))];
      expect(currentStreak(sessions, now), 2);
    });

    test('is zero once a whole day has been missed', () {
      final sessions = [session(DateTime(2026, 12, 22, 9)), session(DateTime(2026, 12, 21, 9))];
      expect(currentStreak(sessions, now), 0);
    });

    test('several sessions on one day count once', () {
      final sessions = [
        session(DateTime(2026, 12, 24, 8)),
        session(DateTime(2026, 12, 24, 12)),
        session(DateTime(2026, 12, 24, 14)),
      ];
      expect(currentStreak(sessions, now), 1);
      expect(bestStreak(sessions), 1);
    });

    test('a session just after midnight belongs to the new day', () {
      final justAfterMidnight = DateTime(2026, 12, 24, 0, 10);
      final sessions = [
        session(DateTime(2026, 12, 24, 0, 5)),
        session(DateTime(2026, 12, 23, 23, 55)),
      ];
      expect(practisedDays(sessions), {DateTime(2026, 12, 24), DateTime(2026, 12, 23)});
      expect(currentStreak(sessions, justAfterMidnight), 2);

      // Only the late-evening one: today is empty so far, yesterday counts.
      expect(currentStreak([sessions[1]], justAfterMidnight), 1);
      // Only the one after midnight: yesterday is not part of the streak.
      expect(currentStreak([sessions[0]], justAfterMidnight), 1);
    });

    test('runs across the end of a month and of a year', () {
      final sessions = [
        session(DateTime(2027, 1, 2, 9)),
        session(DateTime(2027, 1, 1, 9)),
        session(DateTime(2026, 12, 31, 9)),
        session(DateTime(2026, 12, 30, 9)),
      ];
      expect(currentStreak(sessions, DateTime(2027, 1, 2, 20)), 4);
    });

    test('runs across the end of February, leap year or not', () {
      final plain = [
        session(DateTime(2027, 3, 1, 9)),
        session(DateTime(2027, 2, 28, 9)),
        session(DateTime(2027, 2, 27, 9)),
      ];
      expect(currentStreak(plain, DateTime(2027, 3, 1, 20)), 3);

      final leap = [session(DateTime(2028, 3, 1, 9)), session(DateTime(2028, 2, 28, 9))];
      expect(
        currentStreak(leap, DateTime(2028, 3, 1, 20)),
        1,
        reason: '29 February 2028 was missed',
      );
      expect(
        currentStreak([...leap, session(DateTime(2028, 2, 29, 9))], DateTime(2028, 3, 1, 20)),
        3,
      );
    });
  });

  group('best streak', () {
    test('is the longest run, wherever it was', () {
      final sessions = [
        session(DateTime(2026, 12, 24, 9)),
        // An older run of four that crosses a month boundary.
        session(DateTime(2026, 12, 2, 9)),
        session(DateTime(2026, 12, 1, 9)),
        session(DateTime(2026, 11, 30, 9)),
        session(DateTime(2026, 11, 29, 9)),
        // And a run of two.
        session(DateTime(2026, 11, 10, 9)),
        session(DateTime(2026, 11, 9, 9)),
      ];
      expect(bestStreak(sessions), 4);
      expect(currentStreak(sessions, now), 1);
      expect(summarizeSessions(sessions, now).bestStreak, 4);
    });

    test('equals the current streak when that is the longest', () {
      final sessions = [
        for (var back = 0; back < 9; back++) session(addDays(DateTime(2026, 12, 24, 9), -back)),
      ];
      expect(bestStreak(sessions), 9);
      expect(currentStreak(sessions, now), 9);
    });
  });

  group('totals', () {
    test('add up minutes, notes, sessions and scored accuracy', () {
      final sessions = [
        session(DateTime(2026, 12, 24, 9), seconds: 720, notes: 100, accuracy: 0.9),
        session(DateTime(2026, 12, 23, 9), seconds: 300, notes: 40, accuracy: 0.7),
        session(DateTime(2026, 12, 23, 18), seconds: 180, notes: 12),
        // Eight days ago: all time, but not this week.
        session(DateTime(2026, 12, 16, 9), seconds: 600, notes: 8),
      ];
      final stats = summarizeSessions(sessions, now);
      expect(stats.sessionCount, 4);
      expect(stats.notesPlayed, 160);
      expect(stats.averageAccuracy, closeTo(0.8, 1e-9));
      expect(stats.weekMinutes, 12 + 8);
      expect(stats.totalMinutes, 12 + 8 + 10);
      expect(stats.week.last, DayMinutes(DateTime(2026, 12, 24), 12));
      expect(stats.week[5], DayMinutes(DateTime(2026, 12, 23), 8));
      expect(stats.week.take(5).every((d) => d.minutes == 0), isTrue);
    });

    test('the week is the last seven days ending today', () {
      final sessions = [
        session(DateTime(2026, 12, 18, 0, 0, 1), seconds: 60),
        session(DateTime(2026, 12, 17, 23, 59, 59), seconds: 6000),
      ];
      final stats = summarizeSessions(sessions, now);
      expect(stats.week.first, DayMinutes(DateTime(2026, 12, 18), 1));
      expect(stats.weekMinutes, 1);
      expect(stats.totalMinutes, 101);
    });

    test('this week always equals the bars, and never exceeds all time', () {
      // Three days of 90 seconds: each bar rounds to 2 minutes.
      final sessions = [
        for (var back = 0; back < 3; back++)
          session(addDays(DateTime(2026, 12, 24, 9), -back), seconds: 90),
      ];
      final stats = summarizeSessions(sessions, now);
      expect(stats.week.map((d) => d.minutes).where((m) => m > 0), [2, 2, 2]);
      expect(stats.weekMinutes, 6);
      expect(stats.totalMinutes, 6);
    });

    test('a short session still shows as a minute', () {
      expect(minutesFromSeconds(0), 0);
      expect(minutesFromSeconds(5), 1);
      expect(minutesFromSeconds(89), 1);
      expect(minutesFromSeconds(90), 2);
      expect(minutesFromSeconds(3600), 60);
    });

    test('accuracy is null when no session was scored', () {
      expect(averageAccuracy([session(now), session(now)]), isNull);
    });
  });

  group('month grid', () {
    test('December 2026 starts on a Tuesday', () {
      final sundayFirst = monthCells(DateTime(2026, 12, 24), firstDayOfWeek: 0);
      expect(sundayFirst, hasLength(35));
      expect(sundayFirst.take(2), [null, null]);
      expect(sundayFirst[2], DateTime(2026, 12, 1));
      expect(sundayFirst[32], DateTime(2026, 12, 31));
      expect(sundayFirst.skip(33), [null, null]);

      final mondayFirst = monthCells(DateTime(2026, 12), firstDayOfWeek: 1);
      expect(mondayFirst, hasLength(35));
      expect(mondayFirst[0], isNull);
      expect(mondayFirst[1], DateTime(2026, 12, 1));
    });

    test('February 2026 fills exactly four rows from a Sunday', () {
      final sundayFirst = monthCells(DateTime(2026, 2), firstDayOfWeek: 0);
      expect(sundayFirst, hasLength(28));
      expect(sundayFirst.first, DateTime(2026, 2, 1));
      expect(sundayFirst.last, DateTime(2026, 2, 28));

      final mondayFirst = monthCells(DateTime(2026, 2), firstDayOfWeek: 1);
      expect(mondayFirst, hasLength(35));
      expect(mondayFirst.take(6).every((c) => c == null), isTrue);
      expect(mondayFirst[6], DateTime(2026, 2, 1));
    });

    test('a leap February has 29 days', () {
      final cells = monthCells(DateTime(2028, 2), firstDayOfWeek: 1);
      expect(cells.whereType<DateTime>(), hasLength(29));
    });

    test('months step across the year end', () {
      expect(addMonths(DateTime(2026, 12, 24), 1), DateTime(2027, 1));
      expect(addMonths(DateTime(2027, 1, 15), -1), DateTime(2026, 12));
      expect(sameMonth(DateTime(2026, 12, 1), DateTime(2026, 12, 31)), isTrue);
      expect(sameMonth(DateTime(2026, 12, 1), DateTime(2027, 12, 1)), isFalse);
    });
  });
}
