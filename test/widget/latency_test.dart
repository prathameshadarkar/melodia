import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/settings/latency_logic.dart';
import 'package:melodia/features/settings/latency_screen.dart';

import '../helpers/test_app.dart';

/// A tap clock the test moves by hand, in step with the fake timers.
class FakeClock {
  int micros = 0;
  int starts = 0;

  ElapsedMicros start() {
    starts++;
    micros = 0;
    return () => micros;
  }
}

Widget latencyApp(TestHarness harness, FakeClock clock) => ProviderScope(
  overrides: [...harness.overrides, latencyClockProvider.overrideWithValue(clock.start)],
  child: MaterialApp(theme: buildTheme(AppThemeMode.dark), home: const LatencyScreen()),
);

AppSettings settingsOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(LatencyScreen))).read(settingsProvider);

/// Moves the fake timers and the tap clock forward to [micros] after Start.
Future<void> advanceTo(WidgetTester tester, FakeClock clock, int micros) async {
  await tester.pump(Duration(microseconds: micros - clock.micros));
  clock.micros = micros;
}

Future<void> pressStart(WidgetTester tester, {String label = 'Start'}) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  // The engine starts, the clicks are scheduled, the pad scrolls into view.
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  // Every test opens its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final clicks = calibrationClickTimes();
  final measured = clicks.sublist(kCalibrationCountIn);

  testWidgets('the manual slider saves, and Reset puts it back to 0', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(latencyApp(harness, FakeClock()));
    await tester.pump();

    expect(find.textContaining('register touches slightly late'), findsOneWidget);
    expect(settingsOf(tester).latencyMs, 0);

    await tester.ensureVisible(find.byType(Slider));
    await tester.pump();
    // The middle of a 0 to 400 ms slider.
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.pump();
    expect(settingsOf(tester).latencyMs, 200);
    expect(find.text('200'), findsOneWidget);

    await tester.pump();
    expect((await harness.db.readAllSettings())['latencyMs'], '200');

    await tester.tap(find.text('Reset to 0'));
    await tester.pump();
    expect(settingsOf(tester).latencyMs, 0);
    await disposeTree(tester, harness);
  });

  testWidgets('tapping 80 ms behind the clicks measures 80 ms, and Save keeps it', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final clock = FakeClock();
    await tester.pumpWidget(latencyApp(harness, clock));
    await tester.pump();

    await pressStart(tester);
    clock.micros = 250000;
    expect(clock.starts, 1);
    // Four plain count-in clicks, then eight accented ones, all scheduled up front.
    final scheduled = harness.engine.log.where((l) => l.startsWith('click')).toList();
    expect(scheduled, [...List.filled(4, 'click'), ...List.filled(8, 'click accent')]);
    expect(find.text('Listen: four clicks to get ready.'), findsOneWidget);

    for (final click in measured) {
      await advanceTo(tester, clock, click + 80000);
      expect(find.text('Tap the pad on every click.'), findsOneWidget);
      await tester.tap(find.text('Tap here'));
      await tester.pump();
    }
    expect(find.text('8 of 8'), findsOneWidget);

    await advanceTo(tester, clock, clicks.last + 700000);
    await tester.pump();
    expect(find.text('Your result'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.textContaining('about 80 ms after the clicks'), findsOneWidget);
    expect(settingsOf(tester).latencyMs, 0, reason: 'nothing is saved until Save is pressed');

    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(settingsOf(tester).latencyMs, 80);
    expect(find.text('Latency saved: 80 ms.'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('too few taps asks to try again and saves nothing', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings(onboarded: true, latencyMs: 40));
    final clock = FakeClock();
    await tester.pumpWidget(latencyApp(harness, clock));
    await tester.pump();

    await pressStart(tester);
    clock.micros = 250000;
    // Only three of the eight clicks get a tap.
    for (final click in measured.take(3)) {
      await advanceTo(tester, clock, click + 60000);
      await tester.tap(find.text('Tap here'));
      await tester.pump();
    }
    await advanceTo(tester, clock, clicks.last + 700000);
    await tester.pump();

    expect(find.textContaining('Not enough taps matched the clicks'), findsOneWidget);
    expect(find.text('That did not work'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(settingsOf(tester).latencyMs, 40);

    // Trying again starts a fresh run.
    await pressStart(tester, label: 'Try again');
    expect(clock.starts, 2);
    expect(find.text('Stop'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.text('Start'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('Stop silences the clicks still to come', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final clock = FakeClock();
    await tester.pumpWidget(latencyApp(harness, clock));
    await tester.pump();

    await pressStart(tester);
    harness.engine.log.clear();
    await tester.ensureVisible(find.text('Stop'));
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await tester.pump();

    expect(harness.engine.log, contains('stopAll'));
    expect(find.text('Start'), findsOneWidget);
    // Nothing is left running: ten seconds later the screen is unchanged.
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Your result'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('leaving mid-run cancels everything that was pending', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final clock = FakeClock();
    await tester.pumpWidget(latencyApp(harness, clock));
    await tester.pump();

    await pressStart(tester);
    harness.engine.log.clear();
    // disposeTree replaces the screen; a timer left behind would fail the test.
    await disposeTree(tester, harness);
    expect(harness.engine.log, contains('stopAll'));
  });

  testWidgets('the pad ignores taps before Start', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final clock = FakeClock();
    await tester.pumpWidget(latencyApp(harness, clock));
    await tester.pump();

    await tester.tap(find.text('Press Start, then tap here'));
    await tester.pump();
    expect(clock.starts, 0);
    expect(find.text('Start'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side and a tablet, while idle and while running', (
    tester,
  ) async {
    for (final size in const [Size(760, 360), Size(1024, 768)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness();
      final clock = FakeClock();
      await tester.pumpWidget(latencyApp(harness, clock));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await pressStart(tester);
      clock.micros = 250000;
      await advanceTo(tester, clock, clicks.last + 700000);
      await tester.pump();
      expect(find.textContaining('Not enough taps'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTree(tester, harness);
    }
  });
}
