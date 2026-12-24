import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../explore/data/demo_feed.dart';
import '../explore/feed_logic.dart';
import '../explore/feed_providers.dart';
import '../explore/widgets/rows.dart';
import 'search_logic.dart';

/// Search across the user's library, the sample posts in Explore, genre
/// names and people (the user and the demo authors). Results come grouped,
/// and anything that is sample content is marked "Demo".
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    // The controller also reports cursor moves; only new text matters.
    if (_controller.text != _query) setState(() => _query = _controller.text);
  }

  /// Replaces whatever was typed with [text], cursor at the end.
  void _setQuery(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final library = ref.watch(compositionsProvider).value ?? const <Composition>[];
    final typed = _query.trim();
    final canGoBack = ModalRoute.of(context)?.canPop ?? false;

    final Widget body;
    if (typed.isEmpty) {
      body = _QuickStarts(genres: orderedGenres(settings.favouriteGenres), onGenre: _setQuery);
    } else {
      final results = search(
        query: typed,
        library: library,
        posts: ref.watch(demoFeedProvider),
        people: [
          SearchPerson(
            name: settings.displayName,
            handle: settings.handle,
            emoji: settings.avatarEmoji,
            color: settings.avatarColor,
            isUser: true,
          ),
          for (final author in kDemoAuthors) SearchPerson.demo(author),
        ],
      );
      body = results.isEmpty
          ? EmptyState(
              icon: Icons.search_off_rounded,
              title: 'No matches for “$typed”',
              message:
                  'Check the spelling, or try a title, a genre such as Jazz, or '
                  'a name.',
            )
          : _Results(results: results, onGenre: _setQuery);
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: Padding(
          // The back button gives the left margin when there is one.
          padding: EdgeInsets.only(left: canGoBack ? 0 : 16, right: 12),
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: context.text.bodyLarge,
            decoration: InputDecoration(
              hintText: 'Search pieces, genres and people',
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _controller.clear();
                        _focus.requestFocus();
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
      ),
      body: SafeArea(child: ContentWidth(child: body)),
    );
  }
}

/// What the screen shows before anything is typed: a genre to start from.
class _QuickStarts extends StatelessWidget {
  const _QuickStarts({required this.genres, required this.onGenre});

  final List<String> genres;
  final ValueChanged<String> onGenre;

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        const SectionLabel('Start with a genre'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final genre in genres)
              ActionChip(label: Text(genre), onPressed: () => onGenre(genre)),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Search looks through your library, the sample posts in Explore, '
          'genres and people. Everything stays on this device.',
          style: context.text.bodyMedium,
        ),
      ],
    );
  }
}

/// The groups that found something, each under a heading with its count.
class _Results extends StatelessWidget {
  const _Results({required this.results, required this.onGenre});

  final SearchResults results;
  final ValueChanged<String> onGenre;

  static String _status(CompositionStatus status) => switch (status) {
    CompositionStatus.draft => 'Draft',
    CompositionStatus.published => 'Published',
    CompositionStatus.archived => 'Archived',
  };

  @override
  Widget build(BuildContext context) {
    final compositions = results.compositions;
    final posts = results.posts;
    final genres = results.genres;
    final people = results.people;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        if (compositions.isNotEmpty) ...[
          _GroupHeading('Your library', compositions.length),
          for (final (i, c) in compositions.indexed)
            PieceRow(
              composition: c,
              facts: [Fact(_status(c.status))],
              divider: i < compositions.length - 1,
              onTap: () => context.push(Routes.composition(c.id)),
            ),
        ],
        if (posts.isNotEmpty) ...[
          _GroupHeading('Explore (demo)', posts.length),
          for (final (i, p) in posts.indexed)
            PieceRow(
              composition: p.composition,
              byline: p.author.name,
              demo: true,
              divider: i < posts.length - 1,
              onTap: () => context.push(Routes.post(p.id)),
            ),
        ],
        if (genres.isNotEmpty) ...[
          _GroupHeading('Genres', genres.length),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final genre in genres)
                  ActionChip(
                    label: Text(genre),
                    tooltip: 'Search for $genre',
                    onPressed: () => onGenre(genre),
                  ),
              ],
            ),
          ),
        ],
        if (people.isNotEmpty) ...[
          _GroupHeading('People', people.length),
          for (final (i, person) in people.indexed)
            PersonRow(
              name: person.name,
              handle: person.handle,
              emoji: person.emoji,
              color: person.color,
              tag: person.isUser ? const Pill('You') : const DemoPill(),
              divider: i < people.length - 1,
              onTap: () => person.isUser
                  ? context.go(Routes.profile)
                  : context.push(Routes.user(person.handle)),
            ),
        ],
      ],
    );
  }
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.title, this.count);

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: SectionLabel(
        title,
        trailing: Text(
          '$count',
          semanticsLabel: '$count ${count == 1 ? 'result' : 'results'}',
          style: context.numeral(13, weight: FontWeight.w500, color: context.colors.textMuted),
        ),
      ),
    );
  }
}
