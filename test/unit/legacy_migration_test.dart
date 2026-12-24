import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/db/composition_mapper.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/db/legacy_migration.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the original app wrote to SharedPreferences: the output of its
/// `Composition.toJson()`, with notes spelled as a name plus an octave.
Map<String, Object?> legacy({
  required String id,
  String title = 'My First Melody',
  String status = 'draft',
  int bpm = 120,
  List<Object?>? notes,
}) => {
  'id': id,
  'title': title,
  'description': 'A simple scale to get started.',
  'genre': 'Jazz',
  'bpm': bpm,
  'notes':
      notes ??
      <Object?>[
        {'note': 'C', 'octave': 4, 'startBeat': 0, 'duration': 0.5, 'velocity': 100},
        {'note': 'C#', 'octave': 4, 'startBeat': 0.5, 'duration': 0.5, 'velocity': 90},
        {'note': 'A#', 'octave': 3, 'startBeat': 1.0, 'duration': 1.0, 'velocity': 80},
      ],
  'createdAt': '2026-06-27T18:30:00.000',
  'updatedAt': '2026-07-16T16:04:00.000',
  'status': status,
  'playCount': 3,
  'likeCount': 1,
  'coverEmoji': '🎹',
};

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<SharedPreferences> prefsWith(Object? value) async {
    SharedPreferences.setMockInitialValues({
      if (value != null) kLegacyCompositionsKey: value is String ? value : jsonEncode(value),
    });
    return SharedPreferences.getInstance();
  }

  Future<List<Composition>> all() async {
    final rows = await db.select(db.compositions).get();
    return rows.map(compositionFromRow).toList();
  }

  test('imports compositions with every field carried over', () async {
    final prefs = await prefsWith([legacy(id: 'a', status: 'published', bpm: 84)]);
    final result = await migrateLegacyCompositions(db: db, prefs: prefs);

    expect(result.ran, isTrue);
    expect(result.imported, 1);
    expect(result.skipped, 0);
    final c = (await all()).single;
    expect(c.id, 'a');
    expect(c.title, 'My First Melody');
    expect(c.description, 'A simple scale to get started.');
    expect(c.genre, 'Jazz');
    expect(c.bpm, 84);
    expect(c.status, CompositionStatus.published);
    expect(c.playCount, 3);
    expect(c.likeCount, 1);
    expect(c.coverEmoji, '🎹');
    expect(c.createdAt, DateTime.parse('2026-06-27T18:30:00.000'));
    expect(c.updatedAt, DateTime.parse('2026-07-16T16:04:00.000'));
    // New fields get sensible defaults.
    expect(c.instrument, Instrument.piano);
    expect(c.timeSignature, '4/4');
  });

  test('note names with sharps become MIDI pitches', () async {
    final prefs = await prefsWith([legacy(id: 'a')]);
    await migrateLegacyCompositions(db: db, prefs: prefs);
    final notes = (await all()).single.notes;
    expect(notes.map((n) => n.pitch), [60, 61, 58]);
    expect(notes.map((n) => n.start), [0, 0.5, 1.0]);
    expect(notes.map((n) => n.duration), [0.5, 0.5, 1.0]);
    expect(notes.map((n) => n.velocity), [100, 90, 80]);
  });

  test('draft, published and archived statuses all survive', () async {
    final prefs = await prefsWith([
      legacy(id: 'a', status: 'draft'),
      legacy(id: 'b', status: 'published'),
      legacy(id: 'c', status: 'archived'),
    ]);
    await migrateLegacyCompositions(db: db, prefs: prefs);
    final byId = {for (final c in await all()) c.id: c.status};
    expect(byId, {
      'a': CompositionStatus.draft,
      'b': CompositionStatus.published,
      'c': CompositionStatus.archived,
    });
  });

  test('is idempotent: a second run imports nothing and changes nothing', () async {
    final prefs = await prefsWith([legacy(id: 'a'), legacy(id: 'b')]);
    final first = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(first.imported, 2);

    // The user renames a composition in the new app…
    await (db.update(
      db.compositions,
    )..where((t) => t.id.equals('a'))).write(const CompositionsCompanion(title: Value('Renamed')));

    // …and the import runs again on the next launch.
    final second = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(second.ran, isFalse);
    expect(second.imported, 0);
    final compositions = await all();
    expect(compositions.length, 2);
    expect(compositions.firstWhere((c) => c.id == 'a').title, 'Renamed');
  });

  test('never overwrites a composition that already has the same id', () async {
    final prefs = await prefsWith([legacy(id: 'a', title: 'Old title')]);
    final existing = Composition.fromLegacyJson(legacy(id: 'a', title: 'Already here'))!;
    await db.into(db.compositions).insert(compositionToRow(existing));

    final result = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(result.imported, 0);
    expect((await all()).single.title, 'Already here');
  });

  test('the SharedPreferences entry is left in place as a backup', () async {
    final prefs = await prefsWith([legacy(id: 'a')]);
    await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(prefs.getString(kLegacyCompositionsKey), isNotNull);
  });

  test('unreadable entries and notes are skipped, the rest still imports', () async {
    final prefs = await prefsWith([
      legacy(
        id: 'good',
        notes: [
          {'note': 'E', 'octave': 4, 'startBeat': 0, 'duration': 1, 'velocity': 100},
          {'note': 'X', 'octave': 4, 'startBeat': 1, 'duration': 1, 'velocity': 100},
          {'note': 'G', 'octave': 4, 'startBeat': -2, 'duration': 1, 'velocity': 100},
          {'note': 'G', 'octave': 4, 'startBeat': 2},
          'nonsense',
        ],
      ),
      {'title': 'no id'},
      42,
    ]);
    final result = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(result.imported, 1);
    expect(result.skipped, 2);
    final notes = (await all()).single.notes;
    expect(notes.map((n) => n.pitch), [64, 67]);
    expect(notes.last.duration, 0.5, reason: 'missing duration falls back to the old default');
  });

  test('no legacy data: nothing imported, and it is not attempted again', () async {
    final prefs = await prefsWith(null);
    final first = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(first.ran, isTrue);
    expect(first.imported, 0);
    expect(await all(), isEmpty);
    expect((await migrateLegacyCompositions(db: db, prefs: prefs)).ran, isFalse);
  });

  test('corrupt JSON does not crash and is left untouched', () async {
    final prefs = await prefsWith('{not json');
    final result = await migrateLegacyCompositions(db: db, prefs: prefs);
    expect(result.imported, 0);
    expect(result.skipped, 1);
    expect(prefs.getString(kLegacyCompositionsKey), '{not json');
  });

  test('backup JSON keeps the same moment across time zones', () {
    final made = DateTime.utc(2026, 12, 24, 3, 30);
    final c = Composition(id: 'a', title: 'Dated', createdAt: made, updatedAt: made);
    final json = c.toJson();
    expect(json['createdAt'], '2026-12-24T03:30:00.000Z');
    final back = Composition.fromJson(json)!;
    expect(back.createdAt.isAtSameMomentAs(made), isTrue);
    expect(back.createdAt.isUtc, isFalse, reason: 'shown in local time');
    // A backup from before this change: local time, no offset.
    final old = Composition.fromJson({...json, 'createdAt': '2026-12-24T09:00:00.000'})!;
    expect(old.createdAt, DateTime(2026, 12, 24, 9));
  });

  test('the real file shape from the original app imports cleanly', () async {
    // Same structure as the data found on the developer's phone: one
    // published composition, eight natural notes, no sharps.
    final prefs = await prefsWith([
      legacy(
        id: 'f3b1',
        status: 'published',
        bpm: 84,
        notes: [
          for (final (i, name) in ['C', 'D', 'E', 'F', 'G', 'A', 'B', 'C'].indexed)
            {
              'note': name,
              'octave': i == 7 ? 5 : 4,
              'startBeat': i * 0.5,
              'duration': i == 7 ? 1.0 : 0.5,
              'velocity': 100,
            },
        ],
      ),
    ]);
    await migrateLegacyCompositions(db: db, prefs: prefs);
    final c = (await all()).single;
    expect(c.notes.map((n) => n.pitch), [60, 62, 64, 65, 67, 69, 71, 72]);
    expect(c.lengthBeats, 4.5);
  });
}
