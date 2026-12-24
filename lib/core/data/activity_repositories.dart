import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../providers.dart';

const _uuid = Uuid();

/// Comments on your compositions and on demo feed posts. Stored on this
/// device only: there is no server.
class CommentRepository {
  CommentRepository(this._db);

  final AppDatabase _db;

  /// Comments for one composition or feed post, oldest first.
  Stream<List<CommentRow>> watch(String targetId) =>
      (_db.select(_db.comments)
            ..where((t) => t.targetId.equals(targetId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch();

  /// Number of stored comments per target id.
  Stream<Map<String, int>> watchCounts() {
    final count = _db.comments.id.count();
    final query = _db.selectOnly(_db.comments)
      ..addColumns([_db.comments.targetId, count])
      ..groupBy([_db.comments.targetId]);
    return query.watch().map(
      (rows) => {for (final r in rows) r.read(_db.comments.targetId)!: r.read(count) ?? 0},
    );
  }

  Future<CommentRow> add({
    required String targetId,
    required String author,
    required String body,
    DateTime? at,
  }) async {
    final row = CommentRow(
      id: _uuid.v4(),
      targetId: targetId,
      author: author,
      body: body.trim(),
      createdAt: at ?? DateTime.now(),
    );
    await _db.into(_db.comments).insert(row);
    return row;
  }

  Future<void> delete(String id) => (_db.delete(_db.comments)..where((t) => t.id.equals(id))).go();
}

/// Voice memos: the audio files live in `<documents>/memos/`, and each has a
/// row here with its title, length and (optionally) the composition it is
/// attached to.
class MemoRepository {
  MemoRepository(this._db, {Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final AppDatabase _db;
  final Future<Directory> Function() _directory;

  static Future<Directory> _defaultDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'memos'));
  }

  /// The folder memo files are kept in (created if missing).
  Future<Directory> directory() async {
    final dir = await _directory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Absolute path of a memo's audio file.
  Future<String> pathFor(VoiceMemoRow memo) async =>
      p.join((await directory()).path, memo.fileName);

  /// A path for a new recording, with a unique file name.
  Future<String> newRecordingPath({String extension = 'wav'}) async =>
      p.join((await directory()).path, 'memo-${_uuid.v4()}.$extension');

  /// All memos, newest first.
  Stream<List<VoiceMemoRow>> watchAll() =>
      (_db.select(_db.voiceMemos)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch();

  /// Memos attached to one composition, newest first.
  Stream<List<VoiceMemoRow>> watchFor(String compositionId) =>
      (_db.select(_db.voiceMemos)
            ..where((t) => t.compositionId.equals(compositionId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  /// Memos attached to one composition, read once.
  Future<List<VoiceMemoRow>> getFor(String compositionId) =>
      (_db.select(_db.voiceMemos)..where((t) => t.compositionId.equals(compositionId))).get();

  /// Records a finished recording at [filePath] (inside [directory]).
  Future<VoiceMemoRow> add({
    required String title,
    required String filePath,
    required int durationMs,
    String? compositionId,
  }) async {
    final row = VoiceMemoRow(
      id: _uuid.v4(),
      title: title,
      fileName: p.basename(filePath),
      durationMs: durationMs,
      compositionId: compositionId,
      createdAt: DateTime.now(),
    );
    await _db.into(_db.voiceMemos).insert(row);
    return row;
  }

  Future<void> rename(String id, String title) => (_db.update(
    _db.voiceMemos,
  )..where((t) => t.id.equals(id))).write(VoiceMemosCompanion(title: Value(title.trim())));

  /// Attaches a memo to a composition, or detaches it with null.
  Future<void> attach(String id, String? compositionId) => (_db.update(
    _db.voiceMemos,
  )..where((t) => t.id.equals(id))).write(VoiceMemosCompanion(compositionId: Value(compositionId)));

  /// Deletes the memo and its audio file.
  Future<void> delete(VoiceMemoRow memo) async {
    await (_db.delete(_db.voiceMemos)..where((t) => t.id.equals(memo.id))).go();
    final file = File(await pathFor(memo));
    if (await file.exists()) await file.delete();
  }
}

/// What kind of activity a logged session was.
enum SessionKind {
  practice('Practice'),
  ear('Ear training'),
  compose('Composing');

  const SessionKind(this.label);

  final String label;

  static SessionKind byName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => SessionKind.practice);
}

/// The log behind Stats and streaks.
class SessionRepository {
  SessionRepository(this._db);

  final AppDatabase _db;

  /// Logs one sitting. Sittings shorter than five seconds are ignored.
  /// Callers only log sittings in which something was played or answered:
  /// opening a screen and looking at it isn't practice.
  Future<void> log({
    required SessionKind kind,
    required DateTime startedAt,
    required int durationSeconds,
    String label = '',
    int notesPlayed = 0,
    double? accuracy,
  }) async {
    if (durationSeconds < 5) return;
    await _db
        .into(_db.practiceSessions)
        .insert(
          PracticeSessionRow(
            id: _uuid.v4(),
            kind: kind.name,
            label: label,
            startedAt: startedAt,
            durationSeconds: durationSeconds,
            notesPlayed: notesPlayed,
            accuracy: accuracy?.clamp(0.0, 1.0),
          ),
        );
  }

  /// All sessions, newest first.
  Stream<List<PracticeSessionRow>> watchAll() =>
      (_db.select(_db.practiceSessions)..orderBy([(t) => OrderingTerm.desc(t.startedAt)])).watch();
}

/// Likes on demo feed posts.
class FeedLikeRepository {
  FeedLikeRepository(this._db);

  final AppDatabase _db;

  Stream<Set<String>> watchLiked() =>
      _db.select(_db.feedLikes).watch().map((rows) => {for (final r in rows) r.postId});

  /// Likes the post if it isn't liked, unlikes it if it is.
  Future<void> toggle(String postId) async {
    final existing = await (_db.select(
      _db.feedLikes,
    )..where((t) => t.postId.equals(postId))).getSingleOrNull();
    if (existing == null) {
      await _db.into(_db.feedLikes).insert(FeedLikeRow(postId: postId, likedAt: DateTime.now()));
    } else {
      await (_db.delete(_db.feedLikes)..where((t) => t.postId.equals(postId))).go();
    }
  }
}

final commentRepositoryProvider = Provider<CommentRepository>(
  (ref) => CommentRepository(ref.watch(databaseProvider)),
);

/// Comments for one composition or post id, oldest first.
final commentsProvider = StreamProvider.family<List<CommentRow>, String>(
  (ref, targetId) => ref.watch(commentRepositoryProvider).watch(targetId),
);

/// Stored comment counts by target id.
final commentCountsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(commentRepositoryProvider).watchCounts(),
);

final memoRepositoryProvider = Provider<MemoRepository>(
  (ref) => MemoRepository(ref.watch(databaseProvider)),
);

final memosProvider = StreamProvider<List<VoiceMemoRow>>(
  (ref) => ref.watch(memoRepositoryProvider).watchAll(),
);

final memosForProvider = StreamProvider.family<List<VoiceMemoRow>, String>(
  (ref, compositionId) => ref.watch(memoRepositoryProvider).watchFor(compositionId),
);

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => SessionRepository(ref.watch(databaseProvider)),
);

final sessionsProvider = StreamProvider<List<PracticeSessionRow>>(
  (ref) => ref.watch(sessionRepositoryProvider).watchAll(),
);

final feedLikeRepositoryProvider = Provider<FeedLikeRepository>(
  (ref) => FeedLikeRepository(ref.watch(databaseProvider)),
);

final likedPostsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(feedLikeRepositoryProvider).watchLiked(),
);
