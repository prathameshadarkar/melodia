import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/common.dart';
import 'package:melodia/features/explore/data/demo_feed.dart';
import 'package:melodia/features/explore/explore_screen.dart';
import 'package:melodia/features/explore/feed_logic.dart';
import 'package:melodia/features/explore/widgets/feed_post_row.dart';

import '../helpers/test_app.dart';

const _tune = [
  Note(pitch: 60, start: 0, duration: 1),
  Note(pitch: 64, start: 1, duration: 1),
  Note(pitch: 67, start: 2, duration: 2),
];

/// The Explore tab inside a small router. Every place it can lead to is a
/// stub page that prints its own location.
Future<GoRouter> _pumpExplore(WidgetTester tester, TestHarness harness) async {
  final router = GoRouter(
    initialLocation: Routes.explore,
    routes: [
      GoRoute(path: Routes.explore, builder: (context, state) => const ExploreScreen()),
      for (final path in [
        Routes.search,
        Routes.profile,
        '/post/:id',
        '/user/:handle',
        '/comments/:id',
        '/composition/:id',
      ])
        GoRoute(
          path: path,
          builder: (context, state) => Scaffold(body: Center(child: Text('at ${state.uri}'))),
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.overrides,
      child: MaterialApp.router(theme: buildTheme(AppThemeMode.dark), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _back(WidgetTester tester, GoRouter router) async {
  router.pop();
  await tester.pumpAndSettle();
}

Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(FeedPostRow));

Finder _inRow(String title, Finder what) => find.descendant(of: _rowOf(title), matching: what);

Composition _piece(
  String id, {
  String genre = 'Pop',
  CompositionStatus status = CompositionStatus.published,
  required DateTime updatedAt,
}) => Composition(
  id: id,
  title: 'Piece $id',
  genre: genre,
  status: status,
  createdAt: DateTime(2026),
  updatedAt: updatedAt,
);

void main() {
  group('feed logic', () {
    final now = DateTime(2026, 6, 1, 12);
    final demo = demoFeed(now);
    const me = FeedAuthor(name: 'Asha', handle: '@asha', emoji: '🎹', color: 0xFF6C63FF);

    test('merges published work with the demo posts, newest first', () {
      final feed = buildFeed(
        library: [
          _piece('old', updatedAt: now.subtract(const Duration(days: 30))),
          _piece('fresh', updatedAt: now.subtract(const Duration(minutes: 5))),
          _piece('between', updatedAt: now.subtract(const Duration(hours: 3))),
        ],
        demoPosts: demo,
        me: me,
      );

      expect(feed.length, demo.length + 3);
      expect(feed.map((e) => e.id).take(4), [
        'fresh',
        'demo-midnight-reverie',
        'between',
        'demo-coffee-shop-boogie',
      ]);
      expect(feed.last.id, 'old');
      for (var i = 1; i < feed.length; i++) {
        expect(feed[i].postedAt.isAfter(feed[i - 1].postedAt), isFalse);
      }
    });

    test('leaves out drafts and archived pieces', () {
      final feed = buildFeed(
        library: [
          _piece('draft', status: CompositionStatus.draft, updatedAt: now),
          _piece('archived', status: CompositionStatus.archived, updatedAt: now),
          _piece('out', updatedAt: now),
        ],
        demoPosts: const [],
        me: me,
      );
      expect(feed.map((e) => e.id), ['out']);
    });

    test('shows the user as the author of their own posts, and marks demo posts', () {
      final feed = buildFeed(
        library: [_piece('mine', updatedAt: now)],
        demoPosts: demo,
        me: me,
      );
      final mine = feed.firstWhere((e) => e.id == 'mine');
      expect(mine.isDemo, isFalse);
      expect(mine.author.name, 'Asha');
      expect(mine.author.handle, '@asha');
      expect(mine.seededLikes, 0);
      expect(mine.seededComments, 0);

      final reverie = feed.firstWhere((e) => e.id == 'demo-midnight-reverie');
      expect(reverie.isDemo, isTrue);
      expect(reverie.author.name, 'Sarah Chen');
      expect(reverie.seededLikes, 142);
      expect(reverie.seededComments, 2);
    });

    test('filters by genre, across both sources', () {
      final feed = buildFeed(
        library: [
          _piece('jazz', genre: 'Jazz', updatedAt: now),
          _piece('pop', genre: 'Pop', updatedAt: now),
        ],
        demoPosts: demo,
        me: me,
        genre: 'Jazz',
      );
      expect(feed.map((e) => e.id), ['jazz', 'demo-coffee-shop-boogie']);
    });

    test('files genres the filter has no chip for under Other', () {
      final feed = buildFeed(
        library: [_piece('odd', genre: 'Lo-fi', updatedAt: now)],
        demoPosts: demo,
        me: me,
        genre: 'Other',
      );
      expect(feed.map((e) => e.id), ['odd']);
    });

    test('orders genres with favourites first', () {
      expect(orderedGenres(const []), kGenres);
      expect(orderedGenres(const ['Folk', 'Jazz', 'Folk', 'Not a genre']), [
        'Folk',
        'Jazz',
        'Classical',
        'Pop',
        'Ambient',
        'Electronic',
        'Blues',
        'Other',
      ]);
    });

    test('writes times relative to now', () {
      DateTime ago(Duration d) => now.subtract(d);
      expect(relativeTime(ago(const Duration(seconds: 20)), now), 'Just now');
      expect(relativeTime(now.add(const Duration(minutes: 3)), now), 'Just now');
      expect(relativeTime(ago(const Duration(minutes: 5)), now), '5 min ago');
      expect(relativeTime(ago(const Duration(hours: 2)), now), '2 h ago');
      expect(relativeTime(ago(const Duration(hours: 26)), now), '1 d ago');
      expect(relativeTime(ago(const Duration(days: 8)), now), '1 wk ago');
      expect(relativeTime(ago(const Duration(days: 28)), now), '4 wk ago');
      expect(relativeTime(DateTime(2026, 1, 15), now), 'Jan 15, 2026');

      expect(relativeTimeSpoken(ago(const Duration(minutes: 1)), now), '1 minute ago');
      expect(relativeTimeSpoken(ago(const Duration(hours: 2)), now), '2 hours ago');
      expect(relativeTimeSpoken(ago(const Duration(days: 8)), now), '1 week ago');
    });
  });

  testWidgets('the feed says it is sample content and marks every demo post', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpExplore(tester, harness);

    expect(find.text('Explore'), findsOneWidget);
    expect(find.textContaining('sample posts that ship with the app'), findsOneWidget);
    expect(find.textContaining('no server'), findsOneWidget);

    expect(find.text('Midnight Reverie'), findsOneWidget);
    expect(_inRow('Midnight Reverie', find.text('Sarah Chen')), findsOneWidget);
    expect(_inRow('Midnight Reverie', find.text('@sarah.composes')), findsOneWidget);
    expect(_inRow('Midnight Reverie', find.text('2 h ago')), findsOneWidget);
    expect(_inRow('Midnight Reverie', find.widgetWithText(Pill, 'Ambient')), findsOneWidget);
    expect(_inRow('Midnight Reverie', find.text('Adagio')), findsOneWidget);

    // Every post that is built carries the Demo pill.
    final rows = find.byType(FeedPostRow);
    expect(rows, findsWidgets);
    for (final row in rows.evaluate()) {
      expect(
        find.descendant(of: find.byWidget(row.widget), matching: find.widgetWithText(Pill, 'Demo')),
        findsOneWidget,
      );
    }
    await disposeTree(tester, harness);
  });

  testWidgets('genre chips narrow the feed, favourites first, with an empty state', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, favouriteGenres: ['Folk']),
    );
    await _pumpExplore(tester, harness);

    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    expect(tester.widget<ChoiceChip>(chip('All')).selected, isTrue);
    expect(
      tester.getTopLeft(chip('Folk')).dx,
      lessThan(tester.getTopLeft(chip('Classical')).dx),
      reason: 'the favourite genre comes first',
    );

    await tester.ensureVisible(chip('Jazz'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Jazz'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip('Jazz')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(chip('All')).selected, isFalse);
    expect(find.text('Coffee Shop Boogie'), findsOneWidget);
    expect(find.text('Midnight Reverie'), findsNothing);
    expect(find.byType(FeedPostRow), findsOneWidget);

    // No sample post is filed under Other.
    await tester.ensureVisible(chip('Other'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Other'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostRow), findsNothing);
    expect(find.text('No Other posts'), findsOneWidget);

    await tester.tap(find.text('Show all genres'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip('All')).selected, isTrue);
    expect(find.text('Midnight Reverie'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('liking a demo post adds one to its count and fills the heart', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpExplore(tester, harness);

    const title = 'Midnight Reverie';
    expect(_inRow(title, find.text('142')), findsOneWidget);
    final outline = _inRow(title, find.byIcon(Icons.favorite_border_rounded));
    final filled = _inRow(title, find.byIcon(Icons.favorite_rounded));
    expect(tester.widget<Icon>(outline).semanticLabel, 'Like');

    await tester.ensureVisible(outline);
    await tester.pumpAndSettle();
    await tester.tap(outline);
    await tester.pumpAndSettle();

    expect(_inRow(title, find.text('143')), findsOneWidget);
    expect(outline, findsNothing);
    expect(tester.widget<Icon>(filled).semanticLabel, startsWith('Liked'));
    final likes = await harness.db.select(harness.db.feedLikes).get();
    expect(likes.single.postId, 'demo-midnight-reverie');

    await tester.tap(filled);
    await tester.pumpAndSettle();
    expect(_inRow(title, find.text('142')), findsOneWidget);
    expect(await harness.db.select(harness.db.feedLikes).get(), isEmpty);
    await disposeTree(tester, harness);
  });

  testWidgets('published pieces show as the user\'s posts; playing one counts a play', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, displayName: 'Asha', handle: '@asha'),
    );
    final repository = CompositionRepository(harness.db);
    final mine = await repository.create(title: 'Harbour Lights', genre: 'Pop', notes: _tune);
    await repository.save(mine.copyWith(status: CompositionStatus.published));
    await repository.create(title: 'Unfinished sketch', notes: _tune);
    final router = await _pumpExplore(tester, harness);

    const title = 'Harbour Lights';
    expect(find.text('Unfinished sketch'), findsNothing, reason: 'drafts are not posts');
    expect(_inRow(title, find.text('Asha')), findsOneWidget);
    expect(_inRow(title, find.text('@asha')), findsOneWidget);
    expect(_inRow(title, find.widgetWithText(Pill, 'You')), findsOneWidget);
    expect(_inRow(title, find.widgetWithText(Pill, 'Demo')), findsNothing);
    expect(_inRow(title, find.byIcon(Icons.favorite_border_rounded)), findsNothing);
    // Newest first: it was published a moment ago, the demo posts hours ago.
    expect(
      tester.getTopLeft(find.text(title)).dy,
      lessThan(tester.getTopLeft(find.text('Midnight Reverie')).dy),
    );

    await tester.tap(_inRow(title, find.text('Play')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final transport = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(transportProvider);
    expect(transport.isPlayingId(mine.id), isTrue);
    expect(harness.engine.log.where((l) => l.startsWith('note ')), isNotEmpty);
    expect(_inRow(title, find.text('Stop')), findsOneWidget);
    expect((await repository.get(mine.id))!.playCount, 1);

    await tester.tap(_inRow(title, find.text('Stop')));
    await tester.pump();
    expect(transport.isPlaying, isFalse);
    expect(_inRow(title, find.text('Play')), findsOneWidget);

    // Their own name leads to the profile tab, the piece to its own page.
    await tester.tap(_inRow(title, find.text('Asha')));
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.profile}'), findsOneWidget);
    router.go(Routes.explore);
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.composition(mine.id)}'), findsOneWidget);

    transport.stop();
    await disposeTree(tester, harness);
  });

  testWidgets('a demo post plays, and leads to search, its author, its page and comments', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final router = await _pumpExplore(tester, harness);
    const title = 'Midnight Reverie';

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.search}'), findsOneWidget);
    await _back(tester, router);

    await tester.tap(_inRow(title, find.text('Sarah Chen')));
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.user('@sarah.composes')}'), findsOneWidget);
    await _back(tester, router);

    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.post('demo-midnight-reverie')}'), findsOneWidget);
    await _back(tester, router);

    // Two seeded comments, none stored yet.
    final comments = _inRow(title, find.byIcon(Icons.chat_bubble_outline_rounded));
    await tester.ensureVisible(comments);
    await tester.pumpAndSettle();
    expect(_inRow(title, find.text('2')), findsOneWidget);
    await tester.tap(comments);
    await tester.pumpAndSettle();
    expect(
      find.text('at ${Routes.comments('demo-midnight-reverie', title: title)}'),
      findsOneWidget,
    );
    await _back(tester, router);

    await tester.tap(_inRow(title, find.text('Play')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final transport = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(transportProvider);
    expect(transport.isPlayingId('demo-midnight-reverie'), isTrue);
    expect(_inRow(title, find.text('Stop')), findsOneWidget);

    transport.stop();
    await tester.pump();
    await disposeTree(tester, harness);
  });

  testWidgets('feed controls are large enough and named for screen readers', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    await _pumpExplore(tester, harness);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    const title = 'Midnight Reverie';
    final like = _inRow(title, find.widgetWithIcon(TextButton, Icons.favorite_border_rounded));
    await tester.ensureVisible(like);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(like).label, allOf(contains('Like'), contains('142 likes')));
    await tester.tap(like);
    await tester.pumpAndSettle();
    final liked = _inRow(title, find.widgetWithIcon(TextButton, Icons.favorite_rounded));
    expect(tester.getSemantics(liked).label, allOf(contains('Liked'), contains('143 likes')));

    final comments = _inRow(
      title,
      find.widgetWithIcon(TextButton, Icons.chat_bubble_outline_rounded),
    );
    expect(
      tester.getSemantics(comments).label,
      allOf(contains('Comments'), contains('2 comments')),
    );
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('the whole feed lays out in landscape and on a tablet', (tester) async {
    for (final size in const [Size(760, 360), Size(1024, 768)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness();
      await _pumpExplore(tester, harness);

      await tester.scrollUntilVisible(
        find.text('Paper Boats'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Paper Boats'), findsOneWidget);
      await disposeTree(tester, harness);
    }
  });
}
