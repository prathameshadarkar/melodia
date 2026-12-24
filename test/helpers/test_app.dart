import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/audio/audio_engine.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';

/// Everything a widget test needs in place of the real device: an in-memory
/// database and an audio engine that records calls instead of making sound.
class TestHarness {
  TestHarness({this.settings = const AppSettings(onboarded: true)})
    : db = AppDatabase(NativeDatabase.memory()),
      engine = SilentAudioEngine();

  final AppDatabase db;
  final SilentAudioEngine engine;

  /// Settings the app starts with.
  final AppSettings settings;

  /// Provider overrides for a ProviderScope or ProviderContainer.
  List<Override> get overrides => [
    databaseProvider.overrideWithValue(db),
    audioEngineProvider.overrideWithValue(engine),
    initialSettingsProvider.overrideWithValue(settings.toMap()),
  ];

  /// Wraps [child] with providers, the Melodia theme and a Navigator.
  Widget wrap(Widget child, {AppThemeMode theme = AppThemeMode.dark}) => ProviderScope(
    overrides: overrides,
    child: MaterialApp(theme: buildTheme(theme), home: child),
  );

  Future<void> dispose() => db.close();
}

/// A phone-sized surface (Galaxy S10 portrait in logical pixels), restored
/// when the test ends.
void usePhoneScreen(WidgetTester tester, {Size size = const Size(360, 760)}) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Disposes the widget tree and lets drift's stream-cleanup timers fire, so
/// a test doesn't end with timers pending. Call at the end of every widget
/// test that used a [TestHarness].
Future<void> disposeTree(WidgetTester tester, TestHarness harness) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 10));
  await harness.dispose();
}
