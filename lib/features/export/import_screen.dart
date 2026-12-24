import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/melody_roll.dart';
import '../library/composition_card.dart';
import 'midi_import.dart';
import 'share_link.dart';

/// Shows a piece that came from outside (a `melodia://app/import?d=…` link,
/// or a MIDI file chosen in the library), lets you hear it, and saves a copy
/// to your library if you want it.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key, required this.data}) : file = null;

  /// For a piece read from a file.
  const ImportScreen.file({super.key, required FileImport this.file}) : data = null;

  /// The link's `d` parameter.
  final String? data;

  /// The piece read from a file, with what was changed to fit.
  final FileImport? file;

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  static const _playId = 'shared-link';
  late final Composition? _piece = widget.file?.piece ?? ShareLink.decode(widget.data);
  bool _saving = false;

  void _close() {
    ref.read(transportProvider).stop();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.library);
    }
  }

  Future<void> _save(Composition piece) async {
    setState(() => _saving = true);
    final transport = ref.read(transportProvider)..stop();
    final router = GoRouter.of(context);
    final copy = await ref.read(compositionRepositoryProvider).importCopy(piece);
    transport.stop();
    router.go(Routes.library);
    router.push(Routes.composition(copy.id));
  }

  @override
  Widget build(BuildContext context) {
    final piece = _piece;
    final transport = ref.watch(transportProvider);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) transport.stop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close',
            onPressed: _close,
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text(widget.file == null ? 'Shared with you' : 'From a MIDI file'),
        ),
        body: piece == null
            ? EmptyState(
                icon: Icons.link_off_rounded,
                title: "This link can't be read",
                message:
                    'It may have been cut short when it was copied. Ask for it '
                    'again, or for the MIDI file.',
                action: FilledButton(onPressed: _close, child: const Text('Go to library')),
              )
            : SafeArea(
                child: ContentWidth(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                    children: [
                      Row(
                        children: [
                          EmojiAvatar(emoji: piece.coverEmoji, size: 64, radius: 18),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(piece.title, style: context.serif(26)),
                                const SizedBox(height: 4),
                                CompositionFacts(composition: piece),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (piece.description.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(piece.description, style: context.text.bodyLarge),
                      ],
                      const SizedBox(height: 18),
                      MelodyRoll(
                        notes: piece.notes,
                        playId: _playId,
                        height: 150,
                        beatsPerBar: piece.barBeats,
                      ),
                      const SizedBox(height: 18),
                      ListenableBuilder(
                        listenable: transport,
                        builder: (context, _) {
                          final playing = transport.isPlayingId(_playId);
                          return Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: piece.notes.isEmpty
                                      ? null
                                      : () => playing
                                            ? transport.stop()
                                            : transport.play(
                                                id: _playId,
                                                notes: piece.notes,
                                                bpm: piece.bpm.toDouble(),
                                                instrument: piece.instrument,
                                                beatsPerBar: piece.beatsPerBar,
                                              ),
                                  icon: Icon(
                                    playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                                  ),
                                  label: Text(playing ? 'Stop' : 'Listen'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _saving ? null : () => _save(piece),
                                  icon: const Icon(Icons.library_add_outlined),
                                  label: const Text('Save to library'),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      if (widget.file case final file?) ...[
                        for (final remark in file.remarks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(remark, style: context.text.bodyMedium),
                          ),
                        Text(
                          'Saving adds a copy to your library. The file itself is '
                          'not changed.',
                          style: context.text.bodySmall,
                        ),
                      ] else
                        Text(
                          'The piece came inside the link itself. Nothing was '
                          'downloaded, and saving keeps a copy on this phone only.',
                          style: context.text.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
