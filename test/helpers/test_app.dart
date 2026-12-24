import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/audio/audio_engine.dart';
import 'package:melodia/core/audio/transport.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';

/// Everything a widget test needs in place of the real device: an in-memory
/// database and an audio engine that records calls instead of making sound.
class TestHarness {
  TestHarness({this.settings = const AppSettings(onboarded: true), this.clock})
    : db = AppDatabase(NativeDatabase.memory()),
      engine = SilentAudioEngine(
        clock: clock == null ? null : () => Duration(microseconds: clock.micros),
      );

  final AppDatabase db;
  final SilentAudioEngine engine;

  /// Settings the app starts with.
  final AppSettings settings;

  /// When given, playback time follows this clock instead of real time, so
  /// a test can move through a piece with [elapse].
  final TestClock? clock;

  /// Provider overrides for a ProviderScope or ProviderContainer.
  List<Override> get overrides => [
    databaseProvider.overrideWithValue(db),
    audioEngineProvider.overrideWithValue(engine),
    initialSettingsProvider.overrideWithValue(settings.toMap()),
    if (clock case final clock?)
      transportProvider.overrideWith((ref) {
        final transport = Transport(
          ref.watch(audioEngineProvider),
          clockMicros: () => clock.micros,
        );
        ref.onDispose(transport.dispose);
        return transport;
      }),
  ];

  /// Wraps [child] with providers, the Melodia theme and a Navigator.
  Widget wrap(Widget child, {AppThemeMode theme = AppThemeMode.standard}) => ProviderScope(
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

/// A clock a test moves by hand. Pass it to [TestHarness] to control
/// playback time.
class TestClock {
  int micros = 0;

  void advance(Duration d) => micros += d.inMicroseconds;
}

/// Moves [clock] forward by [duration] in small steps, pumping a frame at
/// each, the way time passes in the running app.
Future<void> elapse(
  WidgetTester tester,
  TestClock clock,
  Duration duration, {
  Duration step = const Duration(milliseconds: 20),
}) async {
  var remaining = duration;
  while (remaining > Duration.zero) {
    final d = remaining < step ? remaining : step;
    clock.advance(d);
    await tester.pump(d);
    remaining -= d;
  }
}

/// The app under a real GoRouter, for screens that navigate. Give it the
/// routes the test needs; use [stubRoute] for destinations that only have to
/// exist.
Widget routedApp(
  TestHarness harness, {
  required String initialLocation,
  required List<RouteBase> routes,
  List<Override> extraOverrides = const [],
  AppThemeMode theme = AppThemeMode.standard,
}) => ProviderScope(
  overrides: [...harness.overrides, ...extraOverrides],
  child: MaterialApp.router(
    theme: buildTheme(theme),
    routerConfig: GoRouter(initialLocation: initialLocation, routes: routes),
  ),
);

/// A destination that just shows where it is: `route:/settings`.
GoRoute stubRoute(String path) => GoRoute(
  path: path,
  builder: (context, state) => Scaffold(body: Center(child: Text('route:${state.uri}'))),
);
