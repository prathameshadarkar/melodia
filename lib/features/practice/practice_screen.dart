import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/tempo.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'data/melodies.dart';

/// The Practice tab: pieces to play along with, and the training tools.
class PracticeScreen extends ConsumerWidget {
  const PracticeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final mine = [
      for (final c in ref.watch(compositionsProvider).value ?? const <Composition>[])
        if (c.notes.isNotEmpty && c.status != CompositionStatus.archived) c,
    ];

    Widget tool(IconData icon, String title, String body, String route) => ListRow(
      onTap: () => context.push(route),
      semanticLabel: '$title. $body',
      child: Row(
        children: [
          Icon(icon, color: colors.primaryText),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.serif(19)),
                const SizedBox(height: 2),
                Text(body, style: context.text.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.textMuted),
        ],
      ),
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 4),
      child: Semantics(header: true, child: Text(text, style: context.text.titleSmall)),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          maxWidth: 840,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              PageHeader(
                title: 'Practice',
                subtitle: 'Play along, train your ear, keep time',
                actions: [
                  IconButton(
                    tooltip: 'Stats and streaks',
                    onPressed: () => context.push(Routes.stats),
                    icon: const Icon(Icons.insights_rounded),
                  ),
                ],
              ),
              heading('Train'),
              tool(
                Icons.hearing_rounded,
                'Ear training',
                'Name intervals and find notes by ear',
                Routes.earTraining,
              ),
              tool(
                Icons.music_note_rounded,
                'Chords and scales',
                'See any key on the piano and hear its chords',
                Routes.theory(),
              ),
              tool(
                Icons.av_timer_rounded,
                'Metronome',
                'Tempo, time signature and tap tempo',
                Routes.metronome(),
              ),
              heading('Play along'),
              for (final m in kBuiltInMelodies)
                _PieceRow(
                  title: m.title,
                  credit: m.credit,
                  bpm: m.bpm,
                  trailing: m.levelLabel,
                  onTap: () => context.push(Routes.practicePlay(melodyId: m.id)),
                ),
              if (mine.isNotEmpty) ...[
                heading('Your pieces'),
                for (final c in mine)
                  _PieceRow(
                    title: c.title,
                    credit: c.genre,
                    bpm: c.bpm,
                    trailing: c.formattedDuration,
                    onTap: () => context.push(Routes.practicePlay(compositionId: c.id)),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PieceRow extends StatelessWidget {
  const _PieceRow({
    required this.title,
    required this.credit,
    required this.bpm,
    required this.trailing,
    required this.onTap,
  });

  final String title;
  final String credit;
  final int bpm;
  final String trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListRow(
      onTap: onTap,
      semanticLabel: '$title, $credit. ${tempoMarking(bpm)} $bpm. $trailing. Practise',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.serif(19)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: tempoMarking(bpm), style: context.marking(size: 14.5)),
                          TextSpan(
                            text: '  $bpm',
                            style: context.numeral(12.5, color: colors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(credit, style: context.text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(trailing, style: context.text.labelMedium),
          const SizedBox(width: 4),
          Icon(Icons.play_arrow_rounded, color: colors.textMuted),
        ],
      ),
    );
  }
}
