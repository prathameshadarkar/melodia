import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/db/composition_mapper.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/db/legacy_migration.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/settings/backup_service.dart';

AppDatabase newDb() => AppDatabase(NativeDatabase.memory());

BackupService serviceFor(AppDatabase db) =>
    BackupService(db, now: () => DateTime.utc(2026, 12, 24, 10));

/// What a real import sees: the export after a trip through a JSON file.
Map<String, Object?> throughFile(Map<String, Object?> export) =>
    jsonDecode(jsonEncode(export)) as Map<String, Object?>;

Composition composition(String id, String title, {String? collectionId}) => Composition(
  id: id,
  title: title,
  description: 'About $title',
  genre: 'Jazz',
  bpm: 96,
  beatsPerBar: 3,
  instrument: Instrument.epiano,
  keyRoot: 2,
  scale: 'major',
  notes: const [
    Note(pitch: 60, start: 0, duration: 1),
    Note(pitch: 64, start: 1, duration: 0.5, velocity: 90),
  ],
  status: CompositionStatus.published,
  collectionId: collectionId,
  coverEmoji: '🎹',
  playCount: 3,
  likeCount: 1,
  createdAt: DateTime(2026, 11, 1, 9),
  updatedAt: DateTime(2026, 12, 1, 18, 30),
);

/// A library with one of everything.
Future<void> seed(AppDatabase db) async {
  await db
      .into(db.collections)
      .insert(CollectionRow(id: 'col-1', name: 'Sketches', createdAt: DateTime(2026, 10, 1)));
  await db
      .into(db.compositions)
      .insert(compositionToRow(composition('c-1', 'Morning', collectionId: 'col-1')));
  await db.into(db.compositions).insert(compositionToRow(composition('c-2', 'Evening')));
  await db
      .into(db.comments)
      .insert(
        CommentRow(
          id: 'cm-1',
          targetId: 'c-1',
          author: 'You',
          body: 'Try it slower',
          createdAt: DateTime(2026, 12, 2, 8),
        ),
      );
  await db
      .into(db.practiceSessions)
      .insert(
        PracticeSessionRow(
          id: 's-1',
          kind: 'practice',
          label: 'Morning',
          startedAt: DateTime(2026, 12, 20, 19),
          durationSeconds: 540,
          notesPlayed: 120,
          accuracy: 0.875,
        ),
      );
  await db
      .into(db.practiceSessions)
      .insert(
        PracticeSessionRow(
          id: 's-2',
          kind: 'ear',
          label: 'Intervals',
          startedAt: DateTime(2026, 12, 21, 19),
          durationSeconds: 300,
          notesPlayed: 0,
        ),
      );
  await db.into(db.feedLikes).insert(FeedLikeRow(postId: 'post-a', likedAt: DateTime(2026, 12, 3)));
  await db.into(db.feedLikes).insert(FeedLikeRow(postId: 'post-b', likedAt: DateTime(2026, 12, 4)));
  await db
      .into(db.voiceMemos)
      .insert(
        VoiceMemoRow(
          id: 'm-1',
          title: 'Hummed idea',
          fileName: 'memo-1.wav',
          durationMs: 4200,
          compositionId: 'c-1',
          createdAt: DateTime(2026, 12, 5),
        ),
      );
  await db.writeSetting('themeMode', 'light');
  await db.writeSetting('onboarded', 'true');
  await db.writeSetting('defaultBpm', '96');
}

/// Everything in the importable tables, for "nothing changed" checks.
Future<String> snapshot(AppDatabase db) async {
  final export = await serviceFor(db).exportJson();
  return jsonEncode(export);
}

void main() {
  // Each test deliberately opens two databases: one to export from and one
  // to import into.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase source;
  late AppDatabase target;

  setUp(() async {
    source = newDb();
    target = newDb();
    await seed(source);
  });

  tearDown(() async {
    await source.close();
    await target.close();
  });

  group('export', () {
    test('files are named melodia-backup-YYYY-MM-DD.json', () {
      expect(backupFileName(DateTime(2026, 12, 24, 23, 59)), 'melodia-backup-2026-12-24.json');
      expect(backupFileName(DateTime(2027, 1, 5)), 'melodia-backup-2027-01-05.json');
    });

    test('has the documented shape', () async {
      final export = await serviceFor(source).exportJson();
      expect(export['app'], 'melodia');
      expect(export['version'], 1);
      expect(export['exportedAt'], '2026-12-24T10:00:00.000Z');
      expect(
        export.keys,
        containsAll([
          'compositions',
          'collections',
          'comments',
          'sessions',
          'memos',
          'likes',
          'settings',
        ]),
      );
      expect((export['compositions'] as List).map((c) => (c as Map)['id']), ['c-1', 'c-2']);
      expect(export['likes'], ['post-a', 'post-b']);
      expect(export['settings'], {'themeMode': 'light', 'onboarded': 'true', 'defaultBpm': '96'});
      // Memos are listed, but only their details.
      final memo = (export['memos'] as List).single as Map;
      expect(memo['title'], 'Hummed idea');
      expect(memo['fileName'], 'memo-1.wav');
      // The whole thing must survive being written to a file.
      expect(() => jsonEncode(export), returnsNormally);
    });
  });

  group('import into an empty database', () {
    test('reproduces the exported data', () async {
      final export = throughFile(await serviceFor(source).exportJson());
      final result = await serviceFor(target).importJson(export, replace: false);

      expect(result.replaced, isFalse);
      expect(result.imported.compositions, 2);
      expect(result.imported.collections, 1);
      expect(result.imported.comments, 1);
      expect(result.imported.sessions, 2);
      expect(result.imported.likes, 2);
      expect(result.imported.settings, 3);
      expect(result.imported.memos, 1, reason: 'the memo in the file is reported as skipped');

      final again = throughFile(await serviceFor(target).exportJson());
      for (final key in ['compositions', 'collections', 'comments', 'sessions', 'settings']) {
        expect(again[key], export[key], reason: key);
      }
      expect(again['likes'], unorderedEquals(export['likes'] as List));
      expect(again['memos'], isEmpty, reason: 'memo rows are never imported');

      final morning = compositionFromRow(
        await (target.select(target.compositions)..where((t) => t.id.equals('c-1'))).getSingle(),
      );
      expect(morning.title, 'Morning');
      expect(morning.collectionId, 'col-1');
      expect(morning.notes, hasLength(2));
      expect(morning.instrument, Instrument.epiano);
      expect(morning.status, CompositionStatus.published);
      expect(morning.updatedAt, DateTime(2026, 12, 1, 18, 30));
      final scored = await (target.select(
        target.practiceSessions,
      )..where((t) => t.id.equals('s-1'))).getSingle();
      expect(scored.accuracy, 0.875);
      expect(scored.startedAt, DateTime(2026, 12, 20, 19));
    });

    test('importing the same backup twice changes nothing more', () async {
      final export = throughFile(await serviceFor(source).exportJson());
      await serviceFor(target).importJson(export, replace: false);
      final once = await snapshot(target);
      await serviceFor(target).importJson(export, replace: false);
      expect(await snapshot(target), once);
    });
  });

  group('merge', () {
    test('keeps rows the backup does not mention and updates the ones it does', () async {
      // Already on the device: an unrelated composition, an older copy of
      // c-1, a session, a like and a setting.
      await target.into(target.compositions).insert(compositionToRow(composition('x-1', 'Mine')));
      await target
          .into(target.compositions)
          .insert(compositionToRow(composition('c-1', 'Morning (old title)')));
      await target
          .into(target.practiceSessions)
          .insert(
            PracticeSessionRow(
              id: 'x-s',
              kind: 'compose',
              label: 'Mine',
              startedAt: DateTime(2026, 12, 22, 10),
              durationSeconds: 60,
              notesPlayed: 5,
            ),
          );
      await target
          .into(target.feedLikes)
          .insert(FeedLikeRow(postId: 'post-a', likedAt: DateTime(2026, 1, 1)));
      await target.writeSetting('keyWidth', '60.0');
      await target.writeSetting('themeMode', 'midnight');

      final export = throughFile(await serviceFor(source).exportJson());
      await serviceFor(target).importJson(export, replace: false);

      final titles = {
        for (final row in await target.select(target.compositions).get()) row.id: row.title,
      };
      expect(titles, {'x-1': 'Mine', 'c-1': 'Morning', 'c-2': 'Evening'});
      final sessions = await target.select(target.practiceSessions).get();
      expect(sessions.map((s) => s.id), unorderedEquals(['x-s', 's-1', 's-2']));
      final likes = await target.select(target.feedLikes).get();
      expect(likes.map((l) => l.postId), unorderedEquals(['post-a', 'post-b']));
      expect(
        likes.firstWhere((l) => l.postId == 'post-a').likedAt,
        DateTime(2026, 1, 1),
        reason: 'an existing like keeps its date',
      );
      expect(await target.readAllSettings(), {
        'keyWidth': '60.0',
        'themeMode': 'light',
        'onboarded': 'true',
        'defaultBpm': '96',
      });
    });

    test('updating a collection does not unfile the compositions in it', () async {
      await target
          .into(target.collections)
          .insert(CollectionRow(id: 'col-1', name: 'Old name', createdAt: DateTime(2026, 9, 1)));
      await target
          .into(target.compositions)
          .insert(compositionToRow(composition('x-1', 'Mine', collectionId: 'col-1')));
      await target
          .into(target.voiceMemos)
          .insert(
            VoiceMemoRow(
              id: 'x-m',
              title: 'Mine',
              fileName: 'x.wav',
              durationMs: 1000,
              compositionId: 'x-1',
              createdAt: DateTime(2026, 12, 6),
            ),
          );

      final export = throughFile(await serviceFor(source).exportJson());
      await serviceFor(target).importJson(export, replace: false);

      final collection = await target.select(target.collections).getSingle();
      expect(collection.name, 'Sketches');
      final mine = await (target.select(
        target.compositions,
      )..where((t) => t.id.equals('x-1'))).getSingle();
      expect(mine.collectionId, 'col-1');
      final memo = await target.select(target.voiceMemos).getSingle();
      expect(memo.compositionId, 'x-1');
    });

    test('a composition filed in a collection that does not exist is imported unfiled', () async {
      final export = throughFile(await serviceFor(source).exportJson());
      export['collections'] = <Object?>[];
      await serviceFor(target).importJson(export, replace: false);

      final morning = await (target.select(
        target.compositions,
      )..where((t) => t.id.equals('c-1'))).getSingle();
      expect(morning.collectionId, isNull);
      expect(await target.select(target.collections).get(), isEmpty);
    });
  });

  group('replace', () {
    test('removes rows the backup does not mention', () async {
      await target
          .into(target.collections)
          .insert(CollectionRow(id: 'x-col', name: 'Mine', createdAt: DateTime(2026, 9, 1)));
      await target
          .into(target.compositions)
          .insert(compositionToRow(composition('x-1', 'Mine', collectionId: 'x-col')));
      await target
          .into(target.comments)
          .insert(
            CommentRow(
              id: 'x-cm',
              targetId: 'x-1',
              author: 'You',
              body: 'Mine',
              createdAt: DateTime(2026, 12, 2),
            ),
          );
      await target
          .into(target.practiceSessions)
          .insert(
            PracticeSessionRow(
              id: 'x-s',
              kind: 'compose',
              label: 'Mine',
              startedAt: DateTime(2026, 12, 22, 10),
              durationSeconds: 60,
              notesPlayed: 5,
            ),
          );
      await target
          .into(target.feedLikes)
          .insert(FeedLikeRow(postId: 'post-x', likedAt: DateTime(2026, 1, 1)));
      await target.writeSetting('keyWidth', '60.0');
      await target.writeSetting(kLegacyMigratedSetting, 'imported:4');

      final export = throughFile(await serviceFor(source).exportJson());
      final result = await serviceFor(target).importJson(export, replace: true);
      expect(result.replaced, isTrue);

      expect(
        (await target.select(target.compositions).get()).map((c) => c.id),
        unorderedEquals(['c-1', 'c-2']),
      );
      expect((await target.select(target.collections).get()).map((c) => c.id), ['col-1']);
      expect((await target.select(target.comments).get()).map((c) => c.id), ['cm-1']);
      expect(
        (await target.select(target.practiceSessions).get()).map((s) => s.id),
        unorderedEquals(['s-1', 's-2']),
      );
      expect(
        (await target.select(target.feedLikes).get()).map((l) => l.postId),
        unorderedEquals(['post-a', 'post-b']),
      );
      expect(await target.readAllSettings(), {
        'themeMode': 'light',
        'onboarded': 'true',
        'defaultBpm': '96',
        // Never deleted, so the old app's data is not imported again.
        kLegacyMigratedSetting: 'imported:4',
      });
    });

    test('keeps voice memos, and their link when the composition comes back', () async {
      await target.into(target.compositions).insert(compositionToRow(composition('c-1', 'Old')));
      await target.into(target.compositions).insert(compositionToRow(composition('x-1', 'Mine')));
      for (final (id, compositionId) in [('m-a', 'c-1'), ('m-b', 'x-1'), ('m-c', null)]) {
        await target
            .into(target.voiceMemos)
            .insert(
              VoiceMemoRow(
                id: id,
                title: id,
                fileName: '$id.wav',
                durationMs: 1000,
                compositionId: compositionId,
                createdAt: DateTime(2026, 12, 6),
              ),
            );
      }

      final export = throughFile(await serviceFor(source).exportJson());
      await serviceFor(target).importJson(export, replace: true);

      final memos = {
        for (final m in await target.select(target.voiceMemos).get()) m.id: m.compositionId,
      };
      expect(memos, {
        'm-a': 'c-1',
        'm-b': null,
        'm-c': null,
      }, reason: 'memos stay; only the link to a deleted composition goes');
    });

    test('a backup without settings leaves the settings alone', () async {
      await target.writeSetting('themeMode', 'midnight');
      await target.writeSetting('onboarded', 'true');
      final export = throughFile(await serviceFor(source).exportJson())..remove('settings');
      final result = await serviceFor(target).importJson(export, replace: true);
      expect(result.imported.settings, 0);
      expect(await target.readAllSettings(), {'themeMode': 'midnight', 'onboarded': 'true'});
    });

    test('the legacy flag in a backup is imported like any other setting', () async {
      await target.writeSetting(kLegacyMigratedSetting, 'imported:4');
      final export = throughFile(await serviceFor(source).exportJson());
      (export['settings'] as Map)[kLegacyMigratedSetting] = 'imported:9';
      await serviceFor(target).importJson(export, replace: true);
      expect(await target.readSetting(kLegacyMigratedSetting), 'imported:9');
    });
  });

  group('an invalid file', () {
    Future<void> expectRejected(
      Map<String, Object?> json,
      String messagePart, {
      bool replace = true,
    }) async {
      final before = await snapshot(target);
      await expectLater(
        serviceFor(target).importJson(json, replace: replace),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(messagePart))),
      );
      expect(await snapshot(target), before, reason: 'nothing may change');
    }

    setUp(() async {
      // Something to lose.
      await target.into(target.compositions).insert(compositionToRow(composition('x-1', 'Mine')));
      await target.writeSetting('themeMode', 'midnight');
      await (target.update(
        target.compositions,
      )..where((t) => t.id.equals('x-1'))).write(const CompositionsCompanion(playCount: Value(7)));
    });

    test('from another app is rejected', () async {
      await expectRejected({'app': 'notes', 'version': 1}, 'not a Melodia backup');
      await expectRejected({'compositions': <Object?>[]}, 'not a Melodia backup');
    });

    test('from a newer version is rejected', () async {
      await expectRejected({'app': 'melodia', 'version': 2}, 'newer version');
      await expectRejected({'app': 'melodia', 'version': 'one'}, 'version');
      await expectRejected({'app': 'melodia', 'version': 1.5}, 'version');
      await expectRejected({'app': 'melodia', 'version': double.infinity}, 'version');
      await expectRejected({'app': 'melodia', 'version': 0}, 'version');
      await expectRejected({'app': 'melodia'}, 'version');
    });

    test('with the wrong shapes is rejected', () async {
      final good = throughFile(await serviceFor(source).exportJson());
      await expectRejected({...good, 'compositions': 'none'}, '"compositions" is not a list');
      await expectRejected({
        ...good,
        'likes': [1, 2],
      }, 'like 1');
      await expectRejected({
        ...good,
        'settings': ['dark'],
      }, 'settings');
      await expectRejected({
        ...good,
        'settings': {'themeMode': 3},
      }, 'settings');
      await expectRejected({
        ...good,
        'sessions': [
          {'id': 's-9', 'kind': 'practice', 'durationSeconds': 60},
        ],
      }, 'practice session 1');
      await expectRejected({
        ...good,
        'collections': [
          {'id': 'col-1'},
        ],
      }, 'collection 1');
    });

    test('with one unreadable entry among good ones changes nothing', () async {
      final good = throughFile(await serviceFor(source).exportJson());
      final compositions = [
        ...good['compositions'] as List,
        {'title': 'No id'},
      ];
      await expectRejected({...good, 'compositions': compositions}, 'composition 3');
      await expectRejected(
        {...good, 'compositions': compositions},
        'composition 3',
        replace: false,
      );
    });

    test('a version written as 1.0 is still version 1', () async {
      final good = throughFile(await serviceFor(source).exportJson());
      good['version'] = 1.0;
      expect(serviceFor(target).read(good).counts.compositions, 2);
    });

    test('read() reports what a good file holds without importing it', () async {
      final good = throughFile(await serviceFor(source).exportJson());
      final before = await snapshot(target);
      final contents = serviceFor(target).read(good);
      expect(contents.counts.compositions, 2);
      expect(contents.counts.sessions, 2);
      expect(contents.counts.memos, 1);
      expect(contents.counts.isEmpty, isFalse);
      expect(contents.exportedAt, DateTime.utc(2026, 12, 24, 10));
      expect(await snapshot(target), before);
    });
  });
}
