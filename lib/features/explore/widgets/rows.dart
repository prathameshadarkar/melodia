import 'package:flutter/material.dart';

import '../../../core/models/composition.dart';
import '../../../core/music/tempo.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';

/// A tempo written as on a score: the Italian marking, then the number
/// ("Andante 84").
class TempoText extends StatelessWidget {
  const TempoText(this.bpm, {super.key});

  final int bpm;

  @override
  Widget build(BuildContext context) {
    final marking = tempoMarking(bpm);
    return Semantics(
      label: '$marking, $bpm beats per minute',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(marking, style: context.marking(size: 14)),
          const SizedBox(width: 5),
          Text(
            '$bpm',
            style: context.numeral(
              13,
              weight: FontWeight.w500,
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One small fact in a row's detail line, such as a genre or "2 d ago".
class Fact extends StatelessWidget {
  const Fact(this.text, {super.key, this.spoken});

  final String text;

  /// What a screen reader says instead, when [text] is abbreviated.
  final String? spoken;

  @override
  Widget build(BuildContext context) =>
      Text(text, semanticsLabel: spoken, style: context.text.bodySmall);
}

/// The tag every piece of seeded sample content carries.
class DemoPill extends StatelessWidget {
  const DemoPill({super.key, this.label = 'Demo'});

  final String label;

  @override
  Widget build(BuildContext context) => Pill(label, icon: Icons.science_outlined);
}

/// A list row for a composition or a demo post: its cover, its title set
/// in the serif, and a line of facts (genre, tempo, then [facts]).
class PieceRow extends StatelessWidget {
  const PieceRow({
    super.key,
    required this.composition,
    required this.onTap,
    this.byline,
    this.facts = const [],
    this.demo = false,
    this.divider = true,
  });

  final Composition composition;
  final VoidCallback onTap;

  /// Who wrote it, for pieces that are not the user's own.
  final String? byline;

  /// Extra facts after genre and tempo.
  final List<Widget> facts;

  /// Marks seeded sample content with a "Demo" pill.
  final bool demo;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListRow(
      onTap: onTap,
      divider: divider,
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: Row(
        children: [
          EmojiAvatar(emoji: composition.coverEmoji, size: 46, radius: 12),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  composition.title,
                  style: context.serif(18),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (byline != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    byline!,
                    style: context.text.bodySmall!.copyWith(color: c.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (demo) const DemoPill(),
                    Fact(composition.genre),
                    TempoText(composition.bpm),
                    ...facts,
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, color: c.textMuted),
        ],
      ),
    );
  }
}

/// A list row for a person: the user, or an invented demo author.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.name,
    required this.handle,
    required this.emoji,
    required this.color,
    required this.onTap,
    this.tag,
    this.divider = true,
  });

  final String name;
  final String handle;
  final String emoji;
  final int color;
  final VoidCallback onTap;

  /// A pill after the handle, such as "Demo" or "You".
  final Widget? tag;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListRow(
      onTap: onTap,
      divider: divider,
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: Row(
        children: [
          EmojiAvatar(emoji: emoji, size: 46, color: Color(color)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: context.text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [Fact(handle), ?tag],
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, color: c.textMuted),
        ],
      ),
    );
  }
}
