import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/composition.dart';
import 'composition_mapper.dart';
import 'database.dart';

/// SharedPreferences key the original app stored its compositions under
/// (a JSON array of compositions).
const String kLegacyCompositionsKey = 'melodia_compositions';

/// Settings key recording that the import has run.
const String kLegacyMigratedSetting = 'legacy_prefs_migrated';

class LegacyMigrationResult {
  const LegacyMigrationResult({
    required this.ran,
    this.imported = 0,
    this.skipped = 0,
  });

  /// False when the import had already run on an earlier launch.
  final bool ran;

  /// Compositions copied into the database.
  final int imported;

  /// Entries that could not be read (no id, not an object, …).
  final int skipped;
}

/// Copies compositions saved by the original app into the database.
///
/// Runs once: a settings flag stops it repeating, and inserts ignore ids that
/// already exist, so running it twice can never duplicate or overwrite
/// anything. The SharedPreferences entry is left in place as a backup.
Future<LegacyMigrationResult> migrateLegacyCompositions({
  required AppDatabase db,
  required SharedPreferences prefs,
  DateTime? now,
}) async {
  if (await db.readSetting(kLegacyMigratedSetting) != null) {
    return const LegacyMigrationResult(ran: false);
  }

  var imported = 0, skipped = 0;
  final raw = prefs.getString(kLegacyCompositionsKey);
  if (raw != null && raw.isNotEmpty) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      decoded = null;
    }
    if (decoded is List) {
      final compositions = <Composition>[];
      for (final item in decoded) {
        final c = Composition.fromLegacyJson(item, now: now);
        if (c == null) {
          skipped++;
        } else {
          compositions.add(c);
        }
      }
      await db.transaction(() async {
        final idColumn = db.compositions.id;
        final existing = await (db.selectOnly(db.compositions)..addColumns([idColumn]))
            .map((row) => row.read(idColumn)!)
            .get();
        final seen = existing.toSet();
        for (final c in compositions) {
          // Skip ids already in the database (and duplicates in the old
          // data) rather than overwrite anything.
          if (!seen.add(c.id)) continue;
          await db.into(db.compositions).insert(compositionToRow(c));
          imported++;
        }
        await db.writeSetting(kLegacyMigratedSetting, 'imported:$imported');
      });
      return LegacyMigrationResult(ran: true, imported: imported, skipped: skipped);
    }
    // Present but unreadable: record that, keep the original untouched.
    skipped = 1;
  }

  await db.writeSetting(kLegacyMigratedSetting, 'imported:0');
  return LegacyMigrationResult(ran: true, imported: imported, skipped: skipped);
}
