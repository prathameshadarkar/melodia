import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../explore/data/demo_feed.dart';
import '../explore/feed_logic.dart';
import '../explore/feed_providers.dart';
import '../explore/widgets/info_note.dart';
import '../explore/widgets/rows.dart';

/// Longest comment, in characters.
const int kCommentMaxLength = 500;

/// The comment thread for one of the user's compositions or for a demo
/// post. A demo post opens with its seeded comments; whatever the user
/// writes is stored on this device only, because Melodia has no server.
class CommentsScreen extends ConsumerStatefulWidget {
  const CommentsScreen({super.key, required this.targetId, this.title});

  /// A composition id or a demo post id.
  final String targetId;

  /// Title of the composition or post, shown above the thread.
  final String? title;

  @override
  ConsumerState<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends ConsumerState<CommentsScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    var saved = true;
    try {
      await ref
          .read(commentRepositoryProvider)
          .add(
            targetId: widget.targetId,
            author: ref.read(settingsProvider).displayName,
            body: body,
          );
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (saved) {
      _input.clear();
    } else {
      showSnack(context, 'Could not save the comment. Try again.');
    }
  }

  Future<void> _delete(CommentRow comment) async {
    final ok = await confirm(
      context,
      title: 'Delete comment?',
      message: 'It will be removed from this device. This can\'t be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await ref.read(commentRepositoryProvider).delete(comment.id);
    if (mounted) showSnack(context, 'Comment deleted');
  }

  /// Brings the newest comment into view once it has been laid out.
  void _scrollToNewest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (context.reduceMotion) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = ref.watch(settingsProvider);
    final post = ref.watch(demoPostProvider(widget.targetId));
    final stored = ref.watch(commentsProvider(widget.targetId));

    // The stream delivers the new row a moment after it is saved; scroll
    // then, when the list is actually longer.
    ref.listen(commentsProvider(widget.targetId), (previous, next) {
      final before = previous?.value?.length, after = next.value?.length;
      if (before != null && after != null && after > before) _scrollToNewest();
    });

    final seeded = post?.comments ?? const <DemoComment>[];
    final seededFrom = ref.watch(demoFeedAnchorProvider);
    final own = stored.value ?? const <CommentRow>[];
    final now = DateTime.now();
    final title = widget.title;

    final List<Widget> thread;
    if (stored.hasError && !stored.hasValue) {
      thread = const [
        EmptyState(
          icon: Icons.error_outline_rounded,
          title: 'Comments could not be loaded',
          message: 'Go back and open the comments again.',
        ),
      ];
    } else if (seeded.isEmpty && own.isEmpty) {
      thread = [
        // Nothing is shown for the instant before the first read finishes,
        // so "no comments" never flashes over a thread that has some.
        if (stored.hasValue)
          const EmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'No comments yet',
            message: 'Write the first one in the box below.',
          ),
      ];
    } else {
      thread = [
        for (final comment in seeded)
          _CommentRow(
            author: comment.author,
            body: comment.body,
            at: seededFrom.subtract(Duration(hours: comment.hoursAgo)),
            now: now,
            emoji: _demoAuthorNamed(comment.author)?.emoji ?? '🎵',
            color: _demoAuthorNamed(comment.author)?.color,
            demo: true,
          ),
        for (final comment in own)
          _CommentRow(
            key: ValueKey(comment.id),
            author: comment.author,
            body: comment.body,
            at: comment.createdAt,
            now: now,
            emoji: settings.avatarEmoji,
            color: settings.avatarColor,
            onDelete: () => _delete(comment),
          ),
      ];
    }

    final threadView = ContentWidth(
      // Every row is laid out at once (threads here are short), so the end
      // of the list is exact when scrolling to the newest.
      child: SingleChildScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null && title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Semantics(header: true, child: Text(title, style: context.serif(19))),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: InfoNote(
                post == null
                    ? 'Comments are saved on this device only. Melodia has no '
                          'server, so nobody else can read them.'
                    : 'Comments are saved on this device only. The ones marked '
                          'Demo are sample comments that ship with the app.',
                icon: Icons.smartphone_rounded,
              ),
            ),
            const Divider(),
            ...thread,
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Comments')),
      body: SafeArea(
        // The body is what is left above the keyboard. On a phone held
        // sideways that can be less than the box itself needs, so the box
        // is sized from the room there really is and never pushed under
        // the keys.
        child: LayoutBuilder(
          builder: (context, body) {
            final room = body.maxHeight;
            return Column(
              children: [
                Expanded(child: threadView),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: room),
                  child: SingleChildScrollView(
                    // If even one line doesn't fit, keep its lower edge and
                    // the send button in view.
                    reverse: true,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.bg,
                        border: Border(top: BorderSide(color: c.outline)),
                      ),
                      child: ContentWidth(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                          child: _Composer(
                            controller: _input,
                            sending: _sending,
                            // Never one line: a one-line field would
                            // quietly drop line breaks from what is typed.
                            maxLines: room < 360 ? 2 : 4,
                            onSend: _send,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

DemoAuthor? _demoAuthorNamed(String name) {
  for (final author in kDemoAuthors) {
    if (author.name == name) return author;
  }
  return null;
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({
    super.key,
    required this.author,
    required this.body,
    required this.at,
    required this.now,
    required this.emoji,
    this.color,
    this.demo = false,
    this.onDelete,
  });

  final String author;
  final String body;
  final DateTime at;
  final DateTime now;
  final String emoji;
  final int? color;

  /// A seeded sample comment: tagged "Demo" and not deletable.
  final bool demo;

  /// Set for the user's own comments.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListRow(
      padding: EdgeInsets.fromLTRB(20, 12, onDelete == null ? 20 : 4, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: EmojiAvatar(emoji: emoji, size: 36, color: color == null ? null : Color(color!)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(author, style: context.text.titleSmall),
                    Fact(relativeTime(at, now), spoken: relativeTimeSpoken(at, now)),
                    if (demo) const DemoPill(),
                  ],
                ),
                const SizedBox(height: 4),
                Text(body, style: context.text.bodyMedium!.copyWith(color: c.text)),
              ],
            ),
          ),
          if (onDelete != null)
            PopupMenuButton<String>(
              tooltip: 'Comment options',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (_) => onDelete!(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
                      const SizedBox(width: 12),
                      const Text('Delete'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The text box and send button pinned under the thread.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.maxLines,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;

  /// How many lines the box may grow to before its text scrolls.
  final int maxLines;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            minLines: 1,
            maxLines: maxLines,
            maxLength: kCommentMaxLength,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            textCapitalization: TextCapitalization.sentences,
            style: context.text.bodyLarge,
            decoration: const InputDecoration(hintText: 'Add a comment', isDense: true),
            // Show the counter only once the limit is getting close.
            buildCounter:
                (context, {required currentLength, required isFocused, required maxLength}) =>
                    currentLength < kCommentMaxLength - 100
                    ? null
                    : Text(
                        '$currentLength of $maxLength',
                        style: context.numeral(12, weight: FontWeight.w500, color: c.textMuted),
                      ),
          ),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final canSend = value.text.trim().isNotEmpty && !sending;
            return IconButton.filled(
              tooltip: 'Send comment',
              onPressed: canSend ? onSend : null,
              style: IconButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: c.onPrimary,
                disabledBackgroundColor: c.elevated,
                disabledForegroundColor: c.textMuted,
              ),
              icon: const Icon(Icons.send_rounded),
            );
          },
        ),
      ],
    );
  }
}
