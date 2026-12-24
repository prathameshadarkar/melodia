import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/midi_reader.dart';
import 'package:melodia/core/music/midi_writer.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/features/export/import_screen.dart';
import 'package:melodia/features/export/midi_import.dart';
import 'package:melodia/features/export/share_link.dart';
import 'package:melodia/features/library/library_screen.dart';

import '../helpers/test_app.dart';

/// Hands back whatever the test says the user chose.
class _FakePicker implements MidiFilePicker {
  _FakePicker(this.result);

  /// A file, null for "cancelled", or an exception to throw.
  Object? result;
  int asked = 0;

  @override
  Future<PickedMidiFile?> pick() async {
    asked++;
    final r = result;
    if (r is Exception) throw r;
    return r as PickedMidiFile?;
  }
}

void main() {
  const tune = [
    Note(pitch: 60, start: 0, duration: 1, velocity: 100),
    Note(pitch: 62, start: 1, duration: 1, velocity: 100),
    Note(pitch: 64, start: 2, duration: 2, velocity: 100),
  ];

  List<RouteBase> routes() => [
    GoRoute(path: '/library', builder: (context, state) => const LibraryScreen()),
    GoRoute(
      path: '/import',
      builder: (context, state) => switch (state.extra) {
        final FileImport file => ImportScreen.file(file: file),
        _ => ImportScreen(data: state.uri.queryParameters['d']),
      },
    ),
    stubRoute('/composer/:id'),
    stubRoute('/composition/:id'),
    stubRoute('/search'),
    stubRoute('/memos'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<_FakePicker> openLibrary(WidgetTester tester, TestHarness harness, Object? result) async {
    usePhoneScreen(tester);
    final picker = _FakePicker(result);
    await tester.pumpWidget(
      routedApp(
        harness,
        initialLocation: '/library',
        routes: routes(),
        extraOverrides: [midiFilePickerProvider.overrideWithValue(picker)],
      ),
    );
    await settle(tester);
    return picker;
  }

  Future<void> chooseImport(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Sort and import'));
    await settle(tester);
    await tester.tap(find.text('Import a MIDI file'));
    await settle(tester);
    await settle(tester);
  }

  testWidgets('a MIDI file opens as a preview, plays, and saves to the library', (tester) async {
    final harness = TestHarness();
    final file = writeMidiFile(notes: tune, bpm: 90, beatsPerBar: 3, program: 4, title: 'Minuet');
    final picker = await openLibrary(tester, harness, PickedMidiFile(name: 'x.mid', bytes: file));

    await chooseImport(tester);
    expect(picker.asked, 1);
    expect(find.text('From a MIDI file'), findsOneWidget);
    expect(find.text('Minuet'), findsOneWidget);
    // Nothing was changed on the way in, so nothing is reported.
    expect(find.textContaining('merged'), findsNothing);
    expect(find.textContaining('The file itself is not changed'), findsOneWidget);
    // Not in the library until the user says so.
    expect(await CompositionRepository(harness.db).getAll(), isEmpty);

    await tester.tap(find.text('Listen'));
    await tester.pump();
    final transport = ProviderScope.containerOf(
      tester.element(find.byType(ImportScreen)),
    ).read(transportProvider);
    expect(transport.isPlaying, isTrue);
    expect(find.text('Stop'), findsOneWidget);

    await tester.tap(find.text('Save to library'));
    await settle(tester);
    await settle(tester);
    expect(transport.isPlaying, isFalse);
    final saved = (await CompositionRepository(harness.db).getAll()).single;
    expect(saved.title, 'Minuet');
    expect(saved.bpm, 90);
    expect(saved.beatsPerBar, 3);
    expect(saved.instrument, Instrument.epiano);
    expect(saved.notes.map((n) => (n.pitch, n.start, n.duration)), [
      (60, 0.0, 1.0),
      (62, 1.0, 1.0),
      (64, 2.0, 2.0),
    ]);
    expect(find.text('route:/composition/${saved.id}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('the sort orders still work from the same menu', (tester) async {
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    await repo.create(title: 'Zebra', notes: tune);
    await repo.create(title: 'Apple', notes: tune);
    await openLibrary(tester, harness, null);

    await tester.tap(find.byTooltip('Sort and import'));
    await settle(tester);
    expect(find.text('Sort by'), findsOneWidget);
    await tester.tap(find.text(LibrarySort.title.label));
    await settle(tester);
    final apple = tester.getTopLeft(find.text('Apple')).dy;
    final zebra = tester.getTopLeft(find.text('Zebra')).dy;
    expect(apple, lessThan(zebra));
    await disposeTree(tester, harness);
  });

  testWidgets('cancelling the picker leaves the library as it was', (tester) async {
    final harness = TestHarness();
    final picker = await openLibrary(tester, harness, null);
    await chooseImport(tester);
    expect(picker.asked, 1);
    expect(find.text('From a MIDI file'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('a file that is not MIDI is refused with the reason', (tester) async {
    final harness = TestHarness();
    await openLibrary(
      tester,
      harness,
      PickedMidiFile(name: 'holiday.jpg', bytes: Uint8List.fromList(List.filled(64, 0xAB))),
    );
    await chooseImport(tester);
    expect(find.text('This is not a MIDI file.'), findsOneWidget);
    expect(find.text('From a MIDI file'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('a drums-only file is refused, and says why', (tester) async {
    final harness = TestHarness();
    // Channel 10: one kick.
    final track = [0x00, 0x99, 36, 100, 0x60, 0x89, 36, 0, 0x00, 0xFF, 0x2F, 0x00];
    final bytes = Uint8List.fromList([
      ...'MThd'.codeUnits, 0, 0, 0, 6, 0, 0, 0, 1, 0, 96, //
      ...'MTrk'.codeUnits, 0, 0, 0, track.length, ...track,
    ]);
    await openLibrary(tester, harness, PickedMidiFile(name: 'beat.mid', bytes: bytes));
    await chooseImport(tester);
    expect(find.textContaining('only drums'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('a picker failure is reported, not thrown', (tester) async {
    final harness = TestHarness();
    await openLibrary(tester, harness, Exception('provider went away'));
    await chooseImport(tester);
    expect(find.text('That file could not be opened.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await disposeTree(tester, harness);
  });

  testWidgets('the preview says what was changed to fit', (tester) async {
    final harness = TestHarness();
    usePhoneScreen(tester);
    final import = fileImportFromMidi(
      const MidiImport(
        notes: tune,
        bpm: 100,
        beatsPerBar: 4,
        beatUnit: 4,
        instrument: Instrument.piano,
        tracksWithNotes: 3,
        drumNotesSkipped: 12,
        notesMovedByOctaves: 1,
        hasTempoChanges: true,
      ),
      fileName: 'My Song.MID',
    );
    await tester.pumpWidget(
      routedApp(
        harness,
        initialLocation: '/start',
        routes: [
          GoRoute(
            path: '/start',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/import', extra: import),
                child: const Text('open'),
              ),
            ),
          ),
          ...routes(),
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    // Named after the file when the file has no name of its own.
    expect(find.text('My Song'), findsOneWidget);
    expect(find.text('Its 3 tracks are merged into one line of notes.'), findsOneWidget);
    expect(
      find.text('The file changes tempo along the way. Only the first tempo, 100 BPM, is kept.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.textContaining('moved by whole octaves'), 120);
    expect(
      find.text('12 drum notes are left out, because Melodia has no drum sounds.'),
      findsOneWidget,
    );
    expect(
      find.text('One note outside C2 to C7 is moved by whole octaves so it can be played.'),
      findsOneWidget,
    );
    await disposeTree(tester, harness);
  });

  test('remarks: singular and plural, and none when nothing changed', () {
    FileImport from({int drums = 0, int moved = 0, int tracks = 1}) => fileImportFromMidi(
      MidiImport(
        notes: tune,
        bpm: 120,
        beatsPerBar: 4,
        beatUnit: 4,
        instrument: Instrument.piano,
        tracksWithNotes: tracks,
        drumNotesSkipped: drums,
        notesMovedByOctaves: moved,
      ),
      fileName: 'a.mid',
    );
    expect(from().remarks, isEmpty);
    expect(from(drums: 1).remarks.single, startsWith('One drum note is left out'));
    expect(from(moved: 4).remarks.single, startsWith('4 notes outside C2 to C7 are moved'));
    expect(from(tracks: 2).remarks.single, contains('2 tracks'));
  });

  test('titles: the track name, else the file name, else a default', () {
    MidiImport midi(String? title) => MidiImport(
      notes: tune,
      bpm: 120,
      beatsPerBar: 4,
      beatUnit: 4,
      instrument: Instrument.piano,
      title: title,
    );
    expect(fileImportFromMidi(midi('Für Elise'), fileName: 'x.mid').piece.title, 'Für Elise');
    expect(fileImportFromMidi(midi(null), fileName: 'Nocturne.v2.midi').piece.title, 'Nocturne.v2');
    expect(fileImportFromMidi(midi(null), fileName: '.mid').piece.title, '.mid');
    expect(fileImportFromMidi(midi(null), fileName: '').piece.title, 'Imported melody');
    expect(fileImportFromMidi(midi('x' * 200), fileName: 'a.mid').piece.title, hasLength(80));
  });

  test('a shared link with notes outside the keyboard brings them into range', () {
    // Built by hand: the app itself never writes such a link.
    final encoded = ShareLink.encode(
      fileImportFromMidi(
        const MidiImport(
          notes: [Note(pitch: 60, start: 0, duration: 1)],
          bpm: 120,
          beatsPerBar: 4,
          beatUnit: 4,
          instrument: Instrument.piano,
        ),
        fileName: 'a.mid',
      ).piece.copyWith(
        notes: const [
          Note(pitch: 21, start: 0, duration: 1),
          Note(pitch: 108, start: 1, duration: 1),
          Note(pitch: 60, start: 2, duration: 1),
        ],
      ),
    );
    expect(encoded, isNotNull);
    final data = Uri.parse(encoded!).queryParameters['d'];
    final piece = ShareLink.decode(data)!;
    expect(piece.notes.map((n) => n.pitch), [45, 96, 60]);
  });
}
