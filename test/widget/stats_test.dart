import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/activity_repositories.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/stats/stats_screen.dart';

import '../helpers/test_app.dart';

/// "Now" for every test: Thursday 24 December 2026, mid-afternoon.
final now = DateTime(2026, 12, 24, 15, 30);

/// The stats screen under a router, with a stand-in for the Practice tab.
Widget statsApp(TestHarness harness, {AppThemeMode theme = AppThemeMode.dark}) {
  final router = GoRouter(
    initialLocation: Routes.stats,
    routes: [
      GoRoute(path: Routes.stats, builder: (_, _) => const StatsScreen()),
      GoRoute(
        path: Routes.practice,
        builder: (_, _) => const Scaffold(body: Center(child: Text('Practice stand-in'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    overrides: [...harness.overrides, statsClockProvider.overrideWithValue(() => now)],
    child: MaterialApp.router(theme: buildTheme(theme), routerConfig: router),
  );
}

/// Three days running up to today, and one older day.
Future<void> seed(TestHarness harness) async {
  final sessions = SessionRepository(harness.db);
  await sessions.log(
    kind: SessionKind.practice,
    label: 'Ode to Joy',
    startedAt: DateTime(2026, 12, 24, 9),
    durationSeconds: 720,
    notesPlayed: 100,
    accuracy: 0.9,
  );
  await sessions.log(
    kind: SessionKind.ear,
    label: 'Intervals',
    startedAt: DateTime(2026, 12, 23, 20),
    durationSeconds: 300,
    accuracy: 0.7,
  );
  await sessions.log(
    kind: SessionKind.compose,
    startedAt: DateTime(2026, 12, 22, 7, 30),
    durationSeconds: 600,
    notesPlayed: 1150,
  );
  await sessions.log(
    kind: SessionKind.practice,
    label: 'Scales',
    startedAt: DateTime(2026, 12, 19, 18),
    durationSeconds: 45,
    notesPlayed: 30,
  );
}

void main() {
  // Every test opens its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('shows the totals, the streak and the week from the logged sessions', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    await seed(harness);
    await tester.pumpWidget(statsApp(harness));
    await tester.pump();
    await tester.pump();

    expect(find.text('Stats and streaks'), findsOneWidget);
    // The streak card: three days in a row, which is also the best.
    expect(find.bySemanticsLabel('Current streak: 3 days.'), findsOneWidget);
    expect(find.bySemanticsLabel('Best streak: 3 days.'), findsOneWidget);
    expect(find.text('days in a row'), findsOneWidget);
    expect(find.text('Today is counted.'), findsOneWidget);

    // 12 + 5 + 10 + 1 minutes, all inside the last seven days.
    expect(find.bySemanticsLabel('This week: 28 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('All time: 28 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Sessions: 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Notes played: 1,280'), findsOneWidget);
    expect(find.bySemanticsLabel('Average accuracy: 80 percent'), findsOneWidget);

    // One bar for each of the last seven days, described in words.
    expect(find.bySemanticsLabel('Thursday, today, 12 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Wednesday, 5 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Tuesday, 10 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Monday, 0 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Sunday, 0 minutes'), findsOneWidget);
    expect(find.bySemanticsLabel('Saturday, 1 minute'), findsOneWidget);
    expect(find.bySemanticsLabel('Friday, 0 minutes'), findsOneWidget);

    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('the calendar marks practised days and steps through months', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    await seed(harness);
    await tester.pumpWidget(statsApp(harness));
    await tester.pump();
    await tester.pump();

    await tester.ensureVisible(find.byTooltip('Previous month'));
    await tester.pump();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.bySemanticsLabel('Thursday, December 24, 2026, today, practised'), findsOneWidget);
    expect(find.bySemanticsLabel('Wednesday, December 23, 2026, practised'), findsOneWidget);
    expect(find.bySemanticsLabel('Monday, December 21, 2026, no practice'), findsOneWidget);
    expect(find.bySemanticsLabel('Saturday, December 19, 2026, practised'), findsOneWidget);
    // Days still to come are not called missed.
    expect(find.bySemanticsLabel('Friday, December 25, 2026'), findsOneWidget);
    // The legend explains the two marks in words.
    expect(find.text('Practised'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);

    IconButton next() => tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip('Next month'), matching: find.byType(IconButton)),
    );
    expect(next().onPressed, isNull, reason: 'there is no month after the current one');

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump();
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.bySemanticsLabel('Sunday, November 1, 2026, no practice'), findsOneWidget);
    expect(next().onPressed, isNotNull);

    await tester.tap(find.byTooltip('Next month'));
    await tester.pump();
    expect(find.text('December 2026'), findsOneWidget);
    expect(next().onPressed, isNull);

    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('lists recent sessions, newest first, with their facts', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await seed(harness);
    await tester.pumpWidget(statsApp(harness));
    await tester.pump();
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Scales'), 300);
    await tester.pump();

    expect(find.text('Recent sessions'), findsOneWidget);
    for (final title in ['Ode to Joy', 'Intervals', 'Scales']) {
      expect(find.text(title), findsOneWidget);
    }
    // A session logged without a title is named after its kind, once.
    expect(find.text('Composing'), findsOneWidget);
    expect(find.text('Practice'), findsNWidgets(2));
    expect(find.text('Ear training'), findsOneWidget);
    expect(find.text('12 min'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
    expect(find.text('Under 1 min'), findsOneWidget);
    expect(find.text('90% accuracy'), findsOneWidget);
    expect(find.text('70% accuracy'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Dec 19'), findsOneWidget);

    final ode = tester.getTopLeft(find.text('Ode to Joy')).dy;
    final intervals = tester.getTopLeft(find.text('Intervals')).dy;
    final scales = tester.getTopLeft(find.text('Scales')).dy;
    expect(ode, lessThan(intervals));
    expect(intervals, lessThan(scales));
    await disposeTree(tester, harness);
  });

  testWidgets('a broken streak and unscored sessions are said plainly', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    final sessions = SessionRepository(harness.db);
    // Two days in a row, ending the day before yesterday.
    await sessions.log(
      kind: SessionKind.compose,
      startedAt: DateTime(2026, 12, 22, 9),
      durationSeconds: 60,
    );
    await sessions.log(
      kind: SessionKind.compose,
      startedAt: DateTime(2026, 12, 21, 9),
      durationSeconds: 60,
    );
    await tester.pumpWidget(statsApp(harness));
    await tester.pump();
    await tester.pump();

    expect(find.bySemanticsLabel('Current streak: 0 days.'), findsOneWidget);
    expect(find.bySemanticsLabel('Best streak: 2 days.'), findsOneWidget);
    expect(find.text('Practise today to start a streak.'), findsOneWidget);
    expect(find.bySemanticsLabel('Average accuracy: None scored yet'), findsOneWidget);
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('with no sessions it points to the Practice tab', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await tester.pumpWidget(statsApp(harness));
    await tester.pump();
    await tester.pump();

    expect(find.text('No practice yet'), findsOneWidget);
    expect(find.textContaining('Practice tab'), findsOneWidget);
    await tester.tap(find.text('Go to Practice'));
    await tester.pumpAndSettle();
    expect(find.text('Practice stand-in'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side, a tablet and the light theme', (tester) async {
    for (final size in const [Size(760, 360), Size(1024, 768), Size(360, 760)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness();
      await seed(harness);
      await tester.pumpWidget(statsApp(harness, theme: AppThemeMode.light));
      await tester.pump();
      await tester.pump();
      expect(find.text('December 2026'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Scales'), 300);
      expect(tester.takeException(), isNull);
      await disposeTree(tester, harness);
    }
  });
}
