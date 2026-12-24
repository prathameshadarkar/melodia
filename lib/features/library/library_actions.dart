import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/db/database.dart';
import '../../core/models/composition.dart';
import '../../core/music/midi_reader.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/widgets/common.dart';
import '../export/midi_import.dart';

/// Things you can do to a composition from a list or its page. Each one
/// tells the user what happened and, where it makes sense, offers Undo.
class LibraryActions {
  LibraryActions(this.ref, this.context);

  final WidgetRef ref;
  final BuildContext context;

  CompositionRepository get _repo => ref.read(compositionRepositoryProvider);

  /// Creates a draft with the user's defaults and opens it in the studio.
  Future<void> createAndOpen({String? collectionId}) async {
    final settings = ref.read(settingsProvider);
    final router = GoRouter.of(context);
    final created = await _repo.create(
      bpm: settings.defaultBpm,
      instrument: settings.defaultInstrument,
      genre: settings.favouriteGenres.firstOrNull ?? 'Other',
      collectionId: collectionId,
    );
    router.push(Routes.composer(created.id));
  }

  /// Lets the user choose a MIDI file and opens it as a preview, from which
  /// it can be heard and saved. Says why if the file can't be used.
  Future<void> importMidi() async {
    final router = GoRouter.of(context);
    try {
      final picked = await ref.read(midiFilePickerProvider).pick();
      if (picked == null) return;
      final midi = readMidiFile(picked.bytes);
      if (midi.notes.isEmpty) {
        throw FormatException(
          midi.drumNotesSkipped > 0
              ? 'That MIDI file has only drums, which Melodia has no sounds for.'
              : 'That MIDI file has no notes in it.',
        );
      }
      router.push(Routes.import, extra: fileImportFromMidi(midi, fileName: picked.name));
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message);
    } catch (e) {
      debugPrint('Melodia: MIDI import failed: $e');
      if (context.mounted) showSnack(context, 'That file could not be opened.');
    }
  }

  Future<void> duplicate(Composition c) async {
    final copy = await _repo.duplicate(c.id);
    if (copy != null && context.mounted) showSnack(context, 'Duplicated as "${copy.title}"');
  }

  /// Deletes at once and offers Undo, which also re-attaches voice memos.
  Future<void> delete(Composition c) async {
    final transport = ref.read(transportProvider);
    if (transport.isPlayingId(c.id)) transport.stop();
    final memos = ref.read(memoRepositoryProvider);
    final repo = _repo;
    final attached = await memos.getFor(c.id);
    await repo.delete(c.id);
    if (!context.mounted) return;
    showSnack(
      context,
      'Deleted "${c.title}"',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await repo.insertRaw(c);
          for (final memo in attached) {
            await memos.attach(memo.id, c.id);
          }
        },
      ),
    );
  }

  Future<void> setStatus(Composition c, CompositionStatus status) async {
    final repo = _repo;
    await repo.setStatus(c.id, status);
    if (!context.mounted) return;
    final message = switch (status) {
      CompositionStatus.published =>
        'Published on this device. It now shows on your profile and in Explore.',
      CompositionStatus.archived => 'Archived "${c.title}"',
      CompositionStatus.draft =>
        c.status == CompositionStatus.archived ? 'Restored to drafts' : 'Moved back to drafts',
    };
    showSnack(
      context,
      message,
      action: SnackBarAction(label: 'Undo', onPressed: () => repo.setStatus(c.id, c.status)),
    );
  }

  /// Asks which collection [c] belongs in.
  Future<void> moveToCollection(Composition c) async {
    final repo = _repo;
    final choice = await showModalBottomSheet<_CollectionChoice>(
      context: context,
      showDragHandle: true,
      builder: (context) => _CollectionSheet(current: c.collectionId),
    );
    if (choice == null) return;
    var target = choice.id;
    if (choice.createNew) {
      if (!context.mounted) return;
      final name = await promptText(
        context,
        title: 'New collection',
        hint: 'Name',
        confirmLabel: 'Create',
        maxLength: 40,
      );
      if (name == null || name.isEmpty) return;
      target = (await repo.createCollection(name)).id;
    }
    await repo.setCollection(c.id, target);
  }
}

class _CollectionChoice {
  const _CollectionChoice(this.id, {this.createNew = false});

  final String? id;
  final bool createNew;
}

class _CollectionSheet extends ConsumerWidget {
  const _CollectionSheet({required this.current});

  final String? current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(collectionsProvider).value ?? const <CollectionRow>[];
    Widget tile(String title, String? id, {IconData icon = Icons.folder_outlined}) {
      final selected = id == current;
      return ListTile(
        leading: Icon(icon),
        title: Text(title),
        selected: selected,
        trailing: selected ? const Icon(Icons.check_rounded, semanticLabel: 'Current') : null,
        onTap: () => Navigator.pop(context, _CollectionChoice(id)),
      );
    }

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Move to collection', style: Theme.of(context).textTheme.titleMedium),
          ),
          tile('No collection', null, icon: Icons.folder_off_outlined),
          for (final c in collections) tile(c.name, c.id),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('New collection'),
            onTap: () => Navigator.pop(context, const _CollectionChoice(null, createNew: true)),
          ),
        ],
      ),
    );
  }
}
