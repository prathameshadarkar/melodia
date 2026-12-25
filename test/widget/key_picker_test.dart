import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/melody_notation.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/features/player/composition_screen.dart';
import 'package:melodia/features/score/score_screen.dart';
import 'package:melodia/features/theory/key_picker.dart';

import '../helpers/test_app.dart';

void main() {
  List<RouteBase> routes() => [
    GoRoute(
      path: '/composition/:id',
      builder: (context, state) => CompositionScreen(compositionId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/score',
      builder: (context, state) =>
          ScoreScreen(compositionId: state.uri.queryParameters['composition']),
    ),
    stubRoute('/library'),
    stubRoute('/composer/:id'),
    stubRoute('/comments/:id'),
    stubRoute('/practice/play'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// A reel in D: F sharp and C sharp throughout.
  final reel = melody('D4:1 Fs4:1 A4:1 Fs4:1 | E4:1 G4:1 Cs5:1 E5:1 | D5:4');

  Future<void> openKeySheet(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Key'));
    await tester.pump();
    await tester.tap(find.text('Key'));
    await settle(tester);
  }

  test('a key signature stands for a major key and its relative minor', () {
    expect(keysOfSignature(0), [(0, ScaleType.major), (9, ScaleType.minor)]);
    expect(keysOfSignature(2), [(2, ScaleType.major), (11, ScaleType.minor)]);
    expect(keysOfSignature(-1), [(5, ScaleType.major), (2, ScaleType.minor)]);
    expect(keysOfSignature(-3), [(3, ScaleType.major), (0, ScaleType.minor)]);
    expect(keysOfSignature(6), [(6, ScaleType.major), (3, ScaleType.minor)]);
  });

  testWidgets('the piece page sets a key, offering the ones the notes fit', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Riverside', notes: reel);
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    await tester.ensureVisible(find.text('Key'));
    await tester.pump();
    expect(find.widgetWithText(ListTile, 'Key'), findsOneWidget);
    expect(
      find.descendant(of: find.widgetWithText(ListTile, 'Key'), matching: find.text('None')),
      findsOneWidget,
    );

    await openKeySheet(tester);
    expect(find.text('These notes fit'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'D major'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'B natural minor'), findsOneWidget);
    // It opens on the first suggestion.
    expect(find.text('Use D major'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'B natural minor'));
    await tester.pump();
    expect(find.text('Use B natural minor'), findsOneWidget);
    await tester.tap(find.text('Use B natural minor'));
    await settle(tester);

    var saved = (await repo.get(c.id))!;
    expect(saved.keyRoot, 11);
    expect(saved.scale, 'minor');
    expect(find.text('B natural minor'), findsWidgets, reason: 'the row, and the heading');

    // Any root and scale can be chosen by hand.
    await openKeySheet(tester);
    expect(find.text('Use B natural minor'), findsOneWidget, reason: 'opens on the current key');
    await tester.tap(find.widgetWithText(ChoiceChip, 'G'));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Mixolydian'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mixolydian'));
    await tester.pump();
    await tester.ensureVisible(find.text('Use G mixolydian'));
    await tester.pump();
    await tester.tap(find.text('Use G mixolydian'));
    await settle(tester);
    saved = (await repo.get(c.id))!;
    expect(saved.keyRoot, 7);
    expect(saved.scale, 'mixolydian');

    // Closing the sheet without choosing changes nothing.
    await openKeySheet(tester);
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
    expect((await repo.get(c.id))!.keyRoot, 7);

    // "No key" takes it away again.
    await openKeySheet(tester);
    await tester.ensureVisible(find.text('No key'));
    await tester.pump();
    await tester.tap(find.text('No key'));
    await settle(tester);
    saved = (await repo.get(c.id))!;
    expect(saved.keyRoot, isNull);
    expect(saved.scale, isNull);
    expect(saved.notes, hasLength(reel.length), reason: 'nothing else changed');

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('roots are spelled the way their key is written', (tester) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Flat out', notes: melody('Ds4:1 G4:1 As4:1 Gs4:1'));
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    await openKeySheet(tester);
    // Three flats fit: E flat major or C minor.
    expect(find.widgetWithText(ActionChip, 'Eb major'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'C natural minor'), findsOneWidget);
    expect(find.text('Use Eb major'), findsOneWidget);
    // With a major scale the black-key roots are the flat keys, except F sharp.
    for (final name in ['Db', 'Eb', 'F#', 'Ab', 'Bb']) {
      expect(find.widgetWithText(ChoiceChip, name), findsOneWidget, reason: name);
    }
    expect(find.bySemanticsLabel('E flat'), findsOneWidget);

    // Natural minor: C sharp, D sharp, F sharp and G sharp minor, but B flat minor.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Natural minor'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Natural minor'));
    await tester.pump();
    for (final name in ['C#', 'D#', 'F#', 'G#', 'Bb']) {
      expect(find.widgetWithText(ChoiceChip, name), findsOneWidget, reason: name);
    }
    expect(find.text('Use D# natural minor'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Major'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Major'));
    await tester.pump();
    await tester.tap(find.text('Use Eb major'));
    await settle(tester);
    expect((await repo.get(c.id))!.keyRoot, 3);
    expect(find.text('Eb major'), findsWidgets, reason: 'the row and the heading');

    handle.dispose();
    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('a piece with no notes has no keys to suggest', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final c = await CompositionRepository(harness.db).create(title: 'Blank page');
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    await openKeySheet(tester);
    expect(find.text('These notes fit'), findsNothing);
    expect(find.text('Use C major'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(12 + ScaleType.all.length));

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('the key sheet fits a small phone with large text, and scrolls', (tester) async {
    usePhoneScreen(tester, size: const Size(320, 568));
    final harness = TestHarness();
    await tester.pumpWidget(
      harness.wrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) => FilledButton(
                    onPressed: () => pickKey(context, suggestion: -3),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // Three flats: named with a flat, not as D sharp.
    expect(find.widgetWithText(ActionChip, 'Eb major'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'C natural minor'), findsOneWidget);
    // The buttons are below the fold, and reachable.
    await tester.ensureVisible(find.text('No key'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.widgetWithText(OutlinedButton, 'No key')).height,
      greaterThanOrEqualTo(44),
    );

    await disposeTree(tester, harness);
  });

  testWidgets('sheet music fits a signature to a piece with no key, and uses the key once set', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Riverside', notes: reel);
    await tester.pumpWidget(harness.wrap(ScoreScreen(compositionId: c.id)));
    await settle(tester);

    expect(find.bySemanticsLabel(RegExp('Treble clef, 4 4 time, 2 sharps')), findsOneWidget);
    expect(find.textContaining('This piece has no key set'), findsOneWidget);

    // With a key, that key's signature is used and there is nothing to explain.
    await repo.save(c.copyWith(keyRoot: 7, scale: 'major'));
    await tester.pumpWidget(harness.wrap(ScoreScreen(key: const ValueKey(2), compositionId: c.id)));
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('Treble clef, 4 4 time, 1 sharp')), findsOneWidget);
    expect(find.textContaining('This piece has no key set'), findsNothing);

    // A tune on the white keys needs no signature and no remark.
    final plain = await repo.create(title: 'Plain', notes: melody('C4:1 E4:1 G4:2'));
    await tester.pumpWidget(
      harness.wrap(ScoreScreen(key: const ValueKey(3), compositionId: plain.id)),
    );
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('no sharps or flats')), findsOneWidget);
    expect(find.textContaining('This piece has no key set'), findsNothing);

    handle.dispose();
    await disposeTree(tester, harness);
  });
}
