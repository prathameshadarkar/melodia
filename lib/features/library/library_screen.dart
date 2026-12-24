import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/db/database.dart';
import '../../core/models/composition.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'collection_screen.dart';
import 'composition_card.dart';
import 'library_actions.dart';

enum LibrarySort {
  recent('Recently edited'),
  title('Title, A to Z'),
  longest('Longest first'),
  mostPlayed('Most played');

  const LibrarySort(this.label);

  final String label;
}

/// Filters by [query] (title, genre or description) and sorts.
List<Composition> arrangeLibrary(
  Iterable<Composition> compositions, {
  String query = '',
  LibrarySort sort = LibrarySort.recent,
}) {
  final q = query.trim().toLowerCase();
  final list = [
    for (final c in compositions)
      if (q.isEmpty ||
          c.title.toLowerCase().contains(q) ||
          c.genre.toLowerCase().contains(q) ||
          c.description.toLowerCase().contains(q))
        c,
  ];
  switch (sort) {
    case LibrarySort.recent:
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    case LibrarySort.title:
      list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySort.longest:
      list.sort((a, b) => b.duration.compareTo(a.duration));
    case LibrarySort.mostPlayed:
      list.sort((a, b) => b.playCount.compareTo(a.playCount));
  }
  return list;
}

/// Your compositions: drafts, published pieces and collections, with a
/// filter, sorting and swipe actions.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

/// The menu choice that isn't a sort order.
const String _importMidi = 'import-midi';

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _filter = TextEditingController();
  LibrarySort _sort = LibrarySort.recent;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(compositionsProvider);
    final all = async.value ?? const <Composition>[];
    final arranged = arrangeLibrary(all, query: _filter.text, sort: _sort);
    final drafts = [
      for (final c in arranged)
        if (c.status == CompositionStatus.draft) c,
    ];
    final published = [
      for (final c in arranged)
        if (c.status == CompositionStatus.published) c,
    ];
    final archived = [
      for (final c in arranged)
        if (c.status == CompositionStatus.archived) c,
    ];
    final filtering = _filter.text.trim().isNotEmpty;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => LibraryActions(ref, context).createAndOpen(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('New melody'),
        ),
        body: SafeArea(
          bottom: false,
          child: ContentWidth(
            maxWidth: 840,
            child: Column(
              children: [
                PageHeader(
                  title: 'Library',
                  subtitle: _summary(all),
                  actions: [
                    IconButton(
                      tooltip: 'Search everything',
                      onPressed: () => context.push(Routes.search),
                      icon: const Icon(Icons.search_rounded),
                    ),
                    IconButton(
                      tooltip: 'Voice memos',
                      onPressed: () => context.push(Routes.memos()),
                      icon: const Icon(Icons.mic_none_rounded),
                    ),
                    PopupMenuButton<Object>(
                      tooltip: 'Sort and import',
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (choice) {
                        if (choice is LibrarySort) {
                          setState(() => _sort = choice);
                        } else {
                          LibraryActions(ref, context).importMidi();
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: _importMidi,
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.file_open_outlined),
                            title: Text('Import a MIDI file'),
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          enabled: false,
                          height: 36,
                          child: Text('Sort by', style: context.text.labelMedium),
                        ),
                        for (final s in LibrarySort.values)
                          CheckedPopupMenuItem(value: s, checked: s == _sort, child: Text(s.label)),
                      ],
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
                  child: TextField(
                    controller: _filter,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Filter by title or genre',
                      prefixIcon: const Icon(Icons.filter_list_rounded),
                      suffixIcon: filtering
                          ? IconButton(
                              tooltip: 'Clear filter',
                              onPressed: () => setState(_filter.clear),
                              icon: const Icon(Icons.close_rounded),
                            )
                          : null,
                    ),
                  ),
                ),
                TabBar(
                  tabs: [
                    Tab(text: 'Drafts ${drafts.length}'),
                    Tab(text: 'Published ${published.length}'),
                    const Tab(text: 'Collections'),
                  ],
                ),
                Expanded(
                  child: async.isLoading && all.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : TabBarView(
                          children: [
                            _CompositionList(
                              compositions: drafts,
                              archived: archived,
                              filtering: filtering,
                              empty: const EmptyState(
                                icon: Icons.piano_rounded,
                                title: 'No drafts yet',
                                message:
                                    'Start a melody and it is saved here as you play. '
                                    'Nothing leaves your phone.',
                              ),
                            ),
                            _CompositionList(
                              compositions: published,
                              filtering: filtering,
                              empty: const EmptyState(
                                icon: Icons.public_rounded,
                                title: 'Nothing published',
                                message:
                                    'Publish a draft from its menu to show it on your '
                                    'profile and in Explore. It stays on this device.',
                              ),
                            ),
                            _Collections(all: all),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _summary(List<Composition> all) {
    if (all.isEmpty) return 'Your melodies live here';
    final minutes = all.fold<Duration>(Duration.zero, (sum, c) => sum + c.duration);
    final pieces = '${all.length} ${all.length == 1 ? 'piece' : 'pieces'}';
    return '$pieces, ${formatDuration(minutes)} of music';
  }
}

class _CompositionList extends StatelessWidget {
  const _CompositionList({
    required this.compositions,
    required this.empty,
    required this.filtering,
    this.archived = const [],
  });

  final List<Composition> compositions;
  final List<Composition> archived;
  final Widget empty;
  final bool filtering;

  @override
  Widget build(BuildContext context) {
    if (compositions.isEmpty && archived.isEmpty) {
      return filtering
          ? const EmptyState(
              icon: Icons.filter_list_off_rounded,
              title: 'No matches',
              message: 'Nothing here matches the filter. Clear it to see everything.',
            )
          : empty;
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final c in compositions) CompositionCard(key: ValueKey(c.id), composition: c),
        if (archived.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 20),
              title: Text('Archived ${archived.length}', style: context.text.titleSmall),
              children: [
                for (final c in archived) CompositionCard(key: ValueKey(c.id), composition: c),
              ],
            ),
          ),
      ],
    );
  }
}

class _Collections extends ConsumerWidget {
  const _Collections({required this.all});

  final List<Composition> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(collectionsProvider).value ?? const <CollectionRow>[];
    Future<void> create() async {
      final name = await promptText(
        context,
        title: 'New collection',
        hint: 'Name',
        confirmLabel: 'Create',
        maxLength: 40,
      );
      if (name != null && name.isNotEmpty) {
        await ref.read(compositionRepositoryProvider).createCollection(name);
      }
    }

    if (collections.isEmpty) {
      return EmptyState(
        icon: Icons.folder_open_rounded,
        title: 'No collections',
        message: 'Group related pieces, like an album or a set of exercises.',
        action: FilledButton.icon(
          onPressed: create,
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('New collection'),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final collection in collections)
          Builder(
            builder: (context) {
              final count = all.where((c) => c.collectionId == collection.id).length;
              return ListRow(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => CollectionScreen(collectionId: collection.id)),
                ),
                semanticLabel:
                    '${collection.name}, $count ${count == 1 ? 'piece' : 'pieces'}. Open',
                child: Row(
                  children: [
                    Icon(Icons.folder_rounded, color: context.colors.primaryText),
                    const SizedBox(width: 16),
                    Expanded(child: Text(collection.name, style: context.serif(19))),
                    Text('$count', style: context.numeral(15, color: context.colors.textMuted)),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, color: context.colors.textMuted),
                  ],
                ),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: create,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('New collection'),
            ),
          ),
        ),
      ],
    );
  }
}
