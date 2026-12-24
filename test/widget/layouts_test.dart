// Every screen built here must lay out without overflowing on a small phone,
// the same phone held sideways, a tablet, and with larger system text; and
// its controls must be big enough to tap and named for screen readers.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/composer/composer_screen.dart';
import 'package:melodia/features/export/export_screen.dart';
import 'package:melodia/features/instruments/instruments_screen.dart';
import 'package:melodia/features/library/library_screen.dart';
import 'package:melodia/features/onboarding/permission_gateway.dart';
import 'package:melodia/features/piano_roll/piano_roll_screen.dart';
import 'package:melodia/features/player/composition_screen.dart';
import 'package:melodia/features/practice/practice_play_screen.dart';
import 'package:melodia/features/practice/practice_screen.dart';
import 'package:melodia/features/shell/home_shell.dart';
import 'package:melodia/features/voice_memos/memo_audio.dart';
import 'package:melodia/features/voice_memos/memos_screen.dart';

import '../helpers/test_app.dart';

class _NoRecorder implements MemoRecorder {
  @override
  Future<void> start(String path) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> cancel() async {}
  @override
  Stream<double> get level => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

class _NoPermissions implements PermissionGateway {
  @override
  Future<MicPermission> microphoneStatus() async => MicPermission.denied;
  @override
  Future<MicPermission> requestMicrophone() async => MicPermission.denied;
  @override
  Future<bool> openSettings() async => true;
}

const _sizes = <String, Size>{
  'phone portrait': Size(360, 760),
  'small phone': Size(320, 568),
  'phone landscape': Size(760, 360),
  'tablet': Size(1024, 768),
};

void main() {
  final notes = [
    for (var i = 0; i < 16; i++) Note(pitch: 55 + (i * 5) % 19, start: i * 0.5, duration: 0.5),
  ];

  List<RouteBase> routes() => [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/library', builder: (c, s) => const LibraryScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/practice', builder: (c, s) => const PracticeScreen())],
        ),
        StatefulShellBranch(routes: [stubRoute('/explore')]),
        StatefulShellBranch(routes: [stubRoute('/profile')]),
      ],
    ),
    GoRoute(
      path: '/composer/:id',
      builder: (c, s) => ComposerScreen(compositionId: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'roll',
          builder: (c, s) => PianoRollScreen(compositionId: s.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(
      path: '/composition/:id',
      builder: (c, s) => CompositionScreen(compositionId: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'export',
          builder: (c, s) => ExportScreen(compositionId: s.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(
      path: '/post/:id',
      builder: (c, s) => CompositionScreen.post(postId: s.pathParameters['id']!),
    ),
    GoRoute(
      path: '/practice/play',
      builder: (c, s) => PracticePlayScreen(melodyId: s.uri.queryParameters['melody']),
    ),
    GoRoute(path: '/memos', builder: (c, s) => const MemosScreen()),
    GoRoute(path: '/instruments', builder: (c, s) => const InstrumentsScreen()),
  ];

  /// Pumps [location] at [size] and returns once it has loaded.
  Future<TestHarness> open(
    WidgetTester tester,
    String Function(Composition c) location,
    Size size, {
    double textScale = 1,
    AppThemeMode theme = AppThemeMode.dark,
  }) async {
    usePhoneScreen(tester, size: size);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final harness = TestHarness(clock: TestClock());
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'A Fairly Long Title for a Short Piece', notes: notes);
    await repo.create(title: 'Second', genre: 'Jazz', notes: notes.take(3).toList());
    final dir = Directory.systemTemp;
    await tester.pumpWidget(
      routedApp(
        harness,
        initialLocation: location(c),
        routes: routes(),
        theme: theme,
        extraOverrides: [
          memoRecorderFactoryProvider.overrideWithValue(_NoRecorder.new),
          permissionGatewayProvider.overrideWithValue(_NoPermissions()),
          exportDirectoryProvider.overrideWithValue(() async => dir),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return harness;
  }

  final screens = <String, String Function(Composition c)>{
    'library': (c) => '/library',
    'practice tab': (c) => '/practice',
    'composer studio': (c) => '/composer/${c.id}',
    'piano-roll editor': (c) => '/composer/${c.id}/roll',
    'composition page': (c) => '/composition/${c.id}',
    'demo post page': (c) => '/post/demo-midnight-reverie',
    'export': (c) => '/composition/${c.id}/export',
    'practice mode': (c) => '/practice/play?melody=elise',
    'voice memos': (c) => '/memos',
    'instruments': (c) => '/instruments',
  };

  for (final screen in screens.entries) {
    for (final size in _sizes.entries) {
      testWidgets('${screen.key} lays out on ${size.key}', (tester) async {
        // An overflow is reported as a test failure by the framework.
        final harness = await open(tester, screen.value, size.value);
        expect(tester.takeException(), isNull);
        await disposeTree(tester, harness);
      });
    }

    testWidgets('${screen.key} lays out with large text, in the light theme', (tester) async {
      final harness = await open(
        tester,
        screen.value,
        const Size(360, 760),
        textScale: 1.3,
        theme: AppThemeMode.light,
      );
      expect(tester.takeException(), isNull);
      await disposeTree(tester, harness);
    });

    testWidgets('${screen.key}: controls are large enough and named', (tester) async {
      final semantics = tester.ensureSemantics();
      final harness = await open(tester, screen.value, const Size(360, 760));
      // Practice mode fits as many piano keys as it can at 44 wide, the
      // 44-point minimum, so it is held to that rather than Android's 48.
      final guideline = screen.key == 'practice mode'
          ? iOSTapTargetGuideline
          : androidTapTargetGuideline;
      await expectLater(tester, meetsGuideline(guideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      await disposeTree(tester, harness);
    });
  }

  testWidgets('landscape uses a side rail, portrait a bottom bar', (tester) async {
    final semantics = tester.ensureSemantics();
    var harness = await open(tester, (c) => '/library', const Size(760, 360));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    // Screen readers can reach every tab on the rail.
    for (final tab in ['Library', 'Practice', 'Explore', 'Profile']) {
      expect(find.semantics.byLabel(RegExp('^$tab\\nTab')), findsOne, reason: tab);
    }
    semantics.dispose();
    await disposeTree(tester, harness);

    harness = await open(tester, (c) => '/library', const Size(360, 760));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('piano roll: pinching out zooms in', (tester) async {
    final semantics = tester.ensureSemantics();
    final harness = await open(tester, (c) => '/composer/${c.id}/roll', const Size(360, 760));
    final canvas = find.byKey(const Key('piano-roll-canvas'));
    final rect = tester.getRect(canvas);

    // Each note is a semantics node; the gap between two neighbours (half a
    // beat apart) follows the zoom.
    double x(String beat) =>
        find.semantics.byLabel(RegExp('bar 1, beat $beat,')).evaluate().first.rect.center.dx;
    // Two notes close to where the fingers are, so both stay on screen.
    double noteWidth() => x('3.5') - x('3');

    final before = noteWidth();
    final centre = rect.center;
    final a = await tester.startGesture(centre - const Offset(30, 0), pointer: 1);
    final b = await tester.startGesture(centre + const Offset(30, 0), pointer: 2);
    await tester.pump();
    for (var i = 1; i <= 5; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pump();
    expect(noteWidth(), greaterThan(before * 1.5));
    semantics.dispose();
    await disposeTree(tester, harness);
  });
}
