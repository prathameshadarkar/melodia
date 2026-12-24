import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/audio/audio_engine.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/core/widgets/sound_loading.dart';

import '../helpers/test_app.dart';

void main() {
  late List<int> pressed;

  Widget keyboard(TestHarness harness, {bool reduceMotion = false}) => ProviderScope(
    overrides: harness.overrides,
    child: MaterialApp(
      theme: buildTheme(AppThemeMode.dark),
      home: MediaQuery(
        data: MediaQueryData(size: const Size(400, 800), disableAnimations: reduceMotion),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              height: 180,
              child: SoundLoadingNotice(
                child: PianoKeyboard(
                  lowPitch: 60,
                  highPitch: 72,
                  onNoteOn: (pitch, _) => pressed.add(pitch),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  setUp(() => pressed = []);

  testWidgets('says which sounds are loading, then gets out of the way', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    harness.engine.loadForTest = const InstrumentLoad(Instrument.epiano, loading: true);
    await tester.pumpWidget(keyboard(harness));
    await tester.pump();

    expect(find.text('Loading electric piano sounds'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // Screen readers hear it as it appears.
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Loading electric piano sounds')),
      matchesSemantics(label: 'Loading electric piano sounds', isLiveRegion: true),
    );
    handle.dispose();

    // The keys under the notice still take touches.
    final notice = tester.getCenter(find.text('Loading electric piano sounds'));
    await tester.tapAt(notice);
    expect(pressed, isNotEmpty);

    await harness.engine.useInstrument(Instrument.epiano);
    await tester.pump();
    expect(find.textContaining('Loading'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('with reduced motion there is no spinner', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    harness.engine.loadForTest = const InstrumentLoad(Instrument.piano, loading: true);
    await tester.pumpWidget(keyboard(harness, reduceMotion: true));
    await tester.pump();
    expect(find.text('Loading piano sounds'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('says so when an instrument could not be loaded', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    harness.engine.loadForTest = const InstrumentLoad(Instrument.pad, error: 'missing file');
    await tester.pumpWidget(keyboard(harness));
    await tester.pump();
    expect(find.text('Synth pad sounds could not be loaded'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('stays quiet when the app-wide sound bar is already explaining', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    harness.engine.loadForTest = const InstrumentLoad(Instrument.piano, error: 'no audio device');
    await tester.pumpWidget(keyboard(harness));
    ProviderScope.containerOf(
      tester.element(find.byType(SoundLoadingNotice)),
    ).read(audioProblemProvider.notifier).report('Sound could not start.');
    await tester.pump();
    expect(find.textContaining('could not be loaded'), findsNothing);
    await disposeTree(tester, harness);
  });
}
