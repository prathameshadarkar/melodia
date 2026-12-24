import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/audio/transport.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/metronome/metronome_screen.dart';

import '../helpers/test_app.dart';

Transport transportOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MetronomeScreen))).read(transportProvider);

int clicks(TestHarness harness) => harness.engine.log.where((l) => l.startsWith('click')).length;

void main() {
  // Every test opens its own in-memory database; that is intended.
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('start clicks with beat 1 accented, stop silences it', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings(onboarded: true, defaultBpm: 96));
    await tester.pumpWidget(harness.wrap(const MetronomeScreen()));
    await tester.pump();

    // Starts from the default tempo, written with its marking, in 4/4.
    expect(find.text('96'), findsOneWidget);
    expect(find.text('Andante'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('4 4 time, 4 beats in a bar')), findsOneWidget);

    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(harness.engine.log, contains('click accent'));
    expect(transportOf(tester).isPlayingId('metronome'), isTrue);
    expect(find.text('Stop'), findsOneWidget);

    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(harness.engine.log.last, 'stopAll');
    expect(transportOf(tester).isPlaying, isFalse);
    expect(find.text('Start'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(MetronomeScreen)));
    expect(container.read(settingsProvider).defaultBpm, 96, reason: 'the default is untouched');
    await disposeTree(tester, harness);
  });

  testWidgets('buttons, presets and the tap pad set the tempo', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const MetronomeScreen()));
    await tester.pump();
    expect(find.text('120'), findsOneWidget);

    await tester.tap(find.byTooltip('Increase tempo'));
    await tester.pump();
    expect(find.text('121'), findsOneWidget);

    await tester.tap(find.byTooltip('Decrease tempo'));
    await tester.tap(find.byTooltip('Decrease tempo'));
    await tester.pump();
    expect(find.text('119'), findsOneWidget);
    expect(find.text('Allegretto'), findsOneWidget);

    // The presets are a row that scrolls sideways.
    await tester.ensureVisible(find.byTooltip('Set the tempo to 66', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.byTooltip('Set the tempo to 66'));
    await tester.pump();
    expect(find.text('66'), findsOneWidget);
    expect(find.text('Adagio'), findsOneWidget);

    // Two taps a moment apart are far faster than the top of the range.
    await tester.ensureVisible(find.text('Tap tempo'));
    await tester.pump();
    await tester.tap(find.text('Tap tempo'));
    await tester.pump();
    expect(find.text('Tap again'), findsOneWidget);
    expect(find.text('66'), findsOneWidget, reason: 'one tap is not a tempo');
    await tester.tap(find.text('Tap tempo'));
    await tester.pump();
    expect(find.text('300'), findsOneWidget);
    expect(find.text('Presto'), findsOneWidget);

    // The hint goes back once the taps stop.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Tap here in time with the music'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('changing tempo or time signature while running restarts the click', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const MetronomeScreen()));
    await tester.pump();

    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(clicks(harness), 1);

    await tester.tap(find.byTooltip('Increase tempo'));
    await tester.pump();
    expect(harness.engine.log, ['click accent', 'stopAll', 'click accent']);

    await tester.tap(find.text('6/8'));
    await tester.pump();
    expect(harness.engine.log.where((l) => l == 'stopAll').length, 2);
    expect(clicks(harness), 3);
    expect(find.bySemanticsLabel(RegExp('6 8 time, 6 beats in a bar')), findsOneWidget);
    expect(transportOf(tester).isPlayingId('metronome'), isTrue);

    // Choosing what is already selected changes nothing.
    await tester.tap(find.text('6/8'));
    await tester.pump();
    expect(clicks(harness), 3);

    // Dragging the slider restarts once, when the drag ends.
    final before = harness.engine.log.length;
    final gesture = await tester.startGesture(tester.getCenter(find.byType(Slider)));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(harness.engine.log.length, before, reason: 'no restart on every slider tick');
    await gesture.up();
    await tester.pump();
    expect(harness.engine.log.sublist(before), ['stopAll', 'click accent']);

    transportOf(tester).stop();
    await disposeTree(tester, harness);
  });

  testWidgets('with a composition it starts from its tempo and saves changes back', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings(onboarded: true, defaultBpm: 150));
    final repository = CompositionRepository(harness.db);
    const notes = [Note(pitch: 60, start: 0, duration: 1)];
    final composition = (await tester.runAsync(
      () => repository.create(title: 'Harbour lights', bpm: 84, beatsPerBar: 3, notes: notes),
    ))!;
    Future<Composition> stored() async =>
        (await tester.runAsync(() => repository.get(composition.id)))!;

    await tester.pumpWidget(harness.wrap(MetronomeScreen(compositionId: composition.id)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('84'), findsOneWidget, reason: "the composition's tempo, not the default");
    expect(find.text('Andante'), findsOneWidget);
    expect(find.text('Harbour lights'), findsOneWidget, reason: 'title under the app bar title');
    expect(find.textContaining('Changes are saved to Harbour lights'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('3 4 time, 3 beats in a bar')), findsOneWidget);

    await tester.tap(find.byTooltip('Increase tempo'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    var saved = await stored();
    expect(saved.bpm, 85);
    expect(saved.timeSignature, '3/4');
    expect(saved.notes, notes, reason: 'the notes are left alone');

    await tester.tap(find.text('6/8'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    saved = await stored();
    expect(saved.timeSignature, '6/8');
    expect(saved.bpm, 85);

    // A slider drag saves once, with the value it ended on.
    final gesture = await tester.startGesture(tester.getCenter(find.byType(Slider)));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect((await stored()).bpm, 85, reason: 'nothing is saved mid-drag');
    await gesture.up();
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    saved = await stored();
    expect(saved.bpm, isNot(85));
    expect(find.text('${saved.bpm}'), findsOneWidget, reason: 'what is shown is what was saved');

    final container = ProviderScope.containerOf(tester.element(find.byType(MetronomeScreen)));
    expect(container.read(settingsProvider).defaultBpm, 150);
    await disposeTree(tester, harness);
  });

  testWidgets('a composition with an unlisted time signature still shows it', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repository = CompositionRepository(harness.db);
    final composition = (await tester.runAsync(
      () => repository.create(title: 'Odd one', beatsPerBar: 5, beatUnit: 8),
    ))!;

    await tester.pumpWidget(harness.wrap(MetronomeScreen(compositionId: composition.id)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('5/8'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('5 8 time, 5 beats in a bar')), findsOneWidget);

    // It stays on offer after another signature is tried.
    await tester.tap(find.text('3/4'));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('3 4 time, 3 beats in a bar')), findsOneWidget);
    await tester.tap(find.text('5/8'));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('5 8 time, 5 beats in a bar')), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    final saved = (await tester.runAsync(() => repository.get(composition.id)))!;
    expect(saved.timeSignature, '5/8');
    await disposeTree(tester, harness);
  });

  testWidgets('a deleted composition is explained, not shown as a blank metronome', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const MetronomeScreen(compositionId: 'gone')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('Composition not found'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('leaving the screen stops the click', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(
      harness.wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => const MetronomeScreen())),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start'));
    await tester.pump();
    final transport = transportOf(tester);
    expect(transport.isPlayingId('metronome'), isTrue);

    await tester.pageBack();
    await tester.pump();
    expect(transport.isPlaying, isFalse);
    expect(harness.engine.log.last, 'stopAll');
    await tester.pumpAndSettle();
    expect(find.byType(MetronomeScreen), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side in the light theme, twelve beats and all', (tester) async {
    usePhoneScreen(tester, size: const Size(760, 360));
    final harness = TestHarness(settings: const AppSettings(onboarded: true, reduceMotion: true));
    await tester.pumpWidget(
      harness.wrap(
        const MediaQuery(
          data: MediaQueryData(size: Size(760, 360), disableAnimations: true),
          child: MetronomeScreen(),
        ),
        theme: AppThemeMode.light,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('12/8', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('12/8'));
    await tester.pump();
    // The beat and the Start button stay put while the controls scroll.
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel(RegExp('12 8 time, 12 beats in a bar')), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    transportOf(tester).stop();
    await disposeTree(tester, harness);
  });
}
