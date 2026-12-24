import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/library/library_screen.dart';

import '../helpers/test_app.dart';

void main() {
  const notes = [Note(pitch: 60, start: 0, duration: 1), Note(pitch: 64, start: 1, duration: 1)];

  List<RouteBase> routes() => [
    GoRoute(path: '/library', builder: (context, state) => const LibraryScreen()),
    stubRoute('/composer/:id'),
    stubRoute('/composition/:id'),
    stubRoute('/search'),
    stubRoute('/memos'),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('arrangeLibrary', () {
    final at = DateTime(2026, 12, 24);
    Composition piece(
      String id,
      String title, {
      String genre = 'Other',
      int plays = 0,
      int days = 0,
    }) => Composition(
      id: id,
      title: title,
      genre: genre,
      playCount: plays,
      notes: [Note(pitch: 60, start: 0, duration: id.length.toDouble())],
      createdAt: at,
      updatedAt: at.add(Duration(days: days)),
    );
    final all = [
      piece('a', 'Waltz', genre: 'Classical', plays: 3, days: 1),
      piece('bb', 'april rain', genre: 'Jazz', plays: 9, days: 3),
      piece('ccc', 'Blue Hour', genre: 'Jazz', plays: 1, days: 2),
    ];

    test('filters by title or genre, ignoring case', () {
      expect(arrangeLibrary(all, query: 'jazz').map((c) => c.id), ['bb', 'ccc']);
      expect(arrangeLibrary(all, query: ' WALTZ ').map((c) => c.id), ['a']);
      expect(arrangeLibrary(all, query: 'zzz'), isEmpty);
    });

    test('sorts', () {
      expect(arrangeLibrary(all).map((c) => c.id), ['bb', 'ccc', 'a']);
      expect(arrangeLibrary(all, sort: LibrarySort.title).map((c) => c.id), ['bb', 'ccc', 'a']);
      expect(arrangeLibrary(all, sort: LibrarySort.longest).map((c) => c.id), ['ccc', 'bb', 'a']);
      expect(arrangeLibrary(all, sort: LibrarySort.mostPlayed).map((c) => c.id), [
        'bb',
        'a',
        'ccc',
      ]);
    });
  });

  testWidgets('lists drafts and published, and the filter narrows them', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    await repo.create(title: 'Morning Sketch', genre: 'Jazz', notes: notes);
    await repo.create(title: 'Evening Study', genre: 'Classical', notes: notes);
    final live = await repo.create(title: 'Finished Piece', notes: notes);
    await repo.setStatus(live.id, CompositionStatus.published);

    await tester.pumpWidget(routedApp(harness, initialLocation: '/library', routes: routes()));
    await settle(tester);

    expect(find.text('Drafts 2'), findsOneWidget);
    expect(find.text('Published 1'), findsOneWidget);
    expect(find.text('Morning Sketch'), findsOneWidget);
    expect(find.text('Evening Study'), findsOneWidget);
    expect(find.text('Finished Piece'), findsNothing, reason: 'it is on the other tab');

    await tester.enterText(find.byType(TextField), 'jazz');
    await settle(tester);
    expect(find.text('Morning Sketch'), findsOneWidget);
    expect(find.text('Evening Study'), findsNothing);
    expect(find.text('Drafts 1'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('New melody creates a draft and opens the studio', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    await tester.pumpWidget(routedApp(harness, initialLocation: '/library', routes: routes()));
    await settle(tester);
    expect(find.text('No drafts yet'), findsOneWidget);

    await tester.tap(find.text('New melody'));
    await settle(tester);
    await settle(tester);
    final created = await repo.getAll();
    expect(created.length, 1);
    expect(find.text('route:/composer/${created.single.id}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('publish from the menu, then delete and undo', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repo = CompositionRepository(harness.db);
    final c = await repo.create(title: 'Morning Sketch', notes: notes);
    await tester.pumpWidget(routedApp(harness, initialLocation: '/library', routes: routes()));
    await settle(tester);

    await tester.tap(find.byTooltip('More actions for Morning Sketch'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Publish'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect((await repo.get(c.id))!.status, CompositionStatus.published);
    expect(find.text('Published 1'), findsOneWidget);

    await tester.tap(find.text('Published 1'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('More actions for Morning Sketch'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repo.get(c.id), isNull);

    // Wait for the "Deleted" message to replace the "Published" one.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Deleted "Morning Sketch"'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    final restored = await repo.get(c.id);
    expect(restored, isNotNull);
    expect(restored!.notes, notes);

    await tester.pump(const Duration(seconds: 5));
    await disposeTree(tester, harness);
  });
}
