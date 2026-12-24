import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// A composition. Notes are stored as a JSON array in [notesJson]: a melody
/// is always read and written as a whole, so a notes table would only add
/// joins. [noteCount] and [lengthBeats] are kept alongside for list screens.
@DataClassName('CompositionRow')
class Compositions extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get genre => text().withDefault(const Constant('Other'))();
  IntColumn get bpm => integer().withDefault(const Constant(120))();
  IntColumn get beatsPerBar => integer().withDefault(const Constant(4))();
  IntColumn get beatUnit => integer().withDefault(const Constant(4))();
  TextColumn get instrument => text().withDefault(const Constant('piano'))();
  IntColumn get keyRoot => integer().nullable()();
  TextColumn get scale => text().nullable()();
  TextColumn get notesJson => text().withDefault(const Constant('[]'))();
  IntColumn get noteCount => integer().withDefault(const Constant(0))();
  RealColumn get lengthBeats => real().withDefault(const Constant(0))();

  /// draft | published | archived
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get collectionId => text().nullable().references(
    Collections,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get coverEmoji => text().withDefault(const Constant('🎵'))();
  IntColumn get playCount => integer().withDefault(const Constant(0))();
  IntColumn get likeCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CollectionRow')
class Collections extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A comment on one of your compositions or on a demo feed post.
/// [targetId] is the composition id or the feed post id.
@DataClassName('CommentRow')
class Comments extends Table {
  TextColumn get id => text()();
  TextColumn get targetId => text()();
  TextColumn get author => text()();
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A recorded voice memo. [fileName] is relative to the app's memos folder,
/// so backups and OS-level app moves don't break the path.
@DataClassName('VoiceMemoRow')
class VoiceMemos extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get fileName => text()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  TextColumn get compositionId => text().nullable().references(
    Compositions,
    #id,
    onDelete: KeyAction.setNull,
  )();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One sitting of practice, ear training or composing. Feeds the stats and
/// streak screens.
@DataClassName('PracticeSessionRow')
class PracticeSessions extends Table {
  TextColumn get id => text()();

  /// practice | ear | compose
  TextColumn get kind => text()();
  TextColumn get label => text().withDefault(const Constant(''))();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get durationSeconds => integer().withDefault(const Constant(0))();
  IntColumn get notesPlayed => integer().withDefault(const Constant(0))();

  /// 0..1, where the session was scored.
  RealColumn get accuracy => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Key/value settings (theme, defaults, profile, onboarding state, …).
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Demo feed posts you have liked.
@DataClassName('FeedLikeRow')
class FeedLikes extends Table {
  TextColumn get postId => text()();
  DateTimeColumn get likedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {postId};
}

@DriftDatabase(
  tables: [
    Compositions,
    Collections,
    Comments,
    VoiceMemos,
    PracticeSessions,
    Settings,
    FeedLikes,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Pass an executor directly in tests (`NativeDatabase.memory()`).
  AppDatabase(super.e);

  /// The on-device database: `melodia.sqlite` in the app documents folder.
  AppDatabase.onDevice() : super(driftDatabase(name: 'melodia'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // Schema changes go here, one step per version, e.g.
      //   if (from < 2) await m.addColumn(compositions, compositions.swing);
      // Data from the original app (SharedPreferences JSON) is imported
      // separately, by legacy_migration.dart.
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  // ---- settings helpers -------------------------------------------------

  Future<Map<String, String>> readAllSettings() async {
    final rows = await select(settings).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<String?> readSetting(String key) async {
    final row = await (select(settings)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> writeSetting(String key, String value) => into(settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  Future<void> deleteSetting(String key) =>
      (delete(settings)..where((t) => t.key.equals(key))).go();
}
