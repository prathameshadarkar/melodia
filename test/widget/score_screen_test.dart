import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/melody_notation.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/player/composition_screen.dart';
import 'package:melodia/features/practice/practice_play_screen.dart';
import 'package:melodia/features/score/score_painter.dart';
import 'package:melodia/features/score/score_screen.dart';

import '../helpers/test_app.dart';

void main() {
  List<RouteBase> routes() => [
    GoRoute(
      path: '/composition/:id',
      builder: (context, state) => CompositionScreen(compositionId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/post/:id',
      builder: (context, state) => CompositionScreen.post(postId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/practice/play',
      builder: (context, state) => PracticePlayScreen(
        compositionId: state.uri.queryParameters['composition'],
        melodyId: state.uri.queryParameters['melody'],
        postId: state.uri.queryParameters['post'],
      ),
    ),
    GoRoute(
      path: '/score',
      builder: (context, state) => ScoreScreen(
        compositionId: state.uri.queryParameters['composition'],
        melodyId: state.uri.queryParameters['melody'],
        postId: state.uri.queryParameters['post'],
      ),
    ),
    stubRoute('/library'),
    stubRoute('/composer/:id'),
    stubRoute('/comments/:id'),
    stubRoute('/memos'),
    stubRoute('/user/:handle'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
  }

  List<SystemPainter> painters(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
      if (paint.painter case final SystemPainter p) p,
  ];

  /// Where playback is, as the page shows it: -1 when nothing is lit.
  int playhead(WidgetTester tester) => painters(tester).first.playhead.value;

  /// Text on the score page itself (the page under it may show the same).
  Finder onScore(String text) =>
      find.descendant(of: find.byType(ScoreScreen), matching: find.text(text));

  double scrolled(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

  testWidgets('a practice melody is written out, and read out bar by bar', (tester) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const ScoreScreen(melodyId: 'ode')));
    await settle(tester);

    expect(find.text('Sheet music'), findsOneWidget);
    expect(find.text('Ode to Joy'), findsOneWidget);
    expect(find.text('Ludwig van Beethoven, 1824'), findsOneWidget);
    expect(find.textContaining('Moderato', findRichText: true), findsOneWidget);
    // Title, composer and what stands at the start of the staff are read
    // together, as the page's heading.
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Ode to Joy\nLudwig van Beethoven, 1824\n'
          r'Moderato, 108 beats a minute\. Treble clef, 4 4 time, no sharps or flats\.\n'
          r'Tap a bar to play from there\.$',
        ),
      ),
      findsOneWidget,
    );

    // The drawing itself says nothing to a screen reader; each line carries
    // its bars in words instead.
    expect(painters(tester), isNotEmpty);
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Bar 1\. E 4, quarter note; E 4, quarter note; F 4, quarter note; G 4, quarter note\.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'E 4, dotted quarter note; D 4, eighth note')), findsOne);
    // Nothing is lit until it plays.
    expect(playhead(tester), -1);
    expect(find.text('Play'), findsOneWidget);
    expect(tester.takeException(), isNull);

    handle.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('play lights the notes as they sound; stop puts them out', (tester) async {
    usePhoneScreen(tester);
    final clock = TestClock();
    final harness = TestHarness(clock: clock);
    await tester.pumpWidget(harness.wrap(const ScoreScreen(melodyId: 'ode')));
    await settle(tester);

    await tester.tap(find.text('Play'));
    await tester.pump();
    expect(find.text('Stop'), findsOneWidget);
    expect(harness.engine.log.where((l) => l.startsWith('note 64 ')), isNotEmpty);

    // 108 beats a minute: after a second and a half the third note sounds.
    await elapse(tester, clock, const Duration(milliseconds: 1500));
    final early = playhead(tester);
    expect(early, inInclusiveRange(8, 11));
    await elapse(tester, clock, const Duration(milliseconds: 1500));
    expect(playhead(tester), greaterThan(early));

    harness.engine.log.clear();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
    expect(playhead(tester), -1);
    expect(harness.engine.log, contains('stopAll'));

    // Played to the end, it stops by itself.
    await tester.tap(find.text('Play'));
    await tester.pump();
    await elapse(
      tester,
      clock,
      const Duration(seconds: 20),
      step: const Duration(milliseconds: 50),
    );
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
    expect(playhead(tester), -1);

    await disposeTree(tester, harness);
  });

  testWidgets('tapping a bar plays from that bar', (tester) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final clock = TestClock();
    final harness = TestHarness(clock: clock);
    await tester.pumpWidget(harness.wrap(const ScoreScreen(melodyId: 'ode')));
    await settle(tester);
    expect(find.text('Tap a bar to play from there.'), findsOneWidget);

    // Every bar is a button of its own for a screen reader, with its notes
    // as the label.
    final third = find.bySemanticsLabel(RegExp(r'^Bar 3\. C 4, quarter note; C 4, quarter note;'));
    expect(third, findsOneWidget);
    final data = tester.getSemantics(third).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.flagsCollection.isButton, isTrue);
    expect(find.bySemanticsLabel(RegExp(r'^Bar \d+\. ')), findsNWidgets(8));

    // Bar 3 starts 8 beats in: sixteenth 32.
    harness.engine.log.clear();
    await tester.tap(third);
    await tester.pump();
    expect(find.text('Stop'), findsOneWidget);
    await elapse(tester, clock, const Duration(milliseconds: 100));
    expect(playhead(tester), inInclusiveRange(32, 33));
    // Nothing from the first two bars was scheduled: no F or G until bar 5.
    final early = harness.engine.log.where((l) => l.startsWith('note ')).take(4).toList();
    expect(early.first, startsWith('note 60 '), reason: 'bar 3 opens on C');

    // Tapping another bar while it plays jumps there.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Bar 7\. ')));
    await tester.pump();
    await elapse(tester, clock, const Duration(milliseconds: 100));
    expect(playhead(tester), inInclusiveRange(96, 97));
    expect(find.text('Stop'), findsOneWidget);

    // From the last bar it runs to the end and stops.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Bar 8\. ')));
    await tester.pump();
    await elapse(tester, clock, const Duration(seconds: 4), step: const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
    expect(playhead(tester), -1);

    // The button still starts from the top.
    await tester.tap(find.text('Play'));
    await tester.pump();
    await elapse(tester, clock, const Duration(milliseconds: 100));
    expect(playhead(tester), inInclusiveRange(0, 1));
    await tester.tap(find.text('Stop'));
    await tester.pump();

    handle.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('bars on two staves are one target each, as tall as the line', (tester) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const ScoreScreen(postId: 'demo-sunrise-sonata')));
    await settle(tester);

    final bars = find.bySemanticsLabel(RegExp(r'^Bar \d+\. Upper staff: '));
    expect(bars, findsNWidgets(4));
    for (final element in bars.evaluate()) {
      final size = (element.renderObject! as RenderBox).size;
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
    // Side by side, with nothing left untappable between or before them.
    final first = tester.getRect(find.bySemanticsLabel(RegExp(r'^Bar 1\. ')));
    final painted = tester.getRect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SystemPainter).first,
    );
    expect(first.left, closeTo(painted.left, 0.01));

    handle.dispose();
    await disposeTree(tester, harness);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'the page follows the music down${reduceMotion ? ', without sliding when motion is reduced' : ''}',
      (tester) async {
        // A short screen, so six lines of music do not fit.
        usePhoneScreen(tester, size: const Size(360, 420));
        final clock = TestClock();
        final harness = TestHarness(clock: clock);
        await tester.pumpWidget(
          harness.wrap(
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
                child: const ScoreScreen(melodyId: 'twinkle'),
              ),
            ),
          ),
        );
        await settle(tester);
        expect(scrolled(tester), 0);

        await tester.tap(find.text('Play'));
        await tester.pump();
        // 100 beats a minute: fifteen seconds is twenty-five beats, bar seven.
        await elapse(
          tester,
          clock,
          const Duration(seconds: 15),
          step: const Duration(milliseconds: 50),
        );
        expect(find.text('Stop'), findsOneWidget);
        expect(scrolled(tester), greaterThan(60));
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Stop'));
        await tester.pump(const Duration(milliseconds: 400));
        await disposeTree(tester, harness);
      },
    );
  }

  testWidgets('your own piece opens from its page, and leaving stops the music', (tester) async {
    usePhoneScreen(tester);
    final clock = TestClock();
    final harness = TestHarness(clock: clock);
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(
      title: 'Nocturne',
      bpm: 90,
      beatsPerBar: 3,
      notes: melody('E4:1 G4:1 B4:1 | E5:3'),
    );
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Sheet music'));
    await settle(tester);
    expect(find.text('Sheet music'), findsOneWidget);
    expect(onScore('Nocturne'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ScoreScreen),
        matching: find.textContaining('Andante', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Treble clef, 3 4 time')), findsOneWidget);
    expect(painters(tester), hasLength(1));

    await tester.tap(find.text('Play'));
    await tester.pump();
    await elapse(tester, clock, const Duration(milliseconds: 500));
    expect(find.text('Stop'), findsOneWidget);
    harness.engine.log.clear();
    await tester.pageBack();
    await settle(tester);
    // The page goes once it has slid away; the music stops with it.
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.engine.log, contains('stopAll'));
    expect(find.byTooltip('Sheet music'), findsOneWidget, reason: 'back on the piece page');

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('a piece with no notes has nothing to open', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final c = await CompositionRepository(harness.db).create(title: 'Blank page');
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    final button = tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.queue_music_rounded), matching: find.byType(IconButton)),
    );
    expect(button.onPressed, isNull);

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('a demo post opens with its author, on two staves', (tester) async {
    usePhoneScreen(tester);
    final handle = tester.ensureSemantics();
    final harness = TestHarness();
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/post/demo-sunrise-sonata', routes: routes()),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Sheet music'));
    await settle(tester);
    expect(onScore('Sunrise Sonata'), findsOneWidget);
    expect(onScore('Priya Nair'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Treble and bass staves, 4 4 time')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Bar 1\. Upper staff: C 4, eighth note; .* Lower staff: ')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    handle.dispose();
    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('practice mode shows the music for the tune being practised', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/practice/play?melody=mary', routes: routes()),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Sheet music'));
    await settle(tester);
    expect(find.text('Sheet music'), findsOneWidget);
    expect(onScore('Mary Had a Little Lamb'), findsOneWidget);
    expect(onScore('Traditional'), findsOneWidget);
    expect(painters(tester), isNotEmpty);

    await tester.pageBack();
    await settle(tester);
    expect(find.byTooltip('Sheet music'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('timing off the grid is written to the nearest sixteenth, and says so', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final c = await CompositionRepository(harness.db).create(
      title: 'Played by hand',
      notes: const [
        Note(pitch: 60, start: 0.03, duration: 0.9),
        // Held a little into the next note.
        Note(pitch: 62, start: 1, duration: 1.1),
        Note(pitch: 64, start: 2, duration: 2),
      ],
    );
    await tester.pumpWidget(harness.wrap(ScoreScreen(compositionId: c.id)));
    await settle(tester);

    expect(find.text('Played by hand'), findsOneWidget);
    expect(find.text('Timing is rounded to the nearest sixteenth note.'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);

    await disposeTree(tester, harness);
  });

  testWidgets('a piece this view cannot write says why, and offers nothing to play', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final c = await CompositionRepository(harness.db).create(
      title: 'Three lengths at once',
      // Three notes struck together and held for different times: whichever
      // way they are divided, two share a staff.
      notes: voices([melody('C4:4'), melody('E4:2'), melody('G4:1')]),
    );
    await tester.pumpWidget(harness.wrap(ScoreScreen(compositionId: c.id)));
    await settle(tester);

    expect(find.text('No sheet music for this piece'), findsOneWidget);
    expect(find.textContaining('notes of different lengths sounding together'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(painters(tester), isEmpty);

    await disposeTree(tester, harness);
  });

  testWidgets('a piece that is gone says so', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const ScoreScreen(compositionId: 'no-such-piece')));
    await settle(tester);
    expect(find.text('Nothing to show'), findsOneWidget);
    expect(find.text('Play'), findsNothing);

    await tester.pumpWidget(harness.wrap(const ScoreScreen(melodyId: 'no-such-melody')));
    await settle(tester);
    expect(find.text('Nothing to show'), findsOneWidget);

    await disposeTree(tester, harness);
  });

  for (final (name, size) in [
    ('a small phone', const Size(320, 568)),
    ('a phone on its side', const Size(760, 360)),
    ('a tablet', const Size(1024, 768)),
  ]) {
    testWidgets('every line fits the page on $name', (tester) async {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness();
      for (final post in ['demo-coffee-shop-boogie', 'demo-riverside-reel', 'demo-paper-boats']) {
        await tester.pumpWidget(harness.wrap(ScoreScreen(key: ValueKey(post), postId: post)));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: post);
        final found = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SystemPainter);
        expect(found, findsWidgets, reason: post);
        for (final element in found.evaluate()) {
          final painter = (element.widget as CustomPaint).painter! as SystemPainter;
          final box = element.renderObject! as RenderBox;
          final system = painter.layout.systems[painter.index];
          expect(
            system.width * painter.space,
            lessThanOrEqualTo(box.size.width + 0.01),
            reason: '$post line ${painter.index + 1} is no wider than its page',
          );
          expect(box.size.height, closeTo(system.height * painter.space, 0.01));
          // Large enough to read.
          expect(painter.space, greaterThanOrEqualTo(6));
        }
      }
      await disposeTree(tester, harness);
    });
  }
}
