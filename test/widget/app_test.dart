import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/app.dart';
import 'package:melodia/core/audio/audio_engine.dart';
import 'package:melodia/core/audio/transport.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/settings/app_settings.dart';

import '../helpers/test_app.dart';

/// An engine whose device can't be opened until [fail] is cleared.
class _FlakyEngine extends SilentAudioEngine {
  bool fail = true;
  int attempts = 0;

  @override
  Future<void> init() async {
    attempts++;
    if (fail) throw StateError('no audio device');
    await super.init();
  }
}

void main() {
  // The whole app, with the harness's database and settings and the given
  // audio engine.
  Widget app(TestHarness harness, AudioEngine engine) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(harness.db),
      initialSettingsProvider.overrideWithValue(harness.settings.toMap()),
      audioEngineProvider.overrideWithValue(engine),
    ],
    child: const MelodiaApp(),
  );

  testWidgets('first launch goes to onboarding, later launches to the library', (tester) async {
    usePhoneScreen(tester);
    var harness = TestHarness(settings: const AppSettings());
    await tester.pumpWidget(app(harness, harness.engine));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('How well do you play?'), findsOneWidget);
    await disposeTree(tester, harness);

    harness = TestHarness();
    await tester.pumpWidget(app(harness, harness.engine));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Library'), findsWidgets);
    expect(find.text('How well do you play?'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('if sound cannot start the app says so and can try again', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    final engine = _FlakyEngine();
    await tester.pumpWidget(app(harness, engine));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Sound could not start, so Melodia is silent for now.'), findsOneWidget);
    // The app itself still works.
    expect(find.text('Library'), findsWidgets);
    // Screen readers can reach the message and the button, not just eyes.
    expect(find.semantics.byLabel(RegExp('Sound could not start')), findsOne);
    expect(find.semantics.byLabel('Try again'), findsOne);

    engine.fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.attempts, 2);
    expect(find.text('Sound could not start, so Melodia is silent for now.'), findsNothing);
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('going to the background stops playback and releases the audio device', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(app(harness, harness.engine));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(tester.element(find.byType(MelodiaApp)));
    final transport = container.read(transportProvider);
    transport.play(id: 'x', notes: const [Note(pitch: 60, start: 0, duration: 60)], bpm: 60);
    await tester.pump();
    expect(transport.isPlaying, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(transport.isPlaying, isFalse);
    expect(harness.engine.log, containsAllInOrder(['stopAll', 'suspend']));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(harness.engine.log.last, 'resume');
    await disposeTree(tester, harness);
  });

  testWidgets('stopping playback while a screen closes does not disturb listeners', (tester) async {
    // A screen that stops the transport from dispose(), above a widget that
    // rebuilds whenever the transport changes.
    final harness = TestHarness(clock: TestClock());
    late Transport transport;
    var builds = 0;
    final show = ValueNotifier(true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: harness.overrides,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              transport = ref.watch(transportProvider);
              return Column(
                children: [
                  ListenableBuilder(
                    listenable: transport,
                    builder: (context, _) {
                      builds++;
                      return Text(transport.isPlaying ? 'playing' : 'stopped');
                    },
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: show,
                    builder: (context, visible, _) =>
                        visible ? _StopsOnDispose(transport) : const SizedBox(),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    transport.play(id: 'x', notes: const [Note(pitch: 60, start: 0, duration: 8)], bpm: 60);
    await tester.pump();
    expect(find.text('playing'), findsOneWidget);

    final before = builds;
    show.value = false; // disposes the child, which stops the transport
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('stopped'), findsOneWidget);
    expect(builds, greaterThan(before));
    await disposeTree(tester, harness);
  });
}

class _StopsOnDispose extends StatefulWidget {
  const _StopsOnDispose(this.transport);

  final Transport transport;

  @override
  State<_StopsOnDispose> createState() => _StopsOnDisposeState();
}

class _StopsOnDisposeState extends State<_StopsOnDispose> {
  @override
  void dispose() {
    widget.transport.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
