// End-to-end test on a real device: create a melody, record it on the
// on-screen piano with the real audio engine, play it back, and check that
// it was saved.
//
// Run it with tool/integration_test.sh, never with `flutter test` directly:
// Flutter stops and by default uninstalls the app a device test ran in,
// which would delete the real app's data. The script builds this test as a
// separate app (com.example.melodia.itest), runs it with --no-uninstall, and
// removes only that test app afterwards. The test itself uses an in-memory
// database, so it writes nothing to disk.
import 'dart:ui' show AppLifecycleState;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:melodia/app.dart';
import 'package:melodia/core/db/composition_mapper.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Each test opens its own in-memory database on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('create, record, play and save a melody', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    // Skip onboarding and the count-in so the test goes straight to playing.
    await db.writeSetting('onboarded', 'true');
    await db.writeSetting('countIn', 'false');
    await db.writeSetting('recordMetronome', 'false');

    await tester.pumpWidget(await app.bootstrap(database: db));
    await tester.pump(const Duration(milliseconds: 500));

    // The real engine: wait for the device to open and the piano to load.
    final container = ProviderScope.containerOf(tester.element(find.byType(MelodiaApp)));
    final engine = container.read(audioEngineProvider);
    for (var i = 0; i < 100 && (!engine.isReady || engine.loadState.value.loading); i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(engine.isReady, isTrue, reason: 'audio device opened');
    expect(engine.loadState.value.loading, isFalse, reason: 'piano samples loaded');
    expect(engine.loadState.value.error, isNull);

    // Create.
    expect(find.text('Library'), findsWidgets);
    await tester.tap(find.text('New melody'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(PianoKeyboard), findsOneWidget);
    expect(find.text('Untitled melody'), findsOneWidget);

    // Record three notes of different lengths.
    await tester.tap(find.byTooltip('Record'));
    await tester.pump(const Duration(milliseconds: 600));
    final keys = tester.getRect(find.byType(PianoKeyboard));
    var voicesWhileHeld = 0;
    for (final (x, holdMs) in [(40.0, 300), (140.0, 600), (240.0, 900)]) {
      final finger = await tester.startGesture(keys.bottomLeft + Offset(x, -24));
      await tester.pump(Duration(milliseconds: holdMs));
      if (SoLoud.instance.getActiveVoiceCount() > voicesWhileHeld) {
        voicesWhileHeld = SoLoud.instance.getActiveVoiceCount();
      }
      await finger.up();
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(voicesWhileHeld, greaterThan(0), reason: 'the mixer had sounding voices');

    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Recorded 3 notes'), findsOneWidget);

    // Save: the composition is in the database with what was played.
    await tester.pump(const Duration(seconds: 1));
    var rows = await db.select(db.compositions).get();
    expect(rows.length, 1);
    final saved = compositionFromRow(rows.single);
    expect(saved.notes.length, 3);
    final starts = saved.notes.map((n) => n.start).toList();
    expect(starts, [...starts]..sort(), reason: 'notes are in the order played');
    final lengths = saved.notes.map((n) => n.duration).toList();
    // 300, 600 and 900 ms at 120 bpm: about 0.6, 1.2 and 1.8 beats.
    expect(lengths[0], inInclusiveRange(0.4, 0.95));
    expect(lengths[1], inInclusiveRange(1.0, 1.55));
    expect(lengths[2], inInclusiveRange(1.6, 2.2));
    expect(saved.notes.map((n) => n.pitch).toSet().length, 3);

    // Play: stays in the playing state until the piece ends, then returns.
    await tester.tap(find.byTooltip('Play'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Stop'), findsOneWidget);
    // The first note was recorded a little way in, so listen for the whole
    // piece rather than at one instant.
    var voicesWhilePlaying = 0;
    final total = saved.duration.inMilliseconds + 1200;
    for (var waited = 300; waited < total; waited += 100) {
      await tester.pump(const Duration(milliseconds: 100));
      final active = SoLoud.instance.getActiveVoiceCount();
      if (active > voicesWhilePlaying) voicesWhilePlaying = active;
    }
    expect(voicesWhilePlaying, greaterThan(0), reason: 'scheduled notes reached the mixer');
    expect(find.byTooltip('Play'), findsOneWidget);

    // Back in the library the new draft is listed.
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Untitled melody'), findsOneWidget);
    rows = await db.select(db.compositions).get();
    expect(rows.single.noteCount, 3);
  });

  testWidgets('the audio device closes in the background and comes back', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.writeSetting('onboarded', 'true');
    await tester.pumpWidget(await app.bootstrap(database: db));
    await tester.pump(const Duration(milliseconds: 500));
    final container = ProviderScope.containerOf(tester.element(find.byType(MelodiaApp)));
    final engine = container.read(audioEngineProvider);

    Future<void> untilLoaded() async {
      for (var i = 0; i < 100 && (!engine.isReady || engine.loadState.value.loading); i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await untilLoaded();
    expect(engine.isReady, isTrue);

    // Leave the app. After the grace period the engine lets the device go.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    // No frames are drawn while the app is paused, so wait on the clock
    // rather than on a frame.
    await tester.binding.delayed(const Duration(seconds: 14));
    expect(engine.isReady, isFalse, reason: 'device closed while in the background');

    // Come back: it reopens and reloads the instrument, and notes sound.
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(milliseconds: 300));
    await untilLoaded();
    expect(engine.isReady, isTrue);
    expect(engine.loadState.value.error, isNull);
    final voice = engine.noteOn(60);
    await tester.pump(const Duration(milliseconds: 300));
    expect(voice, greaterThan(0));
    expect(SoLoud.instance.getActiveVoiceCount(), greaterThan(0));
    engine.noteOff(voice);
    await tester.pump(const Duration(milliseconds: 400));

    // A short trip away (under the grace period) keeps the device open.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.binding.delayed(const Duration(seconds: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 12));
    expect(engine.isReady, isTrue, reason: 'returning cancels the pending close');
  });
}
