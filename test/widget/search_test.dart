import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/common.dart';
import 'package:melodia/features/explore/widgets/rows.dart';
import 'package:melodia/features/search/search_screen.dart';

import '../helpers/test_app.dart';

/// The search page inside a small router. Every place a result can lead to
/// is a stub page that prints its own location.
Future<GoRouter> _pumpSearch(WidgetTester tester, TestHarness harness) async {
  final router = GoRouter(
    initialLocation: Routes.search,
    routes: [
      GoRoute(path: Routes.search, builder: (context, state) => const SearchScreen()),
      for (final path in [Routes.profile, '/post/:id', '/user/:handle', '/composition/:id'])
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

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester, GoRouter router) async {
  router.pop();
  await tester.pumpAndSettle();
}

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('finds a library composition and a demo post, each in its own group', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repository = CompositionRepository(harness.db);
    final mine = await repository.create(title: 'Rainy Tuesday', genre: 'Jazz', bpm: 84);
    await repository.create(title: 'Something else', genre: 'Pop');
    final router = await _pumpSearch(tester, harness);

    expect(tester.widget<TextField>(find.byType(TextField)).autofocus, isTrue);

    await _type(tester, 'rainy');
    expect(find.text('Your library'), findsOneWidget);
    expect(find.text('Explore (demo)'), findsNothing);
    final libraryRow = find.widgetWithText(PieceRow, 'Rainy Tuesday');
    expect(libraryRow, findsOneWidget);
    expect(find.descendant(of: libraryRow, matching: find.text('Draft')), findsOneWidget);
    expect(find.descendant(of: libraryRow, matching: find.text('Andante')), findsOneWidget);
    expect(find.descendant(of: libraryRow, matching: find.text('84')), findsOneWidget);
    expect(find.descendant(of: libraryRow, matching: find.byType(Pill)), findsNothing);
    expect(find.text('Something else'), findsNothing);

    await tester.tap(libraryRow);
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.composition(mine.id)}'), findsOneWidget);
    await _back(tester, router);

    await _type(tester, 'midnight');
    expect(find.text('Explore (demo)'), findsOneWidget);
    expect(find.text('Your library'), findsNothing);
    final postRow = find.widgetWithText(PieceRow, 'Midnight Reverie');
    expect(postRow, findsOneWidget);
    expect(find.descendant(of: postRow, matching: find.text('Sarah Chen')), findsOneWidget);
    expect(
      find.descendant(of: postRow, matching: find.widgetWithText(Pill, 'Demo')),
      findsOneWidget,
    );

    await tester.tap(postRow);
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.post('demo-midnight-reverie')}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('case, accents and stray spaces do not matter, and every word must match', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await CompositionRepository(harness.db).create(title: 'Étude in blue', genre: 'Classical');
    await _pumpSearch(tester, harness);

    await _type(tester, '   ETUDE  ');
    expect(find.widgetWithText(PieceRow, 'Étude in blue'), findsOneWidget);

    await _type(tester, 'etude classical');
    expect(find.widgetWithText(PieceRow, 'Étude in blue'), findsOneWidget);

    await _type(tester, 'etude jazz');
    expect(find.widgetWithText(PieceRow, 'Étude in blue'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('genre chips start a search, and a genre result replaces the query', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, favouriteGenres: ['Blues']),
    );
    await _pumpSearch(tester, harness);

    expect(find.text('Start with a genre'), findsOneWidget);
    Finder chip(String label) => find.widgetWithText(ActionChip, label);
    expect(chip('Jazz'), findsOneWidget);
    expect(
      tester.getTopLeft(chip('Blues')).dy,
      lessThanOrEqualTo(tester.getTopLeft(chip('Classical')).dy),
      reason: 'the favourite genre comes first',
    );
    expect(find.byTooltip('Clear search'), findsNothing);

    await tester.tap(chip('Blues'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester), 'Blues');
    expect(find.text('Start with a genre'), findsNothing);
    expect(find.widgetWithText(PieceRow, 'Slow Rain Blues'), findsOneWidget);

    // Part of a genre name finds the genre; tapping it searches for it.
    await _type(tester, 'ja');
    expect(find.text('Genres'), findsOneWidget);
    await tester.tap(chip('Jazz'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester), 'Jazz');
    expect(find.widgetWithText(PieceRow, 'Coffee Shop Boogie'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('people results open the profile tab for you and a demo profile for others', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, displayName: 'Asha', handle: '@asha.plays'),
    );
    final router = await _pumpSearch(tester, harness);

    await _type(tester, 'priya');
    expect(find.text('People'), findsOneWidget);
    final priya = find.widgetWithText(PersonRow, 'Priya Nair');
    await tester.ensureVisible(priya);
    await tester.pumpAndSettle();
    expect(find.descendant(of: priya, matching: find.text('@priya.piano')), findsOneWidget);
    expect(find.descendant(of: priya, matching: find.widgetWithText(Pill, 'Demo')), findsOneWidget);
    await tester.tap(priya);
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.user('@priya.piano')}'), findsOneWidget);
    await _back(tester, router);

    await _type(tester, '@asha');
    final me = find.widgetWithText(PersonRow, 'Asha');
    expect(find.descendant(of: me, matching: find.widgetWithText(Pill, 'You')), findsOneWidget);
    await tester.tap(me);
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.profile}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('no matches names the query, and the clear button starts over', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpSearch(tester, harness);

    await _type(tester, 'zzzz');
    expect(find.text('No matches for “zzzz”'), findsOneWidget);
    expect(find.byType(PieceRow), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester), isEmpty);
    expect(find.text('Start with a genre'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('search controls are large enough and named for screen readers', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    await CompositionRepository(harness.db).create(title: 'Blues for nobody', genre: 'Blues');
    await _pumpSearch(tester, harness);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await _type(tester, 'blues');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('group headings count their results, in landscape too', (tester) async {
    usePhoneScreen(tester, size: const Size(760, 360));
    final harness = TestHarness();
    await CompositionRepository(harness.db).create(title: 'Blues for nobody', genre: 'Blues');
    await _pumpSearch(tester, harness);

    await _type(tester, 'blues');
    Finder count(String heading) =>
        find.descendant(of: find.widgetWithText(SectionLabel, heading), matching: find.text('1'));
    expect(count('Your library'), findsOneWidget);
    expect(count('Explore (demo)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Genres'),
      120,
      scrollable: find
          .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
          .first,
    );
    expect(count('Genres'), findsOneWidget);
    expect(find.text('People'), findsNothing, reason: 'nobody is called blues');
    await disposeTree(tester, harness);
  });
}
