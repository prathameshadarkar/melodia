import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio/audio_engine.dart';
import 'audio/transport.dart';
import 'db/database.dart';
import 'settings/app_settings.dart';

/// The app database. Overridden in main() with the on-device database and in
/// tests with an in-memory one.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden'),
);

/// The audio backend. Overridden in main() with the SoLoud engine and in
/// tests with [SilentAudioEngine].
final audioEngineProvider = Provider<AudioEngine>(
  (ref) => throw StateError('audioEngineProvider must be overridden'),
);

/// Settings rows read from the database before the first frame, so the
/// theme and onboarding state are right from the start.
final initialSettingsProvider = Provider<Map<String, String>>((ref) => const {});

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(SettingsController.new);

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() => AppSettings.fromMap(ref.watch(initialSettingsProvider));

  /// Applies [change] and saves whichever rows it altered.
  void update(AppSettings Function(AppSettings s) change) {
    final before = state.toMap();
    final next = change(state);
    state = next;
    final db = ref.read(databaseProvider);
    final after = next.toMap();
    for (final entry in after.entries) {
      if (before[entry.key] != entry.value) {
        unawaited(db.writeSetting(entry.key, entry.value));
      }
    }
  }
}

/// App-wide playback. Starting playback anywhere stops whatever else was
/// playing.
final transportProvider = Provider<Transport>((ref) {
  final transport = Transport(ref.watch(audioEngineProvider));
  ref.onDispose(transport.dispose);
  return transport;
});

/// A sentence to show the user when the audio device could not be opened,
/// or null while sound works. Without this, a failed start would just be a
/// silent app.
final audioProblemProvider = NotifierProvider<AudioProblem, String?>(AudioProblem.new);

class AudioProblem extends Notifier<String?> {
  @override
  String? build() => null;

  void report(String message) => state = message;

  void clear() => state = null;
}
