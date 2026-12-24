import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/data/activity_repositories.dart';
import '../../../core/data/composition_repository.dart';
import '../../../core/providers.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/melody_roll.dart';
import '../feed_logic.dart';
import 'rows.dart';

/// One post in the Explore feed: who posted it, what it is, a picture of
/// the melody, and play, like and comment actions.
///
/// The author line, the body and each action are separate tap targets: the
/// author opens a profile, the body opens the post.
class FeedPostRow extends ConsumerWidget {
  const FeedPostRow({
    super.key,
    required this.entry,
    required this.liked,
    required this.storedComments,
    required this.now,
  });

  final FeedEntry entry;

  /// Whether the user has liked this post. Only demo posts can be liked.
  final bool liked;

  /// Comments stored on this device for this post, on top of seeded ones.
  final int storedComments;

  /// The time relative labels ("2 h ago") are measured from.
  final DateTime now;

  void _togglePlay(WidgetRef ref) {
    final transport = ref.read(transportProvider);
    if (transport.isPlayingId(entry.id)) {
      transport.stop();
      return;
    }
    final c = entry.composition;
    if (!entry.isDemo) {
      unawaited(ref.read(compositionRepositoryProvider).incrementPlayCount(entry.id));
    }
    unawaited(
      transport.play(
        id: entry.id,
        notes: c.notes,
        bpm: c.bpm.toDouble(),
        instrument: c.instrument,
        beatsPerBar: c.beatsPerBar,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final composition = entry.composition;
    final author = entry.author;
    final transport = ref.watch(transportProvider);
    final likes = entry.seededLikes + (liked ? 1 : 0);
    final comments = entry.seededComments + storedComments;
    final quiet = TextButton.styleFrom(foregroundColor: c.textSecondary);
    final count = context.numeral(14, color: c.textSecondary);

    return ListRow(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            child: InkWell(
              onTap: () => entry.isDemo
                  ? context.push(Routes.user(author.handle))
                  : context.go(Routes.profile),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Row(
                  children: [
                    EmojiAvatar(emoji: author.emoji, size: 40, color: Color(author.color)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            author.name,
                            style: context.text.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 12,
                            children: [
                              Fact(author.handle),
                              Fact(
                                relativeTime(entry.postedAt, now),
                                spoken: relativeTimeSpoken(entry.postedAt, now),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (entry.isDemo) const DemoPill() else const Pill('You'),
                  ],
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            child: InkWell(
              onTap: () =>
                  context.push(entry.isDemo ? Routes.post(entry.id) : Routes.composition(entry.id)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(composition.title, style: context.serif(19)),
                    if (composition.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        composition.description,
                        style: context.text.bodyMedium,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Pill(composition.genre, color: c.textSecondary),
                        TempoText(composition.bpm),
                        Fact(composition.instrument.label),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MelodyRoll(
                      notes: composition.notes,
                      playId: entry.id,
                      height: 84,
                      beatsPerBar: composition.barBeats,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ListenableBuilder(
                  listenable: transport,
                  builder: (context, _) {
                    final playing = transport.isPlayingId(entry.id);
                    // Coral marks what is sounding right now.
                    return OutlinedButton.icon(
                      onPressed: composition.notes.isEmpty ? null : () => _togglePlay(ref),
                      style: playing
                          ? OutlinedButton.styleFrom(
                              foregroundColor: c.accentText,
                              side: BorderSide(color: c.accentText, width: 1.2),
                            )
                          : null,
                      icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
                      label: Text(playing ? 'Stop' : 'Play'),
                    );
                  },
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry.isDemo)
                      TextButton.icon(
                        onPressed: () => ref.read(feedLikeRepositoryProvider).toggle(entry.id),
                        style: quiet,
                        icon: Icon(
                          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          color: liked ? c.primaryText : null,
                          semanticLabel: liked ? 'Liked, tap to remove your like' : 'Like',
                        ),
                        label: Text(
                          '$likes',
                          style: count,
                          semanticsLabel: '$likes ${likes == 1 ? 'like' : 'likes'}',
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () =>
                          context.push(Routes.comments(entry.id, title: composition.title)),
                      style: quiet,
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        semanticLabel: 'Comments',
                      ),
                      label: Text(
                        '$comments',
                        style: count,
                        semanticsLabel: '$comments ${comments == 1 ? 'comment' : 'comments'}',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
