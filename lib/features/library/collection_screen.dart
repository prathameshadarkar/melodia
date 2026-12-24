import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/widgets/common.dart';
import 'composition_card.dart';
import 'library_actions.dart';

/// The pieces filed in one collection, with rename and delete.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({super.key, required this.collectionId});

  final String collectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final collection = collections.where((c) => c.id == collectionId).firstOrNull;
    final all = ref.watch(compositionsProvider).value ?? const <Composition>[];
    final pieces = [
      for (final c in all)
        if (c.collectionId == collectionId) c,
    ];
    final repo = ref.read(compositionRepositoryProvider);

    if (collection == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.folder_off_outlined,
          title: 'Collection not found',
          message: 'It may have been deleted.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(collection.name),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Collection actions',
            onSelected: (value) async {
              if (value == 'rename') {
                final name = await promptText(
                  context,
                  title: 'Rename collection',
                  initial: collection.name,
                  maxLength: 40,
                );
                if (name != null && name.isNotEmpty) {
                  await repo.renameCollection(collectionId, name);
                }
              } else {
                final ok = await confirm(
                  context,
                  title: 'Delete this collection?',
                  message:
                      'The ${pieces.length} ${pieces.length == 1 ? 'piece' : 'pieces'} in it '
                      'stay in your library.',
                  confirmLabel: 'Delete',
                  destructive: true,
                );
                if (!ok) return;
                await repo.deleteCollection(collectionId);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete collection')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => LibraryActions(ref, context).createAndOpen(collectionId: collectionId),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New melody here'),
      ),
      body: pieces.isEmpty
          ? const EmptyState(
              icon: Icons.folder_open_rounded,
              title: 'Nothing here yet',
              message:
                  'Start a new melody here, or use "Move to collection" in any '
                  "piece's menu.",
            )
          : ContentWidth(
              maxWidth: 840,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  for (final c in pieces)
                    CompositionCard(key: ValueKey(c.id), composition: c, swipe: false),
                ],
              ),
            ),
    );
  }
}
