import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/tempo.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/melody_roll.dart';
import 'library_actions.dart';

/// One composition in a list, set like a line in a concert programme: cover,
/// title, tempo marking and facts, the melody itself as a strip, a play
/// button and a menu. Swipe right to archive, left to delete; the menu
/// offers the same actions for people who can't or don't swipe.
class CompositionCard extends ConsumerWidget {
  const CompositionCard({super.key, required this.composition, this.swipe = true});

  final Composition composition;
  final bool swipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = composition;
    final colors = context.colors;
    final actions = LibraryActions(ref, context);
    final transport = ref.watch(transportProvider);
    final archived = c.status == CompositionStatus.archived;

    final card = ListRow(
      padding: const EdgeInsets.fromLTRB(20, 14, 4, 14),
      onTap: () => context.push(Routes.composition(c.id)),
      semanticLabel:
          '${c.title}. ${c.genre}, ${c.status.name}, ${tempoMarking(c.bpm)} ${c.bpm}, '
          '${c.notes.length} notes, ${c.formattedDuration}. Open',
      child: Column(
        children: [
          Row(
            children: [
              EmojiAvatar(emoji: c.coverEmoji, size: 46, radius: 14),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.title,
                      style: context.serif(19),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    CompositionFacts(composition: c),
                  ],
                ),
              ),
              ListenableBuilder(
                listenable: transport,
                builder: (context, _) {
                  final playing = transport.isPlayingId(c.id);
                  return IconButton(
                    tooltip: playing ? 'Stop' : 'Play',
                    onPressed: c.notes.isEmpty
                        ? null
                        : () {
                            if (playing) {
                              transport.stop();
                            } else {
                              ref.read(compositionRepositoryProvider).incrementPlayCount(c.id);
                              transport.play(
                                id: c.id,
                                notes: c.notes,
                                bpm: c.bpm.toDouble(),
                                instrument: c.instrument,
                                beatsPerBar: c.beatsPerBar,
                              );
                            }
                          },
                    icon: Icon(
                      playing ? Icons.stop_circle_rounded : Icons.play_circle_fill_rounded,
                      size: 36,
                      color: c.notes.isEmpty ? null : (playing ? colors.accent : colors.text),
                    ),
                  );
                },
              ),
              PopupMenuButton<String>(
                tooltip: 'More actions for ${c.title}',
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      context.push(Routes.composer(c.id));
                    case 'duplicate':
                      actions.duplicate(c);
                    case 'collection':
                      actions.moveToCollection(c);
                    case 'publish':
                      actions.setStatus(c, CompositionStatus.published);
                    case 'draft':
                      actions.setStatus(c, CompositionStatus.draft);
                    case 'archive':
                      actions.setStatus(c, CompositionStatus.archived);
                    case 'export':
                      context.push(Routes.export(c.id));
                    case 'delete':
                      actions.delete(c);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit in studio')),
                  const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  const PopupMenuItem(value: 'collection', child: Text('Move to collection')),
                  if (c.status == CompositionStatus.draft)
                    const PopupMenuItem(value: 'publish', child: Text('Publish')),
                  if (c.status == CompositionStatus.published)
                    const PopupMenuItem(value: 'draft', child: Text('Unpublish')),
                  if (archived)
                    const PopupMenuItem(value: 'draft', child: Text('Restore to drafts'))
                  else
                    const PopupMenuItem(value: 'archive', child: Text('Archive')),
                  const PopupMenuItem(value: 'export', child: Text('Export and share')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (c.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: ExcludeSemantics(
                child: MelodyRoll(
                  notes: c.notes,
                  playId: c.id,
                  height: 40,
                  beatsPerBar: c.barBeats,
                  borderRadius: 10,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (!swipe) return card;
    return Dismissible(
      key: ValueKey('composition-${c.id}'),
      background: _SwipeBackground(
        alignment: Alignment.centerLeft,
        color: colors.elevated,
        foreground: colors.text,
        icon: archived ? Icons.unarchive_outlined : Icons.archive_outlined,
        label: archived ? 'Restore' : 'Archive',
      ),
      secondaryBackground: _SwipeBackground(
        alignment: Alignment.centerRight,
        color: colors.danger.withValues(alpha: 0.2),
        foreground: colors.danger,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.endToStart) {
          await actions.delete(c);
        } else {
          await actions.setStatus(
            c,
            archived ? CompositionStatus.draft : CompositionStatus.archived,
          );
        }
        // The list rebuilds from the database; nothing to animate away here.
        return false;
      },
      child: card,
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.alignment,
    required this.color,
    required this.foreground,
    required this.icon,
    required this.label,
  });

  final Alignment alignment;
  final Color color;
  final Color foreground;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: color,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 8),
          Text(label, style: context.text.labelLarge!.copyWith(color: foreground)),
        ],
      ),
    );
  }
}

/// The facts under a title: tempo as a score would mark it, genre, length.
class CompositionFacts extends StatelessWidget {
  const CompositionFacts({super.key, required this.composition, this.showStatus = false});

  final Composition composition;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final c = composition;
    final muted = context.text.bodySmall!;
    return Wrap(
      spacing: 12,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: tempoMarking(c.bpm), style: context.marking(size: 14.5)),
              TextSpan(
                text: '  ${c.bpm}',
                style: context.numeral(12.5, color: context.colors.textMuted),
              ),
            ],
          ),
        ),
        Text(c.genre, style: muted),
        Text(
          c.formattedDuration,
          style: context.numeral(12.5, weight: FontWeight.w500, color: context.colors.textMuted),
        ),
        if (showStatus && c.status != CompositionStatus.draft)
          Pill(c.status == CompositionStatus.published ? 'Published' : 'Archived'),
      ],
    );
  }
}
