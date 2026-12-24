import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/export/export_screen.dart';
import 'package:melodia/features/export/import_screen.dart';
import 'package:melodia/features/export/share_gateway.dart';
import 'package:melodia/features/export/share_link.dart';
import 'package:melodia/features/player/composition_screen.dart';

import '../helpers/test_app.dart';

class _FakeShare implements ShareGateway {
  final files = <String>[];
  final texts = <String>[];

  @override
  Future<void> shareFile(String path, {String? mimeType, String? subject, Rect? origin}) async =>
      files.add(path);

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async => texts.add(text);
}

void main() {
  const notes = [
    Note(pitch: 60, start: 0, duration: 1),
    Note(pitch: 64, start: 1, duration: 1),
    Note(pitch: 67, start: 2, duration: 2),
  ];

  List<RouteBase> routes() => [
    stubRoute('/library'),
    GoRoute(
      path: '/composition/:id',
      builder: (context, state) => CompositionScreen(compositionId: state.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'export',
          builder: (context, state) => ExportScreen(compositionId: state.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(
      path: '/post/:id',
      builder: (context, state) => CompositionScreen.post(postId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/import',
      builder: (context, state) => ImportScreen(data: state.uri.queryParameters['d']),
    ),
    stubRoute('/composer/:id'),
    stubRoute('/comments/:id'),
    stubRoute('/practice/play'),
    stubRoute('/memos'),
    stubRoute('/user/:handle'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('player: play, pause keeps the place, publish switch saves', (tester) async {
    usePhoneScreen(tester);
    final clock = TestClock();
    final harness = TestHarness(clock: clock);
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Nocturne', bpm: 120, genre: 'Classical', notes: notes);
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/composition/${c.id}', routes: routes()),
    );
    await settle(tester);

    expect(find.text('Nocturne'), findsWidgets);
    expect(find.text('Allegretto'), findsNothing, reason: 'rich text, checked below');
    expect(find.textContaining('Allegretto', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await elapse(tester, clock, const Duration(milliseconds: 800));
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect((await repo.get(c.id))!.playCount, 1);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(harness.engine.log, contains('stopAll'));

    // Resuming starts from where it was paused, not from the top.
    harness.engine.log.clear();
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    final scheduled = harness.engine.log.where((l) => l.startsWith('note ')).toList();
    expect(scheduled.any((l) => l.startsWith('note 60 ')), isFalse);
    await elapse(tester, clock, const Duration(seconds: 3));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget, reason: 'finished');

    await tester.ensureVisible(find.text('Published'));
    await tester.pump();
    await tester.tap(find.text('Published'));
    await settle(tester);
    expect((await repo.get(c.id))!.status, CompositionStatus.published);

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('a demo post is labelled, can be liked and saved as a copy', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(clock: TestClock());
    final repo = CompositionRepository(harness.db);
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/post/demo-sunrise-sonata', routes: routes()),
    );
    await settle(tester);

    expect(find.text('Sunrise Sonata'), findsOneWidget);
    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('231'), findsOneWidget);

    await tester.tap(find.text('231'));
    await settle(tester);
    expect(find.text('232'), findsOneWidget);

    await tester.ensureVisible(find.text('Save a copy to my library'));
    await tester.pump();
    await tester.tap(find.text('Save a copy to my library'));
    await settle(tester);
    final mine = await repo.getAll();
    expect(mine.single.title, 'Sunrise Sonata');
    expect(mine.single.status, CompositionStatus.draft);
    expect(mine.single.id, isNot('demo-sunrise-sonata'));

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });

  testWidgets('export writes a real MIDI file and shares it; link shares as text', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    final share = _FakeShare();
    final dir = Directory.systemTemp.createTempSync('melodia-export-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = await repo.create(title: 'My First Melody', bpm: 84, notes: notes);

    await tester.pumpWidget(
      routedApp(
        harness,
        initialLocation: '/composition/${c.id}/export',
        routes: routes(),
        extraOverrides: [
          shareGatewayProvider.overrideWithValue(share),
          exportDirectoryProvider.overrideWithValue(() async => dir),
        ],
      ),
    );
    await settle(tester);

    // File writes are real I/O, so they need real time.
    await tester.runAsync(() async {
      await tester.tap(find.text('Share .mid'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(share.files.single, endsWith('my-first-melody.mid'));
    final bytes = File(share.files.single).readAsBytesSync();
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'MThd');
    expect(bytes.length, greaterThan(40));
    // The confirmation line is at the end of the list.
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await settle(tester);
    expect(find.textContaining('my-first-melody.mid'), findsOneWidget);

    await tester.ensureVisible(find.text('Share link'));
    await tester.pump();
    await tester.tap(find.text('Share link'));
    await settle(tester);
    final link = share.texts.single.split('\n').last;
    expect(link, startsWith('melodia://app/import?d='));
    final decoded = ShareLink.decode(Uri.parse(link).queryParameters['d'])!;
    expect(decoded.title, 'My First Melody');
    expect(decoded.notes, notes);
    await disposeTree(tester, harness);
  });

  testWidgets('opening a share link previews the piece and saves it', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(clock: TestClock());
    final repo = CompositionRepository(harness.db);
    final at = DateTime(2026);
    final link = ShareLink.encode(
      Composition(id: 'x', title: 'From a Friend', notes: notes, createdAt: at, updatedAt: at),
    )!;
    final data = Uri.parse(link).queryParameters['d']!;

    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/import?d=$data', routes: routes()),
    );
    await settle(tester);
    expect(find.text('From a Friend'), findsOneWidget);

    await tester.tap(find.text('Save to library'));
    await settle(tester);
    await settle(tester);
    final saved = await repo.getAll();
    expect(saved.single.title, 'From a Friend');
    expect(saved.single.notes, notes);
    await disposeTree(tester, harness);
  });

  testWidgets('a broken share link says so instead of crashing', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(
      routedApp(harness, initialLocation: '/import?d=nonsense', routes: routes()),
    );
    await settle(tester);
    expect(find.text("This link can't be read"), findsOneWidget);
    await disposeTree(tester, harness);
  });

  test('share gateway provider defaults to the system sheet', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(shareGatewayProvider), isA<SystemShareGateway>());
  });
}
