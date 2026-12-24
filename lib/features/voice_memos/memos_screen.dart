import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/db/database.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../onboarding/permission_gateway.dart';
import 'memo_audio.dart';

/// Voice memos: record a hummed idea with the microphone, play it back, and
/// keep it with a composition. Recordings never leave the phone.
class MemosScreen extends ConsumerStatefulWidget {
  const MemosScreen({super.key, this.attachTo});

  /// When set, new recordings are attached to this composition.
  final String? attachTo;

  @override
  ConsumerState<MemosScreen> createState() => _MemosScreenState();
}

class _MemosScreenState extends ConsumerState<MemosScreen> {
  /// Longest single recording: about 26 MB of WAV.
  static const _limit = Duration(minutes: 5);

  late final MemoRecorder _recorder;
  late final MemoPlayer _player;
  StreamSubscription<double>? _levelSub;
  Timer? _clock;
  final Stopwatch _elapsed = Stopwatch();
  final ValueNotifier<double> _level = ValueNotifier(0);

  bool _recording = false;
  bool _busy = false;
  String? _path;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(memoRecorderFactoryProvider)();
    _player = ref.read(memoPlayerProvider);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _levelSub?.cancel();
    if (_recording) unawaited(_recorder.cancel().catchError((Object _) {}));
    unawaited(_recorder.dispose().catchError((Object _) {}));
    _player.stop();
    _level.dispose();
    super.dispose();
  }

  Future<void> _toggleRecord() async {
    if (_busy) return;
    if (_recording) {
      await _finish();
    } else {
      await _begin();
    }
  }

  Future<void> _begin() async {
    setState(() => _busy = true);
    try {
      final gateway = ref.read(permissionGatewayProvider);
      final permission = await gateway.requestMicrophone();
      if (!mounted) return;
      if (permission != MicPermission.granted) {
        showSnack(
          context,
          permission == MicPermission.permanentlyDenied
              ? 'Microphone access is turned off for Melodia.'
              : 'Melodia needs the microphone to record a memo.',
          action: permission == MicPermission.permanentlyDenied
              ? SnackBarAction(label: 'Open settings', onPressed: gateway.openSettings)
              : null,
        );
        return;
      }
      _player.stop();
      ref.read(transportProvider).stop();
      final path = await ref.read(memoRepositoryProvider).newRecordingPath();
      await _recorder.start(path);
      _path = path;
      _elapsed
        ..reset()
        ..start();
      _levelSub = _recorder.level.listen((v) => _level.value = v);
      _clock = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted) return;
        if (_elapsed.elapsed >= _limit) {
          unawaited(_finish());
        } else {
          setState(() {});
        }
      });
      setState(() => _recording = true);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not start recording.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    if (!_recording) return;
    setState(() => _busy = true);
    _clock?.cancel();
    await _levelSub?.cancel();
    _elapsed.stop();
    final path = _path;
    try {
      await _recorder.stop();
      if (path != null) {
        if (_elapsed.elapsedMilliseconds < 400) {
          // An accidental tap, not a memo.
          await _recorder.cancel().catchError((Object _) {});
        } else {
          await ref
              .read(memoRepositoryProvider)
              .add(
                title: 'Memo, ${DateFormat('d MMM, HH:mm').format(DateTime.now())}',
                filePath: path,
                durationMs: _elapsed.elapsedMilliseconds,
                compositionId: widget.attachTo,
              );
        }
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not save the recording.');
    } finally {
      _level.value = 0;
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _togglePlay(VoiceMemoRow memo) async {
    final path = await ref.read(memoRepositoryProvider).pathFor(memo);
    if (_player.playback.value?.path == path) {
      _player.stop();
      return;
    }
    ref.read(transportProvider).stop();
    try {
      await _player.play(path);
    } catch (e) {
      if (mounted) showSnack(context, "This recording can't be played. Its file may be missing.");
    }
  }

  Future<void> _attach(VoiceMemoRow memo, List<Composition> compositions) async {
    final repo = ref.read(memoRepositoryProvider);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Keep with a piece', style: context.text.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.link_off_rounded),
              title: const Text('No piece'),
              selected: memo.compositionId == null,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final c in compositions)
              ListTile(
                leading: Text(c.coverEmoji, style: const TextStyle(fontSize: 22)),
                title: Text(c.title),
                selected: c.id == memo.compositionId,
                trailing: c.id == memo.compositionId
                    ? const Icon(Icons.check_rounded, semanticLabel: 'Current')
                    : null,
                onTap: () => Navigator.pop(context, c.id),
              ),
          ],
        ),
      ),
    );
    if (choice != null) await repo.attach(memo.id, choice.isEmpty ? null : choice);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final memos = ref.watch(memosProvider).value ?? const <VoiceMemoRow>[];
    final compositions = ref.watch(compositionsProvider).value ?? const <Composition>[];
    final byId = {for (final c in compositions) c.id: c};
    final target = widget.attachTo == null ? null : byId[widget.attachTo];
    // Memos of the piece you came from first.
    final ordered = [
      ...memos.where((m) => widget.attachTo != null && m.compositionId == widget.attachTo),
      ...memos.where((m) => widget.attachTo == null || m.compositionId != widget.attachTo),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Voice memos')),
      body: SafeArea(
        child: ContentWidth(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(
                  children: [
                    RoundButton(
                      icon: _recording ? Icons.stop_rounded : Icons.mic_rounded,
                      label: _recording ? 'Stop recording' : 'Record a memo',
                      size: 72,
                      background: _recording ? const Color(0xFFD92D2D) : colors.accent,
                      foreground: _recording ? Colors.white : colors.onAccent,
                      onPressed: _busy ? null : _toggleRecord,
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: _recording
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  label: 'Recording',
                                  child: Text(
                                    formatDuration(_elapsed.elapsed),
                                    style: context.numeral(34),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ValueListenableBuilder<double>(
                                  valueListenable: _level,
                                  builder: (context, level, _) => ExcludeSemantics(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: level,
                                        minHeight: 6,
                                        color: colors.accent,
                                        backgroundColor: colors.elevated,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Hum an idea', style: context.serif(22)),
                                const SizedBox(height: 2),
                                Text(
                                  target == null
                                      ? 'Recordings stay on this phone.'
                                      : 'New memos are kept with "${target.title}".',
                                  style: context.text.bodyMedium,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: ordered.isEmpty
                    ? const EmptyState(
                        icon: Icons.graphic_eq_rounded,
                        title: 'No memos yet',
                        message:
                            'Tap the microphone and hum, sing or play. The first time, '
                            'your phone asks for microphone access.',
                      )
                    : ValueListenableBuilder<MemoPlayback?>(
                        valueListenable: _player.playback,
                        builder: (context, playback, _) => ListView(
                          padding: const EdgeInsets.only(bottom: 24),
                          children: [
                            for (final memo in ordered)
                              _MemoRow(
                                memo: memo,
                                piece: byId[memo.compositionId],
                                playback: playback != null && playback.path.endsWith(memo.fileName)
                                    ? playback
                                    : null,
                                onPlay: () => _togglePlay(memo),
                                onRename: () async {
                                  final title = await promptText(
                                    context,
                                    title: 'Rename memo',
                                    initial: memo.title,
                                  );
                                  if (title != null && title.isNotEmpty) {
                                    await ref.read(memoRepositoryProvider).rename(memo.id, title);
                                  }
                                },
                                onAttach: () => _attach(memo, compositions),
                                onDelete: () async {
                                  final ok = await confirm(
                                    context,
                                    title: 'Delete this memo?',
                                    message: 'The recording is removed from this phone.',
                                    confirmLabel: 'Delete',
                                    destructive: true,
                                  );
                                  if (!ok) return;
                                  _player.stop();
                                  await ref.read(memoRepositoryProvider).delete(memo);
                                },
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemoRow extends StatelessWidget {
  const _MemoRow({
    required this.memo,
    required this.piece,
    required this.playback,
    required this.onPlay,
    required this.onRename,
    required this.onAttach,
    required this.onDelete,
  });

  final VoiceMemoRow memo;
  final Composition? piece;
  final MemoPlayback? playback;
  final VoidCallback onPlay;
  final VoidCallback onRename;
  final VoidCallback onAttach;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final playing = playback != null;
    final length = Duration(milliseconds: memo.durationMs);
    return ListRow(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: playing ? 'Stop ${memo.title}' : 'Play ${memo.title}',
                onPressed: onPlay,
                icon: Icon(
                  playing ? Icons.stop_circle_rounded : Icons.play_circle_fill_rounded,
                  size: 38,
                  color: playing ? colors.accent : colors.text,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      memo.title,
                      style: context.text.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          playing
                              ? '${formatDuration(playback!.position)} of ${formatDuration(length)}'
                              : formatDuration(length),
                          style: context.numeral(
                            12.5,
                            weight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                        if (piece != null) Pill(piece!.title, icon: Icons.link_rounded),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'More actions for ${memo.title}',
                onSelected: (value) => switch (value) {
                  'rename' => onRename(),
                  'attach' => onAttach(),
                  _ => onDelete(),
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'attach', child: Text('Keep with a piece')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (playing)
            Padding(
              padding: const EdgeInsets.fromLTRB(54, 6, 16, 0),
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: playback!.progress,
                    minHeight: 4,
                    color: colors.accent,
                    backgroundColor: colors.elevated,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
