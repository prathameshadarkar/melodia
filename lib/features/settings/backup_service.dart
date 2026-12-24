import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/db/composition_mapper.dart';
import '../../core/db/database.dart';
import '../../core/db/legacy_migration.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';

/// The name a backup made on [day] is saved under:
/// `melodia-backup-2026-12-24.json`.
String backupFileName(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'melodia-backup-${day.year.toString().padLeft(4, '0')}-${two(day.month)}-${two(day.day)}.json';
}

/// How many of each thing a backup file holds, or an import wrote.
class BackupCounts {
  const BackupCounts({
    this.compositions = 0,
    this.collections = 0,
    this.comments = 0,
    this.sessions = 0,
    this.likes = 0,
    this.settings = 0,
    this.memos = 0,
  });

  final int compositions;
  final int collections;
  final int comments;
  final int sessions;
  final int likes;
  final int settings;

  /// Voice memos listed in the file. Their recordings are never part of a
  /// backup, so these are not imported.
  final int memos;

  /// True when there is nothing an import would write.
  bool get isEmpty => compositions + collections + comments + sessions + likes + settings == 0;
}

/// What a backup file contains, read and checked but not yet imported.
class BackupContents {
  const BackupContents({
    required this.exportedAt,
    required this.compositions,
    required this.collections,
    required this.comments,
    required this.sessions,
    required this.likes,
    required this.settings,
    required this.memoCount,
  });

  /// When the backup was made, if the file says.
  final DateTime? exportedAt;
  final List<Composition> compositions;
  final List<CollectionRow> collections;
  final List<CommentRow> comments;
  final List<PracticeSessionRow> sessions;
  final List<String> likes;
  final Map<String, String> settings;
  final int memoCount;

  BackupCounts get counts => BackupCounts(
    compositions: compositions.length,
    collections: collections.length,
    comments: comments.length,
    sessions: sessions.length,
    likes: likes.length,
    settings: settings.length,
    memos: memoCount,
  );
}

/// What an import did.
class BackupImportResult {
  const BackupImportResult({required this.imported, required this.replaced});

  /// Rows written per table. `memos` counts the memos in the file that were
  /// skipped, since recordings are not part of a backup.
  final BackupCounts imported;

  /// True when the existing data was cleared first.
  final bool replaced;
}

/// Exports everything except voice memo recordings as JSON, and imports such
/// a file again, either merged into what is on the device or replacing it.
class BackupService {
  BackupService(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  /// Version written by [exportJson]; the newest one [importJson] reads.
  static const int formatVersion = 1;

  /// The whole library as a JSON-ready map. Voice memos are listed with
  /// their details only: the recordings stay on the device.
  Future<Map<String, Object?>> exportJson() async {
    final compositions = await (_db.select(
      _db.compositions,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)])).get();
    final collections = await (_db.select(
      _db.collections,
    )..orderBy([(t) => OrderingTerm.asc(t.name), (t) => OrderingTerm.asc(t.id)])).get();
    final comments = await (_db.select(
      _db.comments,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)])).get();
    final sessions = await (_db.select(
      _db.practiceSessions,
    )..orderBy([(t) => OrderingTerm.asc(t.startedAt), (t) => OrderingTerm.asc(t.id)])).get();
    final memos = await (_db.select(
      _db.voiceMemos,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)])).get();
    final likes = await (_db.select(
      _db.feedLikes,
    )..orderBy([(t) => OrderingTerm.asc(t.likedAt), (t) => OrderingTerm.asc(t.postId)])).get();
    final settings = await _db.readAllSettings();

    return {
      'app': 'melodia',
      'version': formatVersion,
      'exportedAt': _iso(_now()),
      'compositions': [for (final row in compositions) compositionFromRow(row).toJson()],
      'collections': [
        for (final c in collections) {'id': c.id, 'name': c.name, 'createdAt': _iso(c.createdAt)},
      ],
      'comments': [
        for (final c in comments)
          {
            'id': c.id,
            'targetId': c.targetId,
            'author': c.author,
            'body': c.body,
            'createdAt': _iso(c.createdAt),
          },
      ],
      'sessions': [
        for (final s in sessions)
          {
            'id': s.id,
            'kind': s.kind,
            'label': s.label,
            'startedAt': _iso(s.startedAt),
            'durationSeconds': s.durationSeconds,
            'notesPlayed': s.notesPlayed,
            'accuracy': s.accuracy,
          },
      ],
      'memos': [
        for (final m in memos)
          {
            'id': m.id,
            'title': m.title,
            'fileName': m.fileName,
            'durationMs': m.durationMs,
            'compositionId': m.compositionId,
            'createdAt': _iso(m.createdAt),
          },
      ],
      'likes': [for (final l in likes) l.postId],
      'settings': settings,
    };
  }

  /// Checks that [json] is a Melodia backup this version can read and
  /// returns what it holds. Throws a [FormatException] with a message fit to
  /// show the user when it is not. Changes nothing.
  BackupContents read(Map<String, Object?> json) {
    if (json['app'] != 'melodia') {
      throw const FormatException('This file is not a Melodia backup.');
    }
    // A hand-edited file may say 1.0 where the app writes 1.
    final version = switch (json['version']) {
      final int v => v,
      final double v when v.isFinite && v == v.roundToDouble() => v.toInt(),
      _ => null,
    };
    if (version == null || version < 1) {
      throw const FormatException(
        'This backup does not say which version it is, so it cannot be read.',
      );
    }
    if (version > formatVersion) {
      throw const FormatException(
        'This backup was made by a newer version of Melodia. Update the app, '
        'then import it again.',
      );
    }
    final fallback = _now();

    final compositions = <String, Composition>{};
    for (final (i, item) in _list(json, 'compositions').indexed) {
      final c = Composition.fromJson(item, now: fallback);
      if (c == null) throw _damaged('composition', i);
      compositions[c.id] = c;
    }

    final collections = <String, CollectionRow>{};
    for (final (i, item) in _list(json, 'collections').indexed) {
      final id = _field<String>(item, 'id'), name = _field<String>(item, 'name');
      if (id == null || id.isEmpty || name == null) throw _damaged('collection', i);
      collections[id] = CollectionRow(
        id: id,
        name: name,
        createdAt: _date(_field<String>(item, 'createdAt')) ?? fallback,
      );
    }

    final comments = <String, CommentRow>{};
    for (final (i, item) in _list(json, 'comments').indexed) {
      final id = _field<String>(item, 'id');
      final targetId = _field<String>(item, 'targetId');
      final author = _field<String>(item, 'author');
      final body = _field<String>(item, 'body');
      if (id == null || id.isEmpty || targetId == null || author == null || body == null) {
        throw _damaged('comment', i);
      }
      comments[id] = CommentRow(
        id: id,
        targetId: targetId,
        author: author,
        body: body,
        createdAt: _date(_field<String>(item, 'createdAt')) ?? fallback,
      );
    }

    final sessions = <String, PracticeSessionRow>{};
    for (final (i, item) in _list(json, 'sessions').indexed) {
      final id = _field<String>(item, 'id');
      final kind = _field<String>(item, 'kind');
      final startedAt = _date(_field<String>(item, 'startedAt'));
      final seconds = _field<num>(item, 'durationSeconds');
      if (id == null || id.isEmpty || kind == null || startedAt == null || seconds == null) {
        throw _damaged('practice session', i);
      }
      final accuracy = _field<num>(item, 'accuracy');
      sessions[id] = PracticeSessionRow(
        id: id,
        // An unknown kind (from a newer version) is filed as practice.
        kind: SessionKind.byName(kind).name,
        label: _field<String>(item, 'label') ?? '',
        startedAt: startedAt,
        durationSeconds: _whole(seconds),
        notesPlayed: _whole(_field<num>(item, 'notesPlayed') ?? 0),
        accuracy: accuracy == null || !accuracy.isFinite
            ? null
            : accuracy.toDouble().clamp(0.0, 1.0),
      );
    }

    final likes = <String>{};
    for (final (i, item) in _list(json, 'likes').indexed) {
      if (item is! String || item.isEmpty) throw _damaged('like', i);
      likes.add(item);
    }

    final settings = <String, String>{};
    final rawSettings = json['settings'];
    if (rawSettings != null) {
      if (rawSettings is! Map) {
        throw const FormatException('This backup is damaged: its settings cannot be read.');
      }
      for (final entry in rawSettings.entries) {
        final key = entry.key, value = entry.value;
        if (key is! String || key.isEmpty || value is! String) {
          throw const FormatException('This backup is damaged: its settings cannot be read.');
        }
        settings[key] = value;
      }
    }

    return BackupContents(
      exportedAt: _date(json['exportedAt'] is String ? json['exportedAt'] as String : null),
      compositions: compositions.values.toList(),
      collections: collections.values.toList(),
      comments: comments.values.toList(),
      sessions: sessions.values.toList(),
      likes: likes.toList(),
      settings: settings,
      memoCount: _list(json, 'memos').length,
    );
  }

  /// Imports a backup made by [exportJson].
  ///
  /// The file is checked first ([read]); an unreadable one throws a
  /// [FormatException] before anything is touched. With [replace] false the
  /// backup is merged: rows are inserted, or updated when one with the same
  /// id exists, and everything else stays. With [replace] true the
  /// compositions, collections, comments, practice sessions and likes on the
  /// device are deleted first, and so are the settings when the backup
  /// brings its own. Everything happens in one transaction, so a failure
  /// leaves the data exactly as it was.
  ///
  /// Voice memos are never imported or deleted: a backup has no recordings,
  /// and a memo row without its file would be broken. Memos already on the
  /// device keep their link to a composition when that composition is still
  /// there after the import.
  Future<BackupImportResult> importJson(Map<String, Object?> json, {required bool replace}) async {
    final contents = read(json);
    final likedAt = _now();

    await _db.transaction(() async {
      // Deleting a composition detaches its memos (ON DELETE SET NULL), so
      // remember the links and put back the ones that still make sense.
      final attachments = <String, String>{};
      if (replace) {
        for (final memo in await _db.select(_db.voiceMemos).get()) {
          final compositionId = memo.compositionId;
          if (compositionId != null) attachments[memo.id] = compositionId;
        }
        await _db.delete(_db.compositions).go();
        await _db.delete(_db.collections).go();
        await _db.delete(_db.comments).go();
        await _db.delete(_db.practiceSessions).go();
        await _db.delete(_db.feedLikes).go();
        if (contents.settings.isNotEmpty) {
          // The legacy flag stays, or the old app's data would be imported
          // a second time on the next launch.
          await (_db.delete(
            _db.settings,
          )..where((t) => t.key.equals(kLegacyMigratedSetting).not())).go();
        }
      }

      // Collections first: compositions refer to them.
      for (final collection in contents.collections) {
        await _db.into(_db.collections).insertOnConflictUpdate(collection);
      }
      final collectionIds = await _ids(_db.collections, _db.collections.id);
      for (final composition in contents.compositions) {
        final filed =
            composition.collectionId == null || collectionIds.contains(composition.collectionId);
        await _db
            .into(_db.compositions)
            .insertOnConflictUpdate(
              compositionToRow(filed ? composition : composition.copyWith(clearCollection: true)),
            );
      }
      for (final comment in contents.comments) {
        await _db.into(_db.comments).insertOnConflictUpdate(comment);
      }
      for (final session in contents.sessions) {
        await _db.into(_db.practiceSessions).insertOnConflictUpdate(session);
      }
      for (final postId in contents.likes) {
        await _db
            .into(_db.feedLikes)
            .insert(
              FeedLikeRow(postId: postId, likedAt: likedAt),
              mode: InsertMode.insertOrIgnore,
            );
      }
      for (final entry in contents.settings.entries) {
        await _db.writeSetting(entry.key, entry.value);
      }

      if (attachments.isNotEmpty) {
        final compositionIds = await _ids(_db.compositions, _db.compositions.id);
        for (final entry in attachments.entries) {
          if (!compositionIds.contains(entry.value)) continue;
          await (_db.update(_db.voiceMemos)..where((t) => t.id.equals(entry.key))).write(
            VoiceMemosCompanion(compositionId: Value(entry.value)),
          );
        }
      }
    });

    return BackupImportResult(imported: contents.counts, replaced: replace);
  }

  Future<Set<String>> _ids(TableInfo<Table, Object?> table, GeneratedColumn<String> id) async {
    final rows = await (_db.selectOnly(table)..addColumns([id])).get();
    return {for (final row in rows) row.read(id)!};
  }

  static String _iso(DateTime time) => time.toUtc().toIso8601String();

  static DateTime? _date(String? text) => text == null ? null : DateTime.tryParse(text);

  static int _whole(num value) => value.isFinite && value > 0 ? value.round() : 0;

  /// The list stored under [key]; empty when the key is absent.
  static List<Object?> _list(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return const [];
    if (value is! List) {
      throw FormatException('This backup is damaged: "$key" is not a list.');
    }
    return value;
  }

  /// `item[key]` when [item] is a map and the value is a [T], else null.
  static T? _field<T>(Object? item, String key) {
    if (item is! Map) return null;
    final value = item[key];
    return value is T ? value : null;
  }

  static FormatException _damaged(String what, int index) =>
      FormatException('This backup is damaged: $what ${index + 1} cannot be read.');
}

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(ref.watch(databaseProvider)),
);
