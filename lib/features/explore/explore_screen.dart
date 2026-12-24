import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/widgets/common.dart';
import 'feed_logic.dart';
import 'feed_providers.dart';
import 'widgets/feed_post_row.dart';
import 'widgets/info_note.dart';

/// The Explore tab: a feed of the sample posts that ship with the app,
/// mixed with whatever the user has published, with a genre filter.
///
/// Melodia has no server, so nothing here comes from other people. The
/// notice at the top says so, and every sample post carries a "Demo" pill.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  /// The genre being shown; null shows everything.
  String? _genre;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final library = ref.watch(compositionsProvider).value ?? const <Composition>[];
    final liked = ref.watch(likedPostsProvider).value ?? const <String>{};
    final stored = ref.watch(commentCountsProvider).value ?? const <String, int>{};
    final entries = buildFeed(
      library: library,
      demoPosts: ref.watch(demoFeedProvider),
      me: FeedAuthor.fromSettings(settings),
      genre: _genre,
    );
    final genres = orderedGenres(settings.favouriteGenres);
    final genre = _genre;
    final now = DateTime.now();

    // Rows 0 and 1 are the notice and the genre chips; posts follow.
    const leading = 2;

    return Scaffold(
      body: SafeArea(
        // The tab bar under this screen takes care of the bottom edge.
        bottom: false,
        child: ContentWidth(
          maxWidth: 840,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Explore',
                subtitle: 'Sample posts, and anything you publish',
                actions: [
                  IconButton(
                    tooltip: 'Search',
                    onPressed: () => context.push(Routes.search),
                    icon: const Icon(Icons.search_rounded),
                  ),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(top: 6, bottom: 32),
                  itemCount: leading + (entries.isEmpty ? 1 : entries.length),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return const Padding(
                        padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: MCard(
                          padding: EdgeInsets.all(14),
                          child: InfoNote(
                            'These are sample posts that ship with the app. Melodia '
                            'has no server, so nothing here is from real people. '
                            'What you publish shows up here too, on this device only.',
                            icon: Icons.science_outlined,
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return _GenreChips(
                        genres: genres,
                        selected: genre,
                        onSelected: (g) => setState(() => _genre = g),
                      );
                    }
                    if (entries.isEmpty) {
                      return EmptyState(
                        icon: Icons.music_off_rounded,
                        title: 'No $genre posts',
                        message:
                            'None of the sample posts or your published pieces are '
                            'filed under $genre. Pick another genre, or show them all.',
                        action: OutlinedButton(
                          onPressed: () => setState(() => _genre = null),
                          child: const Text('Show all genres'),
                        ),
                      );
                    }
                    final entry = entries[index - leading];
                    return FeedPostRow(
                      key: ValueKey(entry.id),
                      entry: entry,
                      liked: liked.contains(entry.id),
                      storedComments: stored[entry.id] ?? 0,
                      now: now,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "All" and one chip per genre, in a row that scrolls sideways.
class _GenreChips extends StatelessWidget {
  const _GenreChips({required this.genres, required this.selected, required this.onSelected});

  final List<String> genres;

  /// The chosen genre; null means "All".
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, String? value) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected == value,
        // The tick says "selected" without relying on the fill colour.
        showCheckmark: true,
        // Tapping the chosen genre again goes back to everything.
        onSelected: (on) => onSelected(on ? value : null),
      ),
    );

    return Semantics(
      container: true,
      label: 'Filter by genre',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
        child: Row(children: [chip('All', null), for (final g in genres) chip(g, g)]),
      ),
    );
  }
}
