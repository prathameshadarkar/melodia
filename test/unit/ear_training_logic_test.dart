import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/pitch.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/features/ear_training/ear_trainer.dart';

/// How many questions were answered, and answered right, in [mode]: read as
/// the screen reads it, from the sitting that ends the visit.
({int answered, int correct}) counts(EarTrainer trainer, EarMode mode) {
  final sittings = trainer.finish().where((s) => s.mode == mode);
  if (sittings.isEmpty) return (answered: 0, correct: 0);
  return (answered: sittings.single.answered, correct: sittings.single.correct);
}

/// Any answer on offer other than the right one.
int wrongAnswer(EarTrainer trainer, EarMode mode) =>
    trainer.choices(mode).firstWhere((c) => c != trainer.question(mode)!.answer);

void main() {
  group('what each level is asked', () {
    test('beginner intervals: major 2nd, major 3rd, perfect 4th, perfect 5th, octave', () {
      expect(intervalsFor(SkillLevel.beginner).map((i) => kIntervalNames[i]), [
        'Major 2nd',
        'Major 3rd',
        'Perfect 4th',
        'Perfect 5th',
        'Octave',
      ]);
    });

    test('intermediate adds minor 2nd, minor 3rd, minor 6th and major 6th', () {
      final added = intervalsFor(
        SkillLevel.intermediate,
      ).toSet().difference(intervalsFor(SkillLevel.beginner).toSet());
      expect(added.map((i) => kIntervalNames[i]).toSet(), {
        'Minor 2nd',
        'Minor 3rd',
        'Minor 6th',
        'Major 6th',
      });
    });

    test('advanced offers all twelve, and never a unison', () {
      expect(intervalsFor(SkillLevel.advanced), [for (var i = 1; i <= 12; i++) i]);
    });

    test('beginner notes are the white keys from C4 to C5', () {
      final pitches = notePitchesFor(SkillLevel.beginner);
      expect(pitches.map(pitchName), ['C4', 'D4', 'E4', 'F4', 'G4', 'A4', 'B4', 'C5']);
    });

    test('intermediate notes are every key from C4 to C5', () {
      expect(notePitchesFor(SkillLevel.intermediate), [for (var p = 60; p <= 72; p++) p]);
    });

    test('advanced notes run from C3 to C5', () {
      final pitches = notePitchesFor(SkillLevel.advanced);
      expect(pitchName(pitches.first), 'C3');
      expect(pitchName(pitches.last), 'C5');
      expect(pitches.length, 25);
    });
  });

  group('questions', () {
    for (final level in SkillLevel.values) {
      for (final mode in EarMode.values) {
        test('${level.name} ${mode.name}: answer is always a choice, never repeated', () {
          for (var seed = 0; seed < 20; seed++) {
            final trainer = EarTrainer(level: level, random: math.Random(seed));
            final choices = trainer.choices(mode);
            int? previous;
            for (var i = 0; i < 150; i++) {
              final question = trainer.next(mode);
              expect(question.mode, mode);
              expect(choices, contains(question.answer));
              expect(question.answer, isNot(previous), reason: 'seed $seed, question $i');
              expect(question.first, inInclusiveRange(kLowestPitch, kHighestPitch));
              expect(question.second, inInclusiveRange(kLowestPitch, kHighestPitch));
              previous = question.answer;
            }
          }
        });
      }
    }

    test('every choice does come up', () {
      final trainer = EarTrainer(level: SkillLevel.intermediate, random: math.Random(3));
      final seen = <int>{};
      for (var i = 0; i < 400; i++) {
        seen.add(trainer.next(EarMode.intervals).answer);
      }
      expect(seen, trainer.choices(EarMode.intervals).toSet());
    });

    test('the same seed asks the same questions', () {
      List<int> run() {
        final trainer = EarTrainer(level: SkillLevel.advanced, random: math.Random(11));
        return [for (var i = 0; i < 12; i++) trainer.next(EarMode.intervals).second];
      }

      expect(run(), run());
    });

    test('an interval question plays its two notes in the chosen order', () {
      const question = EarQuestion.interval(low: 60, semitones: 7);
      expect(question.answer, 7);

      final up = question.notes(IntervalPlayback.ascending);
      expect(up.map((n) => n.pitch), [60, 67]);
      expect(up[1].start, greaterThan(up[0].start));

      final down = question.notes(IntervalPlayback.descending);
      expect(down.map((n) => n.pitch), [67, 60]);
      expect(down[1].start, greaterThan(down[0].start));

      final together = question.notes(IntervalPlayback.together);
      expect(together.map((n) => n.pitch).toSet(), {60, 67});
      expect(together.every((n) => n.start == 0), isTrue);
    });

    test('a note question plays middle C, then the note to find', () {
      const question = EarQuestion.note(67);
      expect(question.answer, 67);
      final notes = question.notes();
      expect(notes.map((n) => n.pitch), [kReferencePitch, 67]);
      expect(notes[1].start, greaterThanOrEqualTo(notes[0].end));
    });
  });

  group('answers and streaks', () {
    late EarTrainer trainer;

    setUp(() {
      trainer = EarTrainer(level: SkillLevel.beginner, random: math.Random(1))
        ..enter(EarMode.intervals);
    });

    test('right answers build the streak', () {
      for (var i = 1; i <= 3; i++) {
        final question = trainer.next(EarMode.intervals);
        final result = trainer.answer(EarMode.intervals, question.answer)!;
        expect(result.correct, isTrue);
        expect(trainer.streak(EarMode.intervals), i);
      }
      expect(trainer.best(EarMode.intervals), 3);
      expect(counts(trainer, EarMode.intervals), (answered: 3, correct: 3));
    });

    test('a miss resets the streak but not the best', () {
      for (var i = 0; i < 2; i++) {
        trainer.answer(EarMode.intervals, trainer.next(EarMode.intervals).answer);
      }
      trainer.next(EarMode.intervals);
      final miss = trainer.answer(EarMode.intervals, wrongAnswer(trainer, EarMode.intervals))!;
      expect(miss.correct, isFalse);
      expect(miss.newBest, isFalse);
      expect(trainer.streak(EarMode.intervals), 0);
      expect(trainer.best(EarMode.intervals), 2);
      expect(counts(trainer, EarMode.intervals), (answered: 3, correct: 2));
    });

    test('only the first answer to a question counts', () {
      trainer.enter(EarMode.notes);
      final question = trainer.next(EarMode.notes);
      expect(trainer.answer(EarMode.notes, wrongAnswer(trainer, EarMode.notes)), isNotNull);
      expect(trainer.answer(EarMode.notes, question.answer), isNull);
      expect(trainer.streak(EarMode.notes), 0);
      expect(trainer.result(EarMode.notes)!.correct, isFalse);
      expect(counts(trainer, EarMode.notes), (answered: 1, correct: 0));
    });

    test('there is nothing to answer before the first question', () {
      expect(trainer.question(EarMode.intervals), isNull);
      expect(trainer.answer(EarMode.intervals, 7), isNull);
      expect(counts(trainer, EarMode.intervals), (answered: 0, correct: 0));
    });

    test('a new question clears the last result', () {
      trainer.answer(EarMode.intervals, trainer.next(EarMode.intervals).answer);
      expect(trainer.result(EarMode.intervals), isNotNull);
      trainer.next(EarMode.intervals);
      expect(trainer.result(EarMode.intervals), isNull);
    });

    test('each mode keeps its own streak and question', () {
      trainer.answer(EarMode.intervals, trainer.next(EarMode.intervals).answer);
      trainer.next(EarMode.notes);
      trainer.answer(EarMode.notes, wrongAnswer(trainer, EarMode.notes));
      expect(trainer.streak(EarMode.intervals), 1);
      expect(trainer.streak(EarMode.notes), 0);
      expect(trainer.question(EarMode.intervals)!.mode, EarMode.intervals);
      expect(trainer.question(EarMode.notes)!.mode, EarMode.notes);
    });

    test('a best carried in from settings is only beaten by a longer streak', () {
      final seasoned = EarTrainer(
        level: SkillLevel.beginner,
        random: math.Random(2),
        bestIntervalStreak: 2,
        bestNoteStreak: 5,
      );
      expect(seasoned.best(EarMode.intervals), 2);
      expect(seasoned.best(EarMode.notes), 5);
      final flags = [
        for (var i = 0; i < 3; i++)
          seasoned.answer(EarMode.intervals, seasoned.next(EarMode.intervals).answer)!.newBest,
      ];
      expect(flags, [false, false, true]);
      expect(seasoned.best(EarMode.intervals), 3);
      expect(seasoned.best(EarMode.notes), 5);
    });
  });

  group('sittings', () {
    var now = DateTime(2026, 3, 1, 18);
    late EarTrainer trainer;

    void wait(int seconds) => now = now.add(Duration(seconds: seconds));

    void answerRight(EarMode mode) => trainer.answer(mode, trainer.next(mode).answer);

    void answerWrong(EarMode mode) {
      trainer.next(mode);
      trainer.answer(mode, wrongAnswer(trainer, mode));
    }

    setUp(() {
      now = DateTime(2026, 3, 1, 18);
      trainer = EarTrainer(level: SkillLevel.beginner, random: math.Random(5), now: () => now);
    });

    test('a visit with no answers logs nothing', () {
      trainer.enter(EarMode.intervals);
      trainer.next(EarMode.intervals);
      wait(90);
      expect(trainer.finish(), isEmpty);
    });

    test('one mode: time on screen, answers and accuracy', () {
      final start = now;
      trainer.enter(EarMode.intervals);
      answerRight(EarMode.intervals);
      wait(20);
      answerWrong(EarMode.intervals);
      wait(20);
      answerRight(EarMode.intervals);
      wait(5);

      final sitting = trainer.finish().single;
      expect(sitting.mode, EarMode.intervals);
      expect(sitting.startedAt, start);
      expect(sitting.duration, const Duration(seconds: 45));
      expect(sitting.answered, 3);
      expect(sitting.correct, 2);
      expect(sitting.accuracy, closeTo(2 / 3, 1e-9));
    });

    test('both modes: each gets its own sitting and its own time', () {
      final start = now;
      trainer.enter(EarMode.intervals);
      answerRight(EarMode.intervals);
      wait(30);
      trainer.enter(EarMode.notes);
      answerWrong(EarMode.notes);
      wait(40);
      trainer.enter(EarMode.intervals);
      answerRight(EarMode.intervals);
      wait(10);

      final sittings = {for (final s in trainer.finish()) s.mode: s};
      expect(sittings.keys, unorderedEquals(EarMode.values));

      final intervals = sittings[EarMode.intervals]!;
      expect(intervals.startedAt, start);
      expect(intervals.duration, const Duration(seconds: 40));
      expect(intervals.answered, 2);
      expect(intervals.accuracy, 1);

      final notes = sittings[EarMode.notes]!;
      expect(notes.startedAt, start.add(const Duration(seconds: 30)));
      expect(notes.duration, const Duration(seconds: 40));
      expect(notes.answered, 1);
      expect(notes.accuracy, 0);
    });

    test('a mode that was only looked at is left out', () {
      trainer.enter(EarMode.intervals);
      answerRight(EarMode.intervals);
      wait(12);
      trainer.enter(EarMode.notes);
      wait(12);
      expect(trainer.finish().map((s) => s.mode), [EarMode.intervals]);
    });

    test('finishing clears the counts but keeps the streak', () {
      trainer.enter(EarMode.intervals);
      answerRight(EarMode.intervals);
      wait(10);
      expect(trainer.finish(), hasLength(1));
      expect(trainer.finish(), isEmpty);
      expect(trainer.streak(EarMode.intervals), 1);
    });
  });
}
