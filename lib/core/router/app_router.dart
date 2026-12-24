import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/comments/comments_screen.dart';
import '../../features/composer/composer_screen.dart';
import '../../features/ear_training/ear_training_screen.dart';
import '../../features/explore/explore_screen.dart';
import '../../features/export/export_screen.dart';
import '../../features/export/import_screen.dart';
import '../../features/score/score_screen.dart';
import '../../features/export/midi_import.dart';
import '../../features/instruments/instruments_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/metronome/metronome_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/piano_roll/piano_roll_screen.dart';
import '../../features/player/composition_screen.dart';
import '../../features/practice/practice_play_screen.dart';
import '../../features/practice/practice_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/settings/latency_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/home_shell.dart';
import '../../features/stats/stats_screen.dart';
import '../../features/theory/theory_screen.dart';
import '../../features/voice_memos/memos_screen.dart';
import '../providers.dart';
import '../widgets/common.dart';
import 'routes.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// All navigation. The four tabs keep their own state; everything else
/// opens full-screen above them.
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.library,
    redirect: (context, state) {
      // First launch goes through onboarding; afterwards it is never shown.
      final onboarded = ref.read(settingsProvider).onboarded;
      final atOnboarding = state.matchedLocation == Routes.onboarding;
      if (!onboarded && !atOnboarding) return Routes.onboarding;
      if (onboarded && atOnboarding) return Routes.library;
      return null;
    },
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(),
      body: EmptyState(
        icon: Icons.explore_off_rounded,
        title: 'Nothing here',
        message: "That page doesn't exist.",
        action: FilledButton(
          onPressed: () => context.go(Routes.library),
          child: const Text('Go to library'),
        ),
      ),
    ),
    routes: [
      GoRoute(path: Routes.onboarding, builder: (context, state) => const OnboardingScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.library, builder: (context, state) => const LibraryScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.practice, builder: (context, state) => const PracticeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.explore, builder: (context, state) => const ExploreScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.profile, builder: (context, state) => const ProfileScreen()),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/composer/:id',
        builder: (context, state) => ComposerScreen(compositionId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'roll',
            builder: (context, state) =>
                PianoRollScreen(compositionId: state.pathParameters['id']!),
          ),
        ],
      ),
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
        path: '/comments/:target',
        builder: (context, state) => CommentsScreen(
          targetId: state.pathParameters['target']!,
          title: state.uri.queryParameters['title'],
        ),
      ),
      GoRoute(
        path: '/user/:handle',
        builder: (context, state) => ProfileScreen(handle: state.pathParameters['handle']),
      ),
      GoRoute(path: Routes.search, builder: (context, state) => const SearchScreen()),
      GoRoute(path: Routes.instruments, builder: (context, state) => const InstrumentsScreen()),
      GoRoute(path: Routes.earTraining, builder: (context, state) => const EarTrainingScreen()),
      GoRoute(path: Routes.stats, builder: (context, state) => const StatsScreen()),
      GoRoute(
        path: Routes.settings,
        builder: (context, state) => const SettingsScreen(),
        routes: [GoRoute(path: 'latency', builder: (context, state) => const LatencyScreen())],
      ),
      GoRoute(
        path: '/metronome',
        builder: (context, state) =>
            MetronomeScreen(compositionId: state.uri.queryParameters['composition']),
      ),
      GoRoute(
        path: '/theory',
        builder: (context, state) =>
            TheoryScreen(compositionId: state.uri.queryParameters['composition']),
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
        path: '/memos',
        builder: (context, state) => MemosScreen(attachTo: state.uri.queryParameters['attachTo']),
      ),
      GoRoute(
        path: '/score',
        builder: (context, state) => ScoreScreen(
          compositionId: state.uri.queryParameters['composition'],
          melodyId: state.uri.queryParameters['melody'],
          postId: state.uri.queryParameters['post'],
        ),
      ),
      GoRoute(
        path: Routes.import,
        builder: (context, state) => switch (state.extra) {
          // A MIDI file chosen in the library.
          final FileImport file => ImportScreen.file(file: file),
          _ => ImportScreen(data: state.uri.queryParameters['d']),
        },
      ),
    ],
  );
});
