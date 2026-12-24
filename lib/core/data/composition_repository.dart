import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../db/composition_mapper.dart';
import '../db/database.dart';
import '../models/composition.dart';
import '../music/instrument.dart';
import '../music/note.dart';
import '../providers.dart';

/// Reads and writes compositions and the collections they are filed in.
class CompositionRepository {
  CompositionRepository(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// All compositions, most recently edited first.
  Stream<List<Composition>> watchAll() {
    final query = _db.select(_db.compositions)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    return query.watch().map((rows) => rows.map(compositionFromRow).toList());
  }

  Stream<Composition?> watch(String id) {
    final query = _db.select(_db.compositions)..where((t) => t.id.equals(id));
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : compositionFromRow(row),
    );
  }

  Future<Composition?> get(String id) async {
    final row = await (_db.select(_db.compositions)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : compositionFromRow(row);
  }

  Future<List<Composition>> getAll() async {
    final rows = await (_db.select(_db.compositions)
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return rows.map(compositionFromRow).toList();
  }

  Future<Composition> create({
    String title = 'Untitled melody',
    String description = '',
    String genre = 'Other',
    int bpm = 120,
    int beatsPerBar = 4,
    int beatUnit = 4,
    Instrument instrument = Instrument.piano,
    List<Note> notes = const [],
    String? coverEmoji,
    String? collectionId,
  }) async {
    final now = _now();
    final composition = Composition(
      id: _uuid.v4(),
      title: title,
      description: description,
      genre: genre,
      bpm: bpm,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      instrument: instrument,
      notes: sortedNotes(notes),
      coverEmoji: coverEmoji ?? kCoverEmojis[now.microsecond % kCoverEmojis.length],
      collectionId: collectionId,
      createdAt: now,
      updatedAt: now,
    );
    await _db.into(_db.compositions).insert(compositionToRow(composition));
    return composition;
  }

  /// Inserts or replaces [composition], stamping it as edited now.
  Future<Composition> save(Composition composition) async {
    final saved = composition.copyWith(
      notes: sortedNotes(composition.notes),
      updatedAt: _now(),
    );
    await _db.into(_db.compositions).insertOnConflictUpdate(compositionToRow(saved));
    return saved;
  }

  /// Inserts [composition] exactly as given (backup restore, link import).
  Future<void> insertRaw(Composition composition) =>
      _db.into(_db.compositions).insertOnConflictUpdate(compositionToRow(composition));

  Future<void> delete(String id) =>
      (_db.delete(_db.compositions)..where((t) => t.id.equals(id))).go();

  /// Copies a composition as a new draft titled "… (copy)".
  Future<Composition?> duplicate(String id) async {
    final source = await get(id);
    if (source == null) return null;
    final now = _now();
    final copy = source.copyWith(
      id: _uuid.v4(),
      title: '${source.title} (copy)',
      status: CompositionStatus.draft,
      playCount: 0,
      likeCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    await _db.into(_db.compositions).insert(compositionToRow(copy));
    return copy;
  }

  /// Saves someone else's composition (a demo post, a shared link) into the
  /// library as a new draft with a fresh id.
  Future<Composition> importCopy(Composition source, {String? title}) async {
    final now = _now();
    final copy = source.copyWith(
      id: _uuid.v4(),
      title: title ?? source.title,
      status: CompositionStatus.draft,
      clearCollection: true,
      playCount: 0,
      likeCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    await _db.into(_db.compositions).insert(compositionToRow(copy));
    return copy;
  }

  Future<void> setStatus(String id, CompositionStatus status) =>
      (_db.update(_db.compositions)..where((t) => t.id.equals(id))).write(
        CompositionsCompanion(status: Value(status.name), updatedAt: Value(_now())),
      );

  Future<void> setCollection(String id, String? collectionId) =>
      (_db.update(_db.compositions)..where((t) => t.id.equals(id))).write(
        CompositionsCompanion(collectionId: Value(collectionId)),
      );

  /// Counts a play. Doesn't touch `updatedAt`, so listening doesn't reorder
  /// the library.
  Future<void> incrementPlayCount(String id) => _db.customUpdate(
    'UPDATE compositions SET play_count = play_count + 1 WHERE id = ?',
    variables: [Variable.withString(id)],
    updates: {_db.compositions},
  );

  // ---- collections ------------------------------------------------------

  Stream<List<CollectionRow>> watchCollections() =>
      (_db.select(_db.collections)..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();

  Future<CollectionRow> createCollection(String name) async {
    final row = CollectionRow(id: _uuid.v4(), name: name.trim(), createdAt: _now());
    await _db.into(_db.collections).insert(row);
    return row;
  }

  Future<void> renameCollection(String id, String name) =>
      (_db.update(_db.collections)..where((t) => t.id.equals(id))).write(
        CollectionsCompanion(name: Value(name.trim())),
      );

  /// Deletes a collection. Its compositions stay in the library, unfiled.
  Future<void> deleteCollection(String id) =>
      (_db.delete(_db.collections)..where((t) => t.id.equals(id))).go();
}

final compositionRepositoryProvider = Provider<CompositionRepository>(
  (ref) => CompositionRepository(ref.watch(databaseProvider)),
);

/// Every composition in the library, most recently edited first.
final compositionsProvider = StreamProvider<List<Composition>>(
  (ref) => ref.watch(compositionRepositoryProvider).watchAll(),
);

/// One composition by id; null once it has been deleted.
final compositionProvider = StreamProvider.family<Composition?, String>(
  (ref, id) => ref.watch(compositionRepositoryProvider).watch(id),
);

final collectionsProvider = StreamProvider<List<CollectionRow>>(
  (ref) => ref.watch(compositionRepositoryProvider).watchCollections(),
);
