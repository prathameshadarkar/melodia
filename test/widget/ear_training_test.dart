import 'dart:math' as math;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/audio/transport.dart';
import 'package:melodia/core/music/pitch.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/features/ear_training/ear_trainer.dart';
import 'package:melodia/features/ear_training/ear_training_screen.dart';

import '../helpers/test_app.dart';

const _seed = 7;

/// The screen with a seeded question generator, so the test can run a twin
/// [EarTrainer] with the same seed and know every answer.
Widget app(
  TestHarness harness, {
  Widget home = const EarTrainingScreen(),
  DateTime Function()? now,
  AppThemeMode theme = AppThemeMode.dark,
}) => ProviderScope(
  overrides: [
    ...harness.overrides,
    earRandomProvider.overrideWithValue(math.Random(_seed)),
    if (now != null) earClockProvider.overrideWithValue(now),
  ],
  child: MaterialApp(theme: buildTheme(theme), home: home),
);

EarTrainer twin(SkillLevel level) => EarTrainer(level: level, random: math.Random(_seed));

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(EarTrainingScreen)));

Transport transportOf(WidgetTester tester) => containerOf(tester).read(transportProvider);

/// The figure with [key] showing [n]. The figures sit at the top of the page
/// and may have scrolled out of view, so off-screen matches count.
Finder _figureIs(String key, int n) => find.descendant(
  of: find.byKey(ValueKey(key), skipOffstage: false),
  matching: find.text('$n', skipOffstage: false),
  skipOffstage: false,
);

Finder streakIs(int n) => _figureIs('ear-streak', n);

Finder bestIs(int n) => _figureIs('ear-best', n);

List<String> scheduled(TestHarness harness) =>
    harness.engine.log.where((l) => l.startsWith('note ')).toList();

/// Scrolls the page from the top until [finder] is on screen. The page
/// builds lazily, so things further down don't exist until then.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable).first;
  tester.state<ScrollableState>(page).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(finder, 80, scrollable: page);
  await tester.ensureVisible(finder);
  await tester.pump();
}

/// Scrolls [finder] into view and taps it.
Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
  await reveal(tester, finder);
  await tester.tap(finder);
  await tester.pump();
}

/// Presses and releases the key for [pitch] on the on-screen keyboard.
Future<void> pressKey(WidgetTester tester, int pitch) async {
  final keyboard = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
  final rect = tester.getRect(find.byType(PianoKeyboard));
  final whites = KeyboardLayout(
    lowPitch: keyboard.lowPitch,
    highPitch: keyboard.highPitch,
    whiteWidth: 1,
    height: 1,
  ).whiteCount;
  final layout = KeyboardLayout(
    lowPitch: keyboard.lowPitch,
    highPitch: keyboard.highPitch,
    whiteWidth: keyboard.keyWidth ?? rect.width / whites,
    height: rect.height,
  );
  final key = layout.keyRect(pitch);
  // Low on a white key, clear of the black keys; mid-way down a black one.
  final at = isBlackKey(pitch) ? key.center : Offset(key.center.dx, key.height * 0.85);
  // A keyboard too wide for the screen is scrolled; the key must be in view.
  final scrolled = keyboard.keyWidth == null ? 0.0 : keyboard.scrollController!.offset;
  expect(at.dx - scrolled, inInclusiveRange(0, rect.width), reason: 'key $pitch is on screen');
  final finger = await tester.startGesture(rect.topLeft + at - Offset(scrolled, 0));
  await tester.pump();
  await finger.up();
  await tester.pump();
}

void main() {
  // Every test opens its own in-memory database; that is intended.
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('intervals: hear it, answer, see the result and the streak', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final mirror = twin(SkillLevel.beginner);
    var question = mirror.next(EarMode.intervals);

    await tester.pumpWidget(app(harness));
    await tester.pump();

    // Beginners are offered five intervals.
    for (final name in ['Major 2nd', 'Major 3rd', 'Perfect 4th', 'Perfect 5th', 'Octave']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('Minor 2nd'), findsNothing);
    expect(streakIs(0), findsOneWidget);

    // A question can't be answered before it has been heard.
    await scrollAndTap(tester, find.text(kIntervalNames[question.answer]));
    expect(find.text('Correct'), findsNothing);
    expect(streakIs(0), findsOneWidget);

    await scrollAndTap(tester, find.text('Play'));
    expect(transportOf(tester).isPlayingId('ear'), isTrue);
    expect(scheduled(harness).single, startsWith('note ${question.first} '));
    expect(
      transportOf(tester).notes.map((n) => n.pitch),
      [question.first, question.second],
      reason: 'ascending: the low note, then the high one',
    );
    expect(find.text('Stop'), findsOneWidget);

    await scrollAndTap(tester, find.text(kIntervalNames[question.answer]));
    expect(find.text('Correct'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
    expect(
      find.textContaining(
        'It was a${question.answer == 12 ? 'n' : ''} '
        '${kIntervalNames[question.answer].toLowerCase()}.',
      ),
      findsOneWidget,
    );
    expect(streakIs(1), findsOneWidget);
    expect(bestIs(1), findsOneWidget);
    expect(containerOf(tester).read(settingsProvider).bestIntervalStreak, 1);
    expect(containerOf(tester).read(settingsProvider).bestNoteStreak, 0);

    // Next brings a different interval and plays it.
    final heardBefore = scheduled(harness).length;
    await tester.tap(find.text('Next'));
    await tester.pump();
    final previous = question;
    question = mirror.next(EarMode.intervals);
    expect(question.answer, isNot(previous.answer));
    expect(find.text('Correct'), findsNothing);
    expect(scheduled(harness).length, greaterThan(heardBefore));
    expect(scheduled(harness).last, startsWith('note ${question.first} '));

    // A wrong answer names the right one and ends the streak.
    final wrong = mirror.choices(EarMode.intervals).firstWhere((c) => c != question.answer);
    await scrollAndTap(tester, find.text(kIntervalNames[wrong]));
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.byIcon(Icons.cancel_rounded), findsWidgets);
    expect(
      find.textContaining(
        'You chose a${wrong == 12 ? 'n' : ''} '
        '${kIntervalNames[wrong].toLowerCase()}.',
      ),
      findsOneWidget,
    );
    expect(streakIs(0), findsOneWidget);
    expect(bestIs(1), findsOneWidget, reason: 'the best streak stays');
    expect(containerOf(tester).read(settingsProvider).bestIntervalStreak, 1);

    transportOf(tester).stop();
    await disposeTree(tester, harness);
  });

  testWidgets('intervals can be played descending or together', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final question = twin(SkillLevel.beginner).next(EarMode.intervals);
    await tester.pumpWidget(app(harness));
    await tester.pump();

    await scrollAndTap(tester, find.text('Descending'));
    expect(transportOf(tester).isPlaying, isFalse, reason: 'nothing plays until asked');
    await scrollAndTap(tester, find.text('Play'));
    expect(transportOf(tester).notes.map((n) => n.pitch), [question.second, question.first]);
    expect(scheduled(harness).last, startsWith('note ${question.second} '));

    // Changing it for a question already heard plays it again the new way.
    await scrollAndTap(tester, find.text('Together'));
    final notes = transportOf(tester).notes;
    expect(notes.map((n) => n.pitch).toSet(), {question.first, question.second});
    expect(notes.every((n) => n.start == 0), isTrue);

    transportOf(tester).stop();
    await tester.pump();
    expect(harness.engine.log.last, 'stopAll');
    expect(find.text('Play again'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('notes: answer on the keyboard, first key only', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final mirror = twin(SkillLevel.beginner)..next(EarMode.intervals);

    await tester.pumpWidget(app(harness));
    await tester.pump();
    expect(find.byType(PianoKeyboard), findsNothing);

    await tester.tap(find.text('Notes'));
    await tester.pump();
    await tester.pump();
    final question = mirror.next(EarMode.notes);
    final keyboard = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
    expect(pitchName(keyboard.lowPitch), 'C4');
    expect(pitchName(keyboard.highPitch), 'C5');
    expect(find.byType(PianoRangeBar), findsNothing, reason: 'one octave fits a phone');

    final wrong = mirror.choices(EarMode.notes).firstWhere((p) => p != question.answer);

    // Keys pressed before listening only make a sound.
    await pressKey(tester, wrong);
    expect(harness.engine.log, ['on $wrong', 'off $wrong']);
    expect(find.text('Not quite'), findsNothing);

    await scrollAndTap(tester, find.text('Play'));
    expect(scheduled(harness).single, startsWith('note 60 '), reason: 'the reference C4 first');
    expect(transportOf(tester).notes.map((n) => n.pitch), [60, question.answer]);

    await pressKey(tester, question.answer);
    expect(find.text('Correct'), findsOneWidget);
    expect(find.text('It was ${pitchName(question.answer)}.'), findsOneWidget);
    expect(streakIs(1), findsOneWidget);
    expect(containerOf(tester).read(settingsProvider).bestNoteStreak, 1);
    expect(containerOf(tester).read(settingsProvider).bestIntervalStreak, 0);
    expect(keyboard.highlights!.value, {question.answer}, reason: 'the right key is lit');

    // Playing on after answering changes nothing.
    await pressKey(tester, wrong);
    expect(find.text('Correct'), findsOneWidget);
    expect(streakIs(1), findsOneWidget);

    // Each mode keeps its own streak.
    await tester.tap(find.text('Intervals'));
    await tester.pump();
    expect(streakIs(0), findsOneWidget);
    expect(find.byType(PianoKeyboard), findsNothing);
    await tester.tap(find.text('Notes'));
    await tester.pump();
    expect(streakIs(1), findsOneWidget);
    expect(find.text('Correct'), findsOneWidget, reason: 'the answered question is still there');

    transportOf(tester).stop();
    await disposeTree(tester, harness);
  });

  testWidgets('advanced: all twelve intervals, and a two-octave keyboard that scrolls', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, skillLevel: SkillLevel.advanced),
    );
    await tester.pumpWidget(app(harness));
    await tester.pump();

    for (var semitones = 1; semitones <= 12; semitones++) {
      await reveal(tester, find.text(kIntervalNames[semitones]));
    }
    expect(find.text('Unison'), findsNothing);
    await reveal(tester, find.text('Notes'));

    await tester.tap(find.text('Notes'));
    await tester.pump();
    await tester.pump();
    final keyboard = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
    expect(pitchName(keyboard.lowPitch), 'C3');
    expect(pitchName(keyboard.highPitch), 'C5');
    expect(find.byType(PianoRangeBar), findsOneWidget);
    expect(tester.takeException(), isNull);
    await disposeTree(tester, harness);
  });

  testWidgets('leaving logs the sitting for stats and stops playback', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    var now = DateTime(2026, 5, 4, 19, 30);
    final started = now;
    final mirror = twin(SkillLevel.beginner);
    var question = mirror.next(EarMode.intervals);

    await tester.pumpWidget(
      app(
        harness,
        now: () => now,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => const EarTrainingScreen())),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // One right answer, then one wrong, over forty seconds.
    await scrollAndTap(tester, find.text('Play'));
    await scrollAndTap(tester, find.text(kIntervalNames[question.answer]));
    now = now.add(const Duration(seconds: 25));
    await tester.tap(find.text('Next'));
    await tester.pump();
    question = mirror.next(EarMode.intervals);
    final wrong = mirror.choices(EarMode.intervals).firstWhere((c) => c != question.answer);
    await scrollAndTap(tester, find.text(kIntervalNames[wrong]));
    now = now.add(const Duration(seconds: 15));

    final transport = transportOf(tester);
    expect(transport.isPlayingId('ear'), isTrue);
    await tester.pageBack();
    await tester.pump();
    expect(transport.isPlaying, isFalse, reason: 'the question stops with the screen');
    await tester.pumpAndSettle();
    expect(find.byType(EarTrainingScreen), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

    final rows = (await tester.runAsync(
      () => harness.db.select(harness.db.practiceSessions).get(),
    ))!;
    final row = rows.single;
    expect(row.kind, 'ear');
    expect(row.label, 'Intervals');
    expect(row.startedAt, started);
    expect(row.durationSeconds, 40);
    expect(row.notesPlayed, 2);
    expect(row.accuracy, 0.5);
    await disposeTree(tester, harness);
  });

  testWidgets('a visit without an answer logs nothing', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    var now = DateTime(2026, 5, 4, 19, 30);
    await tester.pumpWidget(app(harness, now: () => now));
    await tester.pump();
    await scrollAndTap(tester, find.text('Play'));
    now = now.add(const Duration(minutes: 2));
    transportOf(tester).stop();

    await tester.pumpWidget(app(harness, now: () => now, home: const SizedBox()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    final rows = (await tester.runAsync(
      () => harness.db.select(harness.db.practiceSessions).get(),
    ))!;
    expect(rows, isEmpty);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side, a tablet, and the light theme', (tester) async {
    for (final size in const [Size(760, 360), Size(1280, 800), Size(360, 760)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness(
        settings: const AppSettings(onboarded: true, skillLevel: SkillLevel.advanced),
      );
      final mirror = twin(SkillLevel.advanced);
      final interval = mirror.next(EarMode.intervals);

      await tester.pumpWidget(app(harness, theme: AppThemeMode.light));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'intervals at $size');
      await scrollAndTap(tester, find.text('Play'));
      await scrollAndTap(tester, find.text(kIntervalNames[interval.answer]));
      expect(find.text('Next').hitTestable(), findsOneWidget, reason: 'Next is docked at $size');
      expect(tester.takeException(), isNull, reason: 'interval feedback at $size');

      await scrollAndTap(tester, find.text('Notes'));
      await tester.pump();
      final note = mirror.next(EarMode.notes);
      expect(tester.takeException(), isNull, reason: 'notes at $size');
      await scrollAndTap(tester, find.text('Play'));
      final wrong = note.answer == 60 ? 62 : 60;
      await pressKey(tester, wrong);
      await tester.pump();
      expect(find.text('Next').hitTestable(), findsOneWidget, reason: 'Next is docked at $size');
      expect(find.text('Not quite'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'note feedback at $size');

      transportOf(tester).stop();
      await disposeTree(tester, harness);
    }
  });
}
