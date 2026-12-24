import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/audio/audio_engine.dart';
import 'core/audio/soloud_engine.dart';
import 'core/db/database.dart';
import 'core/db/legacy_migration.dart';
import 'core/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerLicenses();
  runApp(await bootstrap());
}

/// Opens the database, imports data from the original app, reads settings,
/// and returns the app wrapped with its real dependencies.
///
/// Integration tests pass their own [database] and [engine].
Future<Widget> bootstrap({AppDatabase? database, AudioEngine? engine}) async {
  final db = database ?? AppDatabase.onDevice();
  try {
    final prefs = await SharedPreferences.getInstance();
    final result = await migrateLegacyCompositions(db: db, prefs: prefs);
    if (result.ran) {
      debugPrint(
        'Melodia: imported ${result.imported} composition(s) from the '
        'original app (${result.skipped} unreadable).',
      );
    }
  } catch (e) {
    // Never block startup on the import; it runs again next launch.
    debugPrint('Melodia: legacy import failed: $e');
  }
  final settings = await db.readAllSettings();

  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      audioEngineProvider.overrideWithValue(engine ?? SoloudAudioEngine()),
      initialSettingsProvider.overrideWithValue(settings),
    ],
    child: const MelodiaApp(),
  );
}

void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    final inter = await rootBundle.loadString('assets/fonts/OFL-Inter.txt');
    yield LicenseEntryWithLineBreaks(['Inter (font)'], inter);
    final serif = await rootBundle.loadString('assets/fonts/OFL-DMSerifDisplay.txt');
    yield LicenseEntryWithLineBreaks(['DM Serif Display (font)'], serif);
    final bravura = await rootBundle.loadString('assets/fonts/OFL-Bravura.txt');
    yield LicenseEntryWithLineBreaks(['Bravura (music font)'], bravura);
  });
}
