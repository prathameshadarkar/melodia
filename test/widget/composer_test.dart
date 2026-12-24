import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/features/composer/composer_screen.dart';
import 'package:melodia/features/piano_roll/piano_roll_screen.dart';

import '../helpers/test_app.dart';

void main() {
  const quiet = AppSettings(onboarded: true, countIn: false, recordMetronome: false);

  List<RouteBase> routes() => [
    GoRoute(
      path: '/composer/:id',
      builder: (context, state) => ComposerScreen(compositionId: state.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'roll',
          builder: (context, state) => PianoRollScreen(compositionId: state.pathParameters['id']!),
        ),
      ],
    ),
    stubRoute('/metronome'),
    stubRoute('/theory'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('record a held note, undo, redo, and it is saved', (tester) async {
    usePhoneScreen(tester);
    final clock = TestClock();
    final harness = TestHarness(settings: quiet, clock: clock);
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Take one', bpm: 120);
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composer/${c.id}', routes: routes()),
    );
    await settle(tester);
    expect(find.text('Take one'), findsOneWidget);

    await tester.tap(find.byTooltip('Record'));
    await tester.pump();
    // Past the sequencer's short lead-in, to beat 1.
    await elapse(tester, clock, const Duration(milliseconds: 560));

    final keys = tester.getRect(find.byType(PianoKeyboard));
    final finger = await tester.startGesture(keys.bottomLeft + const Offset(30, -20));
    await elapse(tester, clock, const Duration(milliseconds: 750));
    await finger.up();
    await elapse(tester, clock, const Duration(milliseconds: 200));

    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pump();
    expect(find.text('Recorded 1 note'), findsOneWidget);

    // Autosave runs shortly after the edit.
    await tester.pump(const Duration(milliseconds: 500));
    var saved = (await repo.get(c.id))!;
    expect(saved.notes.length, 1);
    // Held for 750 ms at 120 bpm: a beat and a half, not the old fixed 0.5.
    expect(saved.notes.single.duration, closeTo(1.5, 0.1));
    expect(saved.notes.single.start, closeTo(1.0, 0.1));

    await tester.tap(find.bySemanticsLabel('Undo'));
    await tester.pump(const Duration(milliseconds: 500));
    saved = (await repo.get(c.id))!;
    expect(saved.notes, isEmpty);

    await tester.tap(find.bySemanticsLabel('Redo'));
    await tester.pump(const Duration(milliseconds: 500));
    saved = (await repo.get(c.id))!;
    expect(saved.notes.length, 1);

    // Let the snackbar go before tearing down.
    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('play stays in the playing state until the piece ends', (tester) async {
    usePhoneScreen(tester);
    final clock = TestClock();
    final harness = TestHarness(settings: quiet, clock: clock);
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(
      title: 'Scale',
      bpm: 120,
      notes: [for (var i = 0; i < 4; i++) Note(pitch: 60 + i, start: i * 1.0, duration: 1)],
    );
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composer/${c.id}', routes: routes()),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    // The old app's button flipped straight back to Play here.
    await elapse(tester, clock, const Duration(milliseconds: 900));
    expect(find.byTooltip('Stop'), findsOneWidget);
    expect(find.byTooltip('Play'), findsNothing);

    // Four beats at 120 bpm is two seconds.
    await elapse(tester, clock, const Duration(milliseconds: 1400));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);

    final scheduled = harness.engine.log.where((l) => l.startsWith('note ')).toList();
    expect(scheduled.length, 4, reason: 'each note scheduled exactly once');
    await disposeTree(tester, harness);
  });

  testWidgets('piano roll: tap adds a note, transpose and undo work', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: quiet, clock: TestClock());
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(
      title: 'Edit me',
      notes: const [Note(pitch: 60, start: 0, duration: 1)],
    );
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composer/${c.id}/roll', routes: routes()),
    );
    await settle(tester);
    expect(find.text('Edit notes'), findsOneWidget);

    // Tap an empty cell well to the right of the first note.
    final canvas = tester.getRect(find.byKey(const Key('piano-roll-canvas')));
    await tester.tapAt(canvas.topLeft + const Offset(260, 120));
    // A tap is only a tap once the double-tap window has passed.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 500));
    var saved = (await repo.get(c.id))!;
    expect(saved.notes.length, 2);

    // The toolbar scrolls sideways; bring each button into view first.
    Future<void> press(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
    }

    await press(find.bySemanticsLabel('All'));
    await tester.pump();
    expect(find.text('2 selected of 2'), findsOneWidget);

    final before = saved.notes.map((n) => n.pitch).toList();
    await press(find.bySemanticsLabel('Up 1'));
    await tester.pump(const Duration(milliseconds: 500));
    saved = (await repo.get(c.id))!;
    expect(saved.notes.map((n) => n.pitch).toList(), [for (final p in before) p + 1]);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(const Duration(milliseconds: 500));
    saved = (await repo.get(c.id))!;
    expect(saved.notes.map((n) => n.pitch).toList(), before);

    // Undo replaced the notes, so nothing is selected any more.
    await press(find.bySemanticsLabel('All'));
    await tester.pump();
    await press(find.bySemanticsLabel('Delete'));
    await tester.pump(const Duration(milliseconds: 500));
    saved = (await repo.get(c.id))!;
    expect(saved.notes, isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await disposeTree(tester, harness);
  });
}
