// lib/widgets/composition_card.dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../models/models.dart';
import '../utils/theme.dart';

class CompositionCard extends StatelessWidget {
  final Composition composition;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;
  final bool showActions;

  const CompositionCard({
    super.key,
    required this.composition,
    this.onTap,
    this.onDelete,
    this.onShare,
    this.showActions = true,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
        decoration: BoxDecoration(
          color: MelodiaTheme.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              // Cover
              _buildCover(),
              const SizedBox(width: 14),
              // Info
              Expanded(child: _buildInfo()),
              // Actions
              if (showActions) _buildActions(context),
            ],
          ),
        ),
      ),
    ).animate().fadeIn(duration: 300.ms).slideX(begin: 0.05, end: 0);
  }

  Widget _buildCover() {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            MelodiaTheme.primary.withValues(alpha: 0.8),
            MelodiaTheme.accent.withValues(alpha: 0.6),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Text(
          composition.coverEmoji ?? '🎵',
          style: const TextStyle(fontSize: 24),
        ),
      ),
    );
  }

  Widget _buildInfo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          composition.title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: MelodiaTheme.textPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            _chip(composition.genre),
            const SizedBox(width: 6),
            _chip('${composition.bpm} BPM'),
            const SizedBox(width: 6),
            _chip(composition.formattedDuration),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _statIcon(Icons.music_note_rounded, '${composition.notes.length}'),
            const SizedBox(width: 10),
            _statIcon(Icons.play_circle_outline_rounded, '${composition.playCount}'),
            if (composition.status == CompositionStatus.published) ...[
              const SizedBox(width: 10),
              _statIcon(Icons.favorite_border_rounded, '${composition.likeCount}'),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildActions(BuildContext context) {
    return Column(
      children: [
        if (onShare != null)
          IconButton(
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            color: MelodiaTheme.textSecondary,
            onPressed: onShare,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        if (onDelete != null)
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            color: MelodiaTheme.textMuted,
            onPressed: () => _confirmDelete(context),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
      ],
    );
  }

  Widget _chip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 10, color: MelodiaTheme.textSecondary),
      ),
    );
  }

  Widget _statIcon(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 13, color: MelodiaTheme.textMuted),
        const SizedBox(width: 3),
        Text(label, style: const TextStyle(fontSize: 11, color: MelodiaTheme.textMuted)),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: MelodiaTheme.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete composition?'),
        content: Text('\'${composition.title}\' will be permanently removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed == true && onDelete != null) onDelete!();
  }
}

/// Compact card for the Explore/Feed screen
class FeedPostCard extends StatefulWidget {
  final FeedPost post;
  final VoidCallback? onPlay;

  const FeedPostCard({super.key, required this.post, this.onPlay});

  @override
  State<FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends State<FeedPostCard> {
  late bool _liked;
  late int _likeCount;

  @override
  void initState() {
    super.initState();
    _liked = widget.post.isLiked;
    _likeCount = widget.post.likeCount;
  }

  @override
  Widget build(BuildContext context) {
    final comp = widget.post.composition;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Author header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: MelodiaTheme.primary.withValues(alpha: 0.3),
                  child: Text(
                    widget.post.authorName[0],
                    style: const TextStyle(color: MelodiaTheme.primary, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.post.authorName,
                        style: const TextStyle(fontWeight: FontWeight.w600, color: MelodiaTheme.textPrimary, fontSize: 14)),
                    Text(widget.post.authorHandle,
                        style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 12)),
                  ],
                ),
                const Spacer(),
                Text(
                  _timeAgo(widget.post.sharedAt),
                  style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Composition preview
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    MelodiaTheme.primary.withValues(alpha: 0.15),
                    MelodiaTheme.accent.withValues(alpha: 0.08),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: MelodiaTheme.primary.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  Text(comp.coverEmoji ?? '🎵', style: const TextStyle(fontSize: 32)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(comp.title,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: MelodiaTheme.textPrimary)),
                        const SizedBox(height: 2),
                        if (comp.description != null)
                          Text(comp.description!,
                              style: const TextStyle(color: MelodiaTheme.textSecondary, fontSize: 12),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            _tag(comp.genre),
                            const SizedBox(width: 4),
                            _tag('${comp.bpm} BPM'),
                            const SizedBox(width: 4),
                            _tag(comp.formattedDuration),
                          ],
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: widget.onPlay,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: MelodiaTheme.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: MelodiaTheme.primary.withValues(alpha: 0.5),
                            blurRadius: 12,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Like / Comment actions
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                _actionBtn(
                  icon: _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  label: '$_likeCount',
                  color: _liked ? Colors.redAccent : MelodiaTheme.textMuted,
                  onTap: () => setState(() {
                    _liked = !_liked;
                    _likeCount += _liked ? 1 : -1;
                  }),
                ),
                const SizedBox(width: 4),
                _actionBtn(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: '${widget.post.commentCount}',
                  color: MelodiaTheme.textMuted,
                ),
                const Spacer(),
                _actionBtn(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  color: MelodiaTheme.textMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.05, end: 0);
  }

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: const TextStyle(fontSize: 10, color: MelodiaTheme.textSecondary)),
  );

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required Color color,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: color, fontSize: 13)),
          ],
        ),
      ),
    );
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
