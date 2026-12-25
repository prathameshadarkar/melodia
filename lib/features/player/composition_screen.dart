import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/audio/transport.dart';
import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/db/database.dart';
import '../../core/models/composition.dart';
import '../../core/music/score.dart';
import '../../core/music/tempo.dart';
import '../../core/music/theory.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/melody_roll.dart';
import '../../core/widgets/playback_tracker.dart';
import '../explore/data/demo_feed.dart';
import '../library/library_actions.dart';
import '../theory/chord_insert.dart';
import '../theory/key_picker.dart';

/// A composition's page: a big player with the melody and a seek bar, what
/// the piece is, and what you can do with it. Shows either one of your own
/// compositions or a demo post from Explore.
class CompositionScreen extends ConsumerStatefulWidget {
  const CompositionScreen({super.key, required String this.compositionId}) : postId = null;

  const CompositionScreen.post({super.key, required String this.postId}) : compositionId = null;

  final String? compositionId;
  final String? postId;

  @override
  ConsumerState<CompositionScreen> createState() => _CompositionScreenState();
}

class _CompositionScreenState extends ConsumerState<CompositionScreen>
    with SingleTickerProviderStateMixin {
  late final Transport _transport;
  late final PlaybackTracker _tracker;
  FeedPost? _post;

  /// Where Play starts from: 0, or where it was paused or dragged to.
  double _resume = 0;
  double? _dragging;

  String get _id => widget.compositionId ?? widget.postId!;

  bool get _isPost => widget.postId != null;

  @override
  void initState() {
    super.initState();
    if (_isPost) {
      _post = demoFeed(DateTime.now()).where((p) => p.id == widget.postId).firstOrNull;
    }
    _transport = ref.read(transportProvider);
    _tracker = PlaybackTracker(transport: _transport, vsync: this, playId: _id);
  }

  @override
  void dispose() {
    if (_transport.isPlayingId(_id)) _transport.stop();
    _tracker.dispose();
    super.dispose();
  }

  Future<void> _play(Composition c, {double? from}) async {
    var start = from ?? _resume;
    if (start >= c.lengthBeats - 0.01) start = 0;
    if (!_isPost && start == 0) {
      ref.read(compositionRepositoryProvider).incrementPlayCount(c.id);
    }
    final finished = await _transport.play(
      id: _id,
      notes: c.notes,
      bpm: c.bpm.toDouble(),
      instrument: c.instrument,
      startBeat: start,
      beatsPerBar: c.beatsPerBar,
    );
    if (finished && mounted) setState(() => _resume = 0);
  }

  void _pause() {
    final at = _tracker.position.value;
    _transport.stop();
    if (at != null) setState(() => _resume = at.clamp(0, double.infinity));
  }

  @override
  Widget build(BuildContext context) {
    final Composition? c;
    if (_isPost) {
      c = _post?.composition;
    } else {
      final async = ref.watch(compositionProvider(widget.compositionId!));
      if (async.isLoading && !async.hasValue) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      c = async.value;
    }
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.search_off_rounded,
          title: 'Not found',
          message: 'This piece is no longer here.',
        ),
      );
    }
    final piece = c;

    return Scaffold(
      appBar: AppBar(
        actions: [
          // In the bar rather than on the page, so the player and the
          // actions under it stay on the first screen.
          IconButton(
            tooltip: 'Sheet music',
            onPressed: piece.notes.isEmpty
                ? null
                : () {
                    _transport.stop();
                    context.push(
                      _isPost ? Routes.score(postId: _id) : Routes.score(compositionId: _id),
                    );
                  },
            icon: const Icon(Icons.queue_music_rounded),
          ),
          if (!_isPost) _menu(piece),
        ],
      ),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              _heading(piece),
              const SizedBox(height: 20),
              _player(piece),
              const SizedBox(height: 20),
              if (_isPost) ..._postActions(piece) else ..._ownActions(piece),
            ],
          ),
        ),
      ),
    );
  }

  // ---- heading ----------------------------------------------------------

  Widget _heading(Composition c) {
    final colors = context.colors;
    final settings = ref.watch(settingsProvider);
    final post = _post;
    final key = c.keyRoot == null ? null : keyName(c.keyRoot!, ScaleType.byId(c.scale));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EmojiAvatar(emoji: c.coverEmoji, size: 84, radius: 24),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(c.title, style: context.serif(28))),
              const SizedBox(height: 4),
              if (post != null)
                InkWell(
                  onTap: () => context.push(Routes.user(post.author.handle)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('by ${post.author.name}', style: context.text.bodyMedium),
                        const Pill('Demo'),
                      ],
                    ),
                  ),
                )
              else
                Text('by ${settings.displayName}', style: context.text.bodyMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: tempoMarking(c.bpm), style: context.marking(size: 17)),
                        TextSpan(
                          text: '  ${c.bpm}',
                          style: context.numeral(14, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Text(c.timeSignature, style: context.numeral(14, color: colors.textSecondary)),
                  Text(c.genre, style: context.text.bodyMedium),
                  Text(c.instrument.label, style: context.text.bodyMedium),
                  ?(key == null ? null : Text(key, style: context.text.bodyMedium)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- player -----------------------------------------------------------

  Widget _player(Composition c) {
    final colors = context.colors;
    final length = c.lengthBeats;
    final secondsPerBeat = 60 / c.bpm;
    String clock(double beats) =>
        formatDuration(Duration(milliseconds: (beats * secondsPerBeat * 1000).round()));

    return MCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        children: [
          MelodyRoll(
            notes: c.notes,
            playId: _id,
            height: 150,
            beatsPerBar: c.barBeats,
            emptyLabel: 'No notes yet. Open the studio to record some.',
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<double?>(
            valueListenable: _tracker.position,
            builder: (context, live, _) {
              final at = (_dragging ?? live ?? _resume).clamp(0.0, length);
              return Column(
                children: [
                  Slider(
                    value: length == 0 ? 0 : at,
                    max: length == 0 ? 1 : length,
                    semanticFormatterCallback: (v) => '${clock(v)} of ${clock(length)}',
                    onChanged: length == 0 ? null : (v) => setState(() => _dragging = v),
                    onChangeEnd: (v) {
                      final wasPlaying = _tracker.isPlaying;
                      setState(() {
                        _dragging = null;
                        _resume = v;
                      });
                      if (wasPlaying) _play(c, from: v);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(clock(at), style: context.numeral(13, color: colors.textMuted)),
                        Text(clock(length), style: context.numeral(13, color: colors.textMuted)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          ListenableBuilder(
            listenable: _transport,
            builder: (context, _) {
              final playing = _transport.isPlayingId(_id);
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Back to the start',
                    onPressed: c.notes.isEmpty
                        ? null
                        : () {
                            if (playing) {
                              _play(c, from: 0);
                            } else {
                              setState(() => _resume = 0);
                            }
                          },
                    icon: const Icon(Icons.skip_previous_rounded, size: 30),
                  ),
                  const SizedBox(width: 16),
                  RoundButton(
                    icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    label: playing ? 'Pause' : 'Play',
                    size: 68,
                    background: playing ? colors.accent : colors.primary,
                    foreground: playing ? colors.onAccent : colors.onPrimary,
                    onPressed: c.notes.isEmpty ? null : () => playing ? _pause() : _play(c),
                  ),
                  const SizedBox(width: 16),
                  IconButton(
                    tooltip: 'Practise this piece',
                    onPressed: c.notes.isEmpty
                        ? null
                        : () {
                            _transport.stop();
                            context.push(
                              _isPost
                                  ? Routes.practicePlay(postId: _id)
                                  : Routes.practicePlay(compositionId: _id),
                            );
                          },
                    icon: const Icon(Icons.school_outlined, size: 28),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ---- your own composition --------------------------------------------

  List<Widget> _ownActions(Composition c) {
    final colors = context.colors;
    final repo = ref.read(compositionRepositoryProvider);
    final actions = LibraryActions(ref, context);
    final comments = ref.watch(commentCountsProvider).value?[c.id] ?? 0;
    final memos = ref.watch(memosForProvider(c.id)).value ?? const <VoiceMemoRow>[];
    final collections = ref.watch(collectionsProvider).value ?? const <CollectionRow>[];
    final collection = collections.where((x) => x.id == c.collectionId).firstOrNull;
    final published = c.status == CompositionStatus.published;
    final dates = DateFormat.yMMMd();

    return [
      Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                _transport.stop();
                context.push(Routes.composer(c.id));
              },
              icon: const Icon(Icons.piano_rounded),
              label: const Text('Edit in studio'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                _transport.stop();
                context.push(Routes.export(c.id));
              },
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Export'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      Semantics(
        container: true,
        button: true,
        label: c.description.isEmpty ? 'Add a description' : 'Description: ${c.description}. Edit',
        onTap: () => _editDescription(c),
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _editDescription(c),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              c.description.isEmpty ? 'Add a description' : c.description,
              style: c.description.isEmpty
                  ? context.text.bodyMedium!.copyWith(color: colors.primaryText)
                  : context.text.bodyLarge,
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      MCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            SwitchListTile(
              title: const Text('Published'),
              subtitle: const Text('Shows on your profile and in Explore, on this device only'),
              value: published,
              onChanged: c.status == CompositionStatus.archived
                  ? null
                  : (on) => actions.setStatus(
                      c,
                      on ? CompositionStatus.published : CompositionStatus.draft,
                    ),
            ),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.title_rounded),
              title: const Text('Title'),
              subtitle: Text(c.title),
              onTap: () async {
                final title = await promptText(context, title: 'Rename', initial: c.title);
                if (title != null && title.isNotEmpty) await repo.save(c.copyWith(title: title));
              },
            ),
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: const Text('Genre'),
              subtitle: Text(c.genre),
              onTap: () => _pickGenre(c),
            ),
            ListTile(
              leading: const Icon(Icons.tag_rounded),
              title: const Text('Key'),
              subtitle: Text(
                c.keyRoot == null ? 'None' : keyName(c.keyRoot!, ScaleType.byId(c.scale)),
              ),
              onTap: () => _pickKey(c),
            ),
            ListTile(
              leading: Text(c.coverEmoji, style: const TextStyle(fontSize: 22)),
              title: const Text('Cover'),
              subtitle: const Text('Choose an emoji'),
              onTap: () => _pickCover(c),
            ),
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Collection'),
              subtitle: Text(collection?.name ?? 'None'),
              onTap: () => actions.moveToCollection(c),
            ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: const Text('Comments'),
              subtitle: Text(comments == 0 ? 'None yet' : '$comments'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(Routes.comments(c.id, title: c.title)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      SectionLabel(
        'Voice memos',
        trailing: TextButton.icon(
          onPressed: () {
            _transport.stop();
            context.push(Routes.memos(attachTo: c.id));
          },
          icon: const Icon(Icons.mic_none_rounded, size: 18),
          label: const Text('Record'),
        ),
      ),
      if (memos.isEmpty)
        Text('Hum an idea and keep it with this piece.', style: context.text.bodyMedium)
      else
        for (final memo in memos)
          ListRow(
            padding: const EdgeInsets.symmetric(vertical: 12),
            onTap: () => context.push(Routes.memos(attachTo: c.id)),
            semanticLabel: 'Voice memo ${memo.title}. Open voice memos',
            child: Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: colors.primaryText),
                const SizedBox(width: 12),
                Expanded(child: Text(memo.title, style: context.text.titleSmall)),
                Text(
                  formatDuration(Duration(milliseconds: memo.durationMs)),
                  style: context.numeral(13, color: colors.textMuted),
                ),
              ],
            ),
          ),
      const SizedBox(height: 24),
      Wrap(
        spacing: 20,
        runSpacing: 6,
        children: [
          _fact('Notes', '${c.notes.length}'),
          _fact('Plays', '${c.playCount}'),
          _fact('Created', dates.format(c.createdAt)),
          _fact('Edited', dates.format(c.updatedAt)),
        ],
      ),
    ];
  }

  Widget _fact(String label, String value) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: context.text.labelSmall),
          Text(value, style: context.numeral(15)),
        ],
      ),
    );
  }

  Widget _menu(Composition c) {
    final actions = LibraryActions(ref, context);
    final archived = c.status == CompositionStatus.archived;
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) async {
        switch (value) {
          case 'duplicate':
            await actions.duplicate(c);
          case 'archive':
            await actions.setStatus(
              c,
              archived ? CompositionStatus.draft : CompositionStatus.archived,
            );
          case 'delete':
            final ok = await confirm(
              context,
              title: 'Delete "${c.title}"?',
              message: 'The piece and its notes are removed from this device.',
              confirmLabel: 'Delete',
              destructive: true,
            );
            if (!ok) return;
            _transport.stop();
            await ref.read(compositionRepositoryProvider).delete(c.id);
            if (mounted) context.pop();
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
        PopupMenuItem(value: 'archive', child: Text(archived ? 'Restore to drafts' : 'Archive')),
        const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
  }

  Future<void> _editDescription(Composition c) async {
    final controller = TextEditingController(text: c.description);
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Description'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          maxLength: 240,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What is this piece about?'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (text != null) {
      await ref.read(compositionRepositoryProvider).save(c.copyWith(description: text));
    }
  }

  Future<void> _pickGenre(Composition c) async {
    final genre = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final g in kGenres)
              ListTile(
                title: Text(g),
                selected: g == c.genre,
                trailing: g == c.genre
                    ? const Icon(Icons.check_rounded, semanticLabel: 'Current')
                    : null,
                onTap: () => Navigator.pop(context, g),
              ),
          ],
        ),
      ),
    );
    if (genre != null) await ref.read(compositionRepositoryProvider).save(c.copyWith(genre: genre));
  }

  Future<void> _pickKey(Composition c) async {
    final choice = await pickKey(
      context,
      root: c.keyRoot,
      scale: c.scale,
      suggestion: c.notes.isEmpty ? null : fitKeySignature(c.notes),
    );
    if (choice == null) return;
    await ref
        .read(compositionRepositoryProvider)
        .save(
          choice.isNone
              ? c.copyWith(clearKey: true)
              : c.copyWith(keyRoot: choice.root, scale: choice.scale!.id),
        );
  }

  Future<void> _pickCover(Composition c) async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in kCoverEmojis)
                Semantics(
                  container: true,
                  button: true,
                  selected: e == c.coverEmoji,
                  label: 'Cover $e',
                  onTap: () => Navigator.pop(context, e),
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pop(context, e),
                    child: Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: e == c.coverEmoji
                              ? context.colors.primaryText
                              : context.colors.outline,
                          width: e == c.coverEmoji ? 2.5 : 1,
                        ),
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 26)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji != null) {
      await ref.read(compositionRepositoryProvider).save(c.copyWith(coverEmoji: emoji));
    }
  }

  // ---- a demo post ------------------------------------------------------

  List<Widget> _postActions(Composition c) {
    final post = _post!;
    final colors = context.colors;
    final liked = ref.watch(likedPostsProvider).value?.contains(post.id) ?? false;
    final stored = ref.watch(commentCountsProvider).value?[post.id] ?? 0;
    final likes = post.likes + (liked ? 1 : 0);
    final comments = post.comments.length + stored;
    return [
      if (c.description.isNotEmpty) ...[
        Text(c.description, style: context.text.bodyLarge),
        const SizedBox(height: 16),
      ],
      Row(
        children: [
          Semantics(
            container: true,
            button: true,
            toggled: liked,
            label: liked ? 'Liked. $likes likes. Remove like' : 'Like. $likes likes',
            onTap: () => ref.read(feedLikeRepositoryProvider).toggle(post.id),
            excludeSemantics: true,
            child: OutlinedButton.icon(
              onPressed: () => ref.read(feedLikeRepositoryProvider).toggle(post.id),
              icon: Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: liked ? colors.accentText : null,
              ),
              label: Text('$likes'),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: () => context.push(Routes.comments(post.id, title: c.title)),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: Text('$comments'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: () async {
          final router = GoRouter.of(context);
          final copy = await ref.read(compositionRepositoryProvider).importCopy(c);
          if (!mounted) return;
          showSnack(
            context,
            'Saved a copy to your library',
            action: SnackBarAction(
              label: 'Open',
              onPressed: () => router.push(Routes.composition(copy.id)),
            ),
          );
        },
        icon: const Icon(Icons.library_add_outlined),
        label: const Text('Save a copy to my library'),
      ),
      const SizedBox(height: 16),
      MCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: colors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'This is a sample piece that ships with Melodia. There is no '
                'server: likes and comments are kept on this device.',
                style: context.text.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    ];
  }
}
