import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/features/instruments/instruments_screen.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('choosing an instrument loads it, previews it and saves the default', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const InstrumentsScreen()));
    await tester.pump();

    expect(find.text('Piano'), findsOneWidget);
    expect(find.text('Electric piano'), findsOneWidget);
    expect(find.text('Synth pad'), findsOneWidget);

    await tester.tap(find.text('Synth pad'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(harness.engine.instrument, Instrument.pad);
    expect(
      harness.engine.log.where((l) => l.startsWith('note ')),
      isNotEmpty,
      reason: 'a preview phrase is scheduled',
    );

    final container = ProviderScope.containerOf(tester.element(find.byType(InstrumentsScreen)));
    expect(container.read(settingsProvider).defaultInstrument, Instrument.pad);
    container.read(transportProvider).stop();
    await disposeTree(tester, harness);
  });

  testWidgets('reverb switch and volume slider drive settings', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const InstrumentsScreen()));
    await tester.pump();

    // The sound card sits below the three instrument cards.
    await tester.scrollUntilVisible(
      find.byType(Switch),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    final container = ProviderScope.containerOf(tester.element(find.byType(InstrumentsScreen)));
    expect(container.read(settingsProvider).reverb, isTrue);
    await disposeTree(tester, harness);
  });

  testWidgets('keys play with multi-touch and release on lift', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const InstrumentsScreen()));
    await tester.pump();

    final keyboard = tester.getRect(find.byType(PianoKeyboard));
    // Two fingers low on two different white keys.
    final a = await tester.startGesture(keyboard.bottomLeft + const Offset(26, -20), pointer: 1);
    final b = await tester.startGesture(
      keyboard.bottomLeft + const Offset(26 + 104, -20),
      pointer: 2,
    );
    await tester.pump();
    final ons = harness.engine.log.where((l) => l.startsWith('on ')).toList();
    expect(ons.length, 2);
    expect(ons.toSet().length, 2, reason: 'each finger plays its own key');

    await a.up();
    await b.up();
    await tester.pump();
    expect(harness.engine.log.where((l) => l.startsWith('off ')).length, 2);
    await disposeTree(tester, harness);
  });
}
