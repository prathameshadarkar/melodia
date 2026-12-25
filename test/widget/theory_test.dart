import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/audio/transport.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/common.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/features/theory/chord_insert.dart';
import 'package:melodia/features/theory/theory_screen.dart';

import '../helpers/test_app.dart';

Transport transportOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TheoryScreen))).read(transportProvider);

/// Lets database work started by the screen finish, then rebuilds.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
}

/// Scrolls the page from the top until [finder] is on screen. The list
/// builds its rows lazily, so rows further down don't exist until then.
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

/// Chooses the key note [name] from the Key menu.
Future<void> pickKey(WidgetTester tester, String name) async {
  await reveal(tester, find.byType(DropdownButtonFormField<int>));
  await tester.tap(find.byType(DropdownButtonFormField<int>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

/// Chooses the scale called [name] from the Scale menu.
Future<void> pickScale(WidgetTester tester, String name) async {
  await reveal(tester, find.byType(DropdownButtonFormField<ScaleType>));
  await tester.tap(find.byType(DropdownButtonFormField<ScaleType>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

/// The Insert button on the row of the chord named [symbol].
Finder insertButtonFor(String symbol, {String label = 'Insert'}) => find.descendant(
  of: find.ancestor(of: find.text(symbol), matching: find.byType(ListRow)),
  matching: find.text(label),
);

Set<int> litKeys(WidgetTester tester) =>
    tester.widget<PianoKeyboard>(find.byType(PianoKeyboard)).highlights!.value;

List<String> scheduled(TestHarness harness) =>
    harness.engine.log.where((l) => l.startsWith('note ')).toList();

Composition draft({List<Note> notes = const [], int beatsPerBar = 4, int beatUnit = 4}) =>
    Composition(
      id: 'c',
      title: 'Draft',
      notes: notes,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  // Every test opens its own in-memory database; that is intended.
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('where an inserted chord goes', () {
    const cMajor = Chord(0, ChordType.major);

    test('an empty composition takes it at the start, one bar long', () {
      final notes = chordNotesFor(draft(), cMajor);
      expect(notes.map((n) => n.pitch), [60, 64, 67]);
      expect(notes.every((n) => n.start == 0 && n.duration == 4), isTrue);
      expect(appendStart(draft()).isNegative, isFalse, reason: 'plain 0.0, never -0.0');
    });

    test('it starts on the next whole beat after the last note', () {
      final composition = draft(notes: const [Note(pitch: 60, start: 0, duration: 2.5)]);
      expect(appendStart(composition), 3);
    });

    test('a composition that ends on a beat continues from that beat', () {
      final composition = draft(notes: const [Note(pitch: 60, start: 2, duration: 2)]);
      expect(appendStart(composition), 4);
      // Stored times are rounded to four decimals; a hair over is still "on".
      final rounded = draft(notes: const [Note(pitch: 60, start: 0, duration: 4.0001)]);
      expect(appendStart(rounded), 4);
    });

    test('a bar is as long as the time signature says', () {
      expect(chordNotesFor(draft(beatsPerBar: 3), cMajor).first.duration, 3);
      expect(chordNotesFor(draft(beatsPerBar: 6, beatUnit: 8), cMajor).first.duration, 3);
    });

    test('keys and chords are named for reading and for speaking', () {
      expect(keyName(0, ScaleType.major), 'C major');
      expect(keyName(9, ScaleType.minor), 'A natural minor');
      expect(keySpoken(1, ScaleType.dorian), 'C sharp dorian');
      expect(chordSpoken(const Chord(6, ChordType.minor7)), 'F sharp minor 7th');
    });
  });

  testWidgets('shows the scale and its chords; tapping a chord plays and lights it', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const TheoryScreen()));
    await tester.pump();

    expect(find.text('C major'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Notes: C, D, E, F, G, A, B'),
      findsOneWidget,
      reason: 'the scale notes, in order',
    );
    final keyboard = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
    expect(keyboard.scaleRoot, 0);
    expect(keyboard.scalePitchClasses, {0, 2, 4, 5, 7, 9, 11});

    for (final (symbol, roman) in [
      ('Dm', 'ii'), ('Em', 'iii'), ('Am', 'vi'), ('Bdim', 'vii°'), //
    ]) {
      await reveal(tester, find.text(symbol));
      expect(find.text(roman), findsOneWidget);
    }
    for (final roman in ['I', 'IV', 'V']) {
      await reveal(tester, find.text(roman));
    }

    await scrollAndTap(tester, find.text('Dm'));
    expect(scheduled(harness).map((l) => l.split(' ')[1]), ['62', '65', '69']);
    expect(litKeys(tester), {62, 65, 69});

    // The keys stay lit for about a second.
    await tester.pump(const Duration(milliseconds: 600));
    expect(litKeys(tester), {62, 65, 69});
    await tester.pump(const Duration(milliseconds: 600));
    expect(litKeys(tester), isEmpty);

    // A second chord replaces the first rather than being cut short by it.
    await scrollAndTap(tester, find.text('Em'));
    await tester.pump(const Duration(milliseconds: 700));
    await scrollAndTap(tester, find.text('Am'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(litKeys(tester), {69, 72, 76}, reason: "Em's timer must not clear Am");

    transportOf(tester).stop();
    await disposeTree(tester, harness);
  });

  testWidgets('sevenths, other keys, and scales without chords', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const TheoryScreen()));
    await tester.pump();

    await scrollAndTap(tester, find.text('Sevenths'));
    for (final symbol in ['Cmaj7', 'Dm7', 'G7', 'Bm7♭5']) {
      await reveal(tester, find.text(symbol));
    }

    // Key of A natural minor.
    await pickKey(tester, 'A');
    await pickScale(tester, 'Natural minor');
    expect(find.text('A natural minor'), findsOneWidget);
    expect(find.bySemanticsLabel('Notes: A, B, C, D, E, F, G'), findsOneWidget);
    final keyboard = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
    expect(keyboard.scaleRoot, 9);
    await reveal(tester, find.text('Am7'));

    // A flat key names its notes and chords with flats.
    await pickScale(tester, 'Major');
    await pickKey(tester, 'Eb');
    expect(find.text('Eb major'), findsOneWidget);
    expect(find.bySemanticsLabel('Notes: E flat, F, G, A flat, B flat, C, D'), findsOneWidget);
    for (final symbol in ['Ebmaj7', 'Fm7', 'Abmaj7', 'Bb7']) {
      await reveal(tester, find.text(symbol));
    }
    expect(find.text('D#maj7'), findsNothing);
    await pickKey(tester, 'A');
    await pickScale(tester, 'Natural minor');

    // Five notes: no chord on every degree, and the screen says so.
    await pickScale(tester, 'Minor pentatonic');
    expect(find.text('A minor pentatonic'), findsOneWidget);
    expect(find.bySemanticsLabel('Notes: A, C, D, E, G'), findsOneWidget);
    await reveal(tester, find.textContaining('has 5 notes'));
    expect(find.text('Sevenths'), findsNothing);
    expect(find.text('Insert into…'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('play scale goes up one octave through the transport and can be stopped', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const TheoryScreen()));
    await tester.pump();

    await pickKey(tester, 'D');
    await scrollAndTap(tester, find.byTooltip('Play scale'));
    final transport = transportOf(tester);
    expect(transport.isPlayingId('theory-scale'), isTrue);
    expect(transport.notes.map((n) => n.pitch), [
      62,
      64,
      66,
      67,
      69,
      71,
      73,
      74,
    ], reason: 'D major from D4 up to D5');
    expect(scheduled(harness).first, startsWith('note 62 '));
    expect(find.byTooltip('Play scale'), findsNothing);

    await tester.tap(find.byTooltip('Stop the scale'));
    await tester.pump();
    expect(transport.isPlaying, isFalse);
    expect(harness.engine.log.last, 'stopAll');
    expect(find.byTooltip('Play scale'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('the keyboard is playable', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const TheoryScreen()));
    await tester.pump();
    await tester.pump();

    final keys = tester.getRect(find.byType(PianoKeyboard));
    final finger = await tester.startGesture(keys.bottomLeft + const Offset(30, -20));
    await tester.pump();
    expect(harness.engine.log.where((l) => l.startsWith('on ')).length, 1);
    await finger.up();
    await tester.pump();
    expect(harness.engine.log.where((l) => l.startsWith('off ')).length, 1);
    await disposeTree(tester, harness);
  });

  testWidgets('with a composition: starts from its key, saves key changes, inserts with undo', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repository = CompositionRepository(harness.db);
    const melody = [
      Note(pitch: 69, start: 0, duration: 1),
      Note(pitch: 72, start: 1, duration: 2.5),
    ];
    final created = (await tester.runAsync(() async {
      final c = await repository.create(title: 'Low tide', beatsPerBar: 3, notes: melody);
      return repository.save(c.copyWith(keyRoot: 9, scale: 'minor'));
    }))!;
    Future<Composition> stored() async =>
        (await tester.runAsync(() => repository.get(created.id)))!;

    await tester.pumpWidget(harness.wrap(TheoryScreen(compositionId: created.id)));
    await settle(tester);

    expect(find.text('A natural minor'), findsOneWidget, reason: "the composition's key");
    expect(find.text('Low tide'), findsOneWidget, reason: 'title under the app bar title');
    expect(find.textContaining('are saved to Low tide'), findsOneWidget);

    // Insert the chord on the fourth degree, D minor.
    await reveal(tester, find.text('Dm'));
    await tester.tap(insertButtonFor('Dm'));
    await settle(tester);

    var saved = await stored();
    final added = saved.notes.where((n) => !melody.contains(n)).toList();
    expect(added.map((n) => n.pitch), [62, 65, 69]);
    expect(added.every((n) => n.start == 4), isTrue, reason: '3.5 beats rounds up to beat 4');
    expect(added.every((n) => n.duration == 3), isTrue, reason: 'one bar of 3/4');
    expect(saved.notes.length, melody.length + 3);
    expect(find.text('Added Dm to Low tide'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await settle(tester);
    // The confirmation follows once the first snackbar has left.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Removed Dm from Low tide'), findsOneWidget);
    saved = await stored();
    expect(saved.notes, melody, reason: 'undo puts the previous notes back');
    expect(saved.keyRoot, 9);

    // Two quick inserts both land, one bar after the other.
    await tester.pump(const Duration(seconds: 7));
    await reveal(tester, find.text('Em'));
    await tester.tap(insertButtonFor('Em'));
    await tester.tap(insertButtonFor('Em'));
    await settle(tester);
    saved = await stored();
    expect(saved.notes.length, melody.length + 6);
    expect(saved.notes.map((n) => n.start).toSet(), {0, 1, 4, 7});

    // Changing the key saves it to the composition.
    await tester.pump(const Duration(seconds: 7));
    await pickKey(tester, 'E');
    await settle(tester);
    saved = await stored();
    expect(saved.keyRoot, 4);
    expect(saved.scale, 'minor');
    expect(saved.notes.length, melody.length + 6, reason: 'saving the key leaves the notes alone');
    await disposeTree(tester, harness);
  });

  testWidgets('on its own: insert into an existing composition or a new one', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings(onboarded: true, defaultBpm: 96));
    final repository = CompositionRepository(harness.db);
    final existing = (await tester.runAsync(
      () => repository.create(title: 'Evening walk', bpm: 84),
    ))!;
    Future<List<Composition>> all() async => (await tester.runAsync(repository.getAll))!;

    await tester.pumpWidget(harness.wrap(const TheoryScreen()));
    await settle(tester);

    // Into an existing composition, picked from the sheet.
    await reveal(tester, find.text('Dm'));
    await tester.tap(insertButtonFor('Dm', label: 'Insert into…'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(find.text('Insert Dm into'), findsOneWidget);
    expect(find.text('New composition'), findsOneWidget);
    expect(find.text('Evening walk'), findsOneWidget);

    await tester.tap(find.text('Evening walk'));
    await tester.pumpAndSettle();
    await settle(tester);
    var library = await all();
    expect(library.single.id, existing.id);
    expect(library.single.notes.map((n) => n.pitch), [62, 65, 69]);
    expect(library.single.notes.every((n) => n.start == 0 && n.duration == 4), isTrue);
    expect(library.single.keyRoot, isNull, reason: "that composition's key is not overwritten");
    expect(find.text('Added Dm to Evening walk'), findsOneWidget);

    // Into a new composition, in the key on screen.
    await tester.pump(const Duration(seconds: 7));
    await pickKey(tester, 'G');
    await reveal(tester, find.text('Am'));
    await tester.tap(insertButtonFor('Am', label: 'Insert into…'));
    await tester.pumpAndSettle();
    await settle(tester);
    await tester.tap(find.text('New composition'));
    await tester.pumpAndSettle();
    await settle(tester);

    library = await all();
    expect(library.length, 2);
    final fresh = library.firstWhere((c) => c.id != existing.id);
    expect(fresh.notes.map((n) => n.pitch), [69, 72, 76], reason: 'A minor, the ii of G major');
    expect(fresh.keyRoot, 7);
    expect(fresh.scale, 'major');
    expect(fresh.bpm, 96, reason: 'new compositions start at the default tempo');
    expect(find.textContaining('Started '), findsOneWidget);

    // Undoing a new composition removes it.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await settle(tester);
    library = await all();
    expect(library.single.id, existing.id);
    await tester.pump(const Duration(seconds: 7));
    await disposeTree(tester, harness);
  });

  testWidgets('leaving the screen stops what it was playing', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(
      harness.wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => const TheoryScreen())),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await scrollAndTap(tester, find.byTooltip('Play scale'));
    final transport = transportOf(tester);
    expect(transport.isPlaying, isTrue);

    await tester.pageBack();
    await tester.pump();
    expect(transport.isPlaying, isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(TheoryScreen), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side, a tablet, and the dark theme', (tester) async {
    for (final size in const [Size(760, 360), Size(1280, 800), Size(360, 760)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness();
      await tester.pumpWidget(harness.wrap(const TheoryScreen(), theme: AppThemeMode.dark));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'at $size');
      expect(find.byType(PianoKeyboard), findsOneWidget);

      await scrollAndTap(tester, find.text('Sevenths'));
      await scrollAndTap(tester, find.text('Bm7♭5'));
      expect(tester.takeException(), isNull, reason: 'at $size');
      expect(litKeys(tester), {71, 74, 77, 81});
      transportOf(tester).stop();
      await disposeTree(tester, harness);
    }
  });
}
