import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/transport.dart';
import '../../core/data/activity_repositories.dart';
import '../../core/music/pitch.dart';
import '../../core/music/theory.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../theory/keyboard_dock.dart';
import 'ear_trainer.dart';

/// Where ear-training questions get their randomness. Tests override it with
/// a seeded generator so they know the answers.
final earRandomProvider = Provider<math.Random>((ref) => math.Random());

/// The clock that times an ear-training sitting. Tests override it.
final earClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Ear training: hear an interval and name it, or hear a note after middle C
/// and find it on the keyboard. Keeps a streak for each exercise and logs
/// the sitting for Stats when the screen is left.
class EarTrainingScreen extends ConsumerStatefulWidget {
  const EarTrainingScreen({super.key});

  @override
  ConsumerState<EarTrainingScreen> createState() => _EarTrainingScreenState();
}

class _EarTrainingScreenState extends ConsumerState<EarTrainingScreen> {
  static const _playId = 'ear';

  late final Transport _transport;
  late final AudioEngine _engine;
  late final SessionRepository _sessions;
  late final EarTrainer _trainer;

  /// The right key, lit on the keyboard once a note question is answered.
  final ValueNotifier<Set<int>> _highlights = ValueNotifier(const {});
  final Map<int, int> _voices = {};

  EarMode _mode = EarMode.intervals;
  IntervalPlayback _playback = IntervalPlayback.ascending;

  /// Modes whose current question has been played at least once. A question
  /// can't be answered before it has been heard.
  final Set<EarMode> _heard = {};

  @override
  void initState() {
    super.initState();
    _transport = ref.read(transportProvider);
    _engine = ref.read(audioEngineProvider);
    // Kept in fields because `ref` can't be used in dispose, where the
    // sitting is logged.
    _sessions = ref.read(sessionRepositoryProvider);
    final settings = ref.read(settingsProvider);
    _trainer = EarTrainer(
      level: settings.skillLevel,
      random: ref.read(earRandomProvider),
      now: ref.read(earClockProvider),
      bestIntervalStreak: settings.bestIntervalStreak,
      bestNoteStreak: settings.bestNoteStreak,
    );
    _trainer
      ..enter(_mode)
      ..next(_mode);
  }

  @override
  void dispose() {
    // Normally already stopped when the route popped; this covers the screen
    // being removed any other way.
    _stopPlayback();
    for (final sitting in _trainer.finish()) {
      unawaited(
        _sessions
            .log(
              kind: SessionKind.ear,
              startedAt: sitting.startedAt,
              durationSeconds: sitting.duration.inSeconds,
              notesPlayed: sitting.answered,
              accuracy: sitting.accuracy,
              label: sitting.mode.label,
            )
            // Nothing can be shown from here; a failed log loses one row.
            .catchError((Object _) {}),
      );
    }
    _highlights.dispose();
    super.dispose();
  }

  void _stopPlayback() {
    if (_transport.isPlayingId(_playId)) _transport.stop();
  }

  void _play() {
    final question = _trainer.question(_mode);
    if (question == null) return;
    setState(() => _heard.add(_mode));
    unawaited(
      _transport.play(
        id: _playId,
        notes: question.notes(_playback),
        bpm: kEarQuestionBpm,
        instrument: ref.read(settingsProvider).defaultInstrument,
      ),
    );
  }

  void _setMode(EarMode mode) {
    if (mode == _mode) return;
    _stopPlayback();
    _trainer.enter(mode);
    if (_trainer.question(mode) == null) _trainer.next(mode);
    setState(() => _mode = mode);
    _showAnswerKey();
  }

  void _setPlayback(IntervalPlayback playback) {
    if (playback == _playback) return;
    setState(() => _playback = playback);
    // Hear the same question the new way, if it has been heard at all.
    if (_heard.contains(_mode)) _play();
  }

  /// Lights the right key if the note question on screen has been answered.
  void _showAnswerKey() {
    final result = _mode == EarMode.notes ? _trainer.result(EarMode.notes) : null;
    _highlights.value = result == null ? const {} : {result.question.answer};
  }

  void _answer(int value) {
    if (!_heard.contains(_mode)) return;
    final result = _trainer.answer(_mode, value);
    if (result == null) return;
    if (result.newBest) {
      final best = _trainer.best(_mode);
      ref
          .read(settingsProvider.notifier)
          .update(
            (s) => switch (_mode) {
              EarMode.intervals => s.copyWith(bestIntervalStreak: best),
              EarMode.notes => s.copyWith(bestNoteStreak: best),
            },
          );
    }
    setState(() {});
    _showAnswerKey();
  }

  void _next() {
    _trainer.next(_mode);
    _showAnswerKey();
    _play();
  }

  void _keyDown(int pitch, int velocity) {
    _voices[pitch] = _engine.noteOn(pitch, velocity: velocity);
    // Only the first key pressed after hearing the question is the answer.
    if (_mode == EarMode.notes) _answer(pitch);
  }

  void _keyUp(int pitch) {
    final voice = _voices.remove(pitch);
    if (voice != null) _engine.noteOff(voice);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final keyWidth = ref.watch(settingsProvider.select((s) => s.keyWidth));
    final short = MediaQuery.sizeOf(context).height < 520;
    final result = _trainer.result(_mode);
    final heard = _heard.contains(_mode);
    final pitches = _trainer.choices(EarMode.notes);

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        SegmentedButton<EarMode>(
          expandedInsets: EdgeInsets.zero,
          segments: const [
            ButtonSegment(
              value: EarMode.intervals,
              icon: Icon(Icons.swap_vert_rounded),
              label: Text('Intervals'),
            ),
            ButtonSegment(
              value: EarMode.notes,
              icon: Icon(Icons.music_note_rounded),
              label: Text('Notes'),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (selection) => _setMode(selection.first),
        ),
        const SizedBox(height: 18),
        _Streaks(streak: _trainer.streak(_mode), best: _trainer.best(_mode)),
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: Text(
            _mode == EarMode.intervals ? 'Which interval is this?' : 'Which note follows middle C?',
            style: context.serif(24),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _mode == EarMode.intervals
              ? 'Two notes play. Choose how far apart they are.'
              : 'You hear C4, then another note. Tap the key you think it is: '
                    'your first tap is your answer.',
          style: context.text.bodyMedium,
        ),
        if (_mode == EarMode.intervals) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final playback in IntervalPlayback.values)
                ChoiceChip(
                  label: Text(playback.label),
                  tooltip: playback.description,
                  selected: playback == _playback,
                  showCheckmark: true,
                  onSelected: (_) => _setPlayback(playback),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: ListenableBuilder(
            listenable: _transport,
            builder: (context, _) {
              final playing = _transport.isPlayingId(_playId);
              final icon = Icon(
                playing
                    ? Icons.stop_rounded
                    : heard
                    ? Icons.replay_rounded
                    : Icons.play_arrow_rounded,
              );
              final label = Text(
                playing
                    ? 'Stop'
                    : heard
                    ? 'Play again'
                    : 'Play',
              );
              final onPressed = playing ? _transport.stop : _play;
              // Once answered, Next is the main action and this steps back.
              if (result != null && !playing) {
                return OutlinedButton.icon(onPressed: onPressed, icon: icon, label: label);
              }
              return FilledButton.icon(
                onPressed: onPressed,
                // Coral while the question is sounding.
                style: playing
                    ? FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: c.onAccent)
                    : null,
                icon: icon,
                label: label,
              );
            },
          ),
        ),
        if (_mode == EarMode.intervals) ...[
          const SizedBox(height: 20),
          _AnswerGrid(
            choices: _trainer.choices(EarMode.intervals),
            result: result,
            enabled: heard,
            onAnswer: _answer,
          ),
          if (!heard) ...[
            const SizedBox(height: 8),
            Text('Play the question to answer it.', style: context.text.bodySmall),
          ],
        ],
        const SizedBox(height: 22),
        Text(_levelLine(), style: context.text.bodySmall),
      ],
    );

    return PopScope(
      // Stop playback as the screen is left, while the tree can still
      // rebuild in response.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _stopPlayback();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Ear training')),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: ContentWidth(child: list)),
              // Docked, so the result and Next never need scrolling to.
              if (result != null)
                ContentWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: _Feedback(result: result, onNext: _next),
                  ),
                ),
              if (_mode == EarMode.notes)
                KeyboardDock(
                  // Keeps held keys and the scroll position when the result
                  // card appears above it.
                  key: const ValueKey('ear-keyboard'),
                  lowPitch: pitches.first,
                  highPitch: pitches.last,
                  keyWidth: keyWidth,
                  height: short ? 104 : 168,
                  compact: short,
                  focusLow: 55,
                  focusHigh: 65,
                  onNoteOn: _keyDown,
                  onNoteOff: _keyUp,
                  highlights: _highlights,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// What the current level asks, and where to change it.
  String _levelLine() {
    final level = _trainer.level;
    final what = switch (_mode) {
      EarMode.intervals => '${_trainer.choices(EarMode.intervals).length} intervals',
      EarMode.notes => switch (level) {
        SkillLevel.beginner => 'the white keys from C4 to C5',
        SkillLevel.intermediate => 'every key from C4 to C5',
        SkillLevel.advanced => 'every key from C3 to C5',
      },
    };
    return '${level.label} level: $what. You can change your level in Settings.';
  }
}

/// The current streak and the best one, as two figures side by side.
class _Streaks extends StatelessWidget {
  const _Streaks({required this.streak, required this.best});

  final int streak;
  final int best;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Streak: $streak in a row. Best streak: $best.',
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            child: _Figure(
              key: const ValueKey('ear-streak'),
              icon: Icons.local_fire_department_rounded,
              value: streak,
              caption: 'in a row',
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _Figure(
              key: const ValueKey('ear-best'),
              icon: Icons.emoji_events_outlined,
              value: best,
              caption: 'best streak',
            ),
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({super.key, required this.icon, required this.value, required this.caption});

  final IconData icon;
  final int value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Icon(icon, size: 22, color: c.primaryText),
        const SizedBox(width: 10),
        Text('$value', style: context.numeral(30, weight: FontWeight.w700)),
        const SizedBox(width: 8),
        Flexible(child: Text(caption, style: context.text.bodySmall, maxLines: 2)),
      ],
    );
  }
}

/// The interval answers as a grid of buttons. After an answer the right one
/// is ticked and a wrong choice crossed, in words and icons as well as colour.
class _AnswerGrid extends StatelessWidget {
  const _AnswerGrid({
    required this.choices,
    required this.result,
    required this.enabled,
    required this.onAnswer,
  });

  final List<int> choices;
  final EarResult? result;

  /// False until the question has been heard.
  final bool enabled;
  final ValueChanged<int> onAnswer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final result = this.result;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final width = constraints.maxWidth;
        // Wide enough that an interval name plus its tick or cross always
        // fits: two columns on phones, more only on wide screens.
        final columns = width >= 760
            ? 4
            : width >= 540
            ? 3
            : 2;
        final cell = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final semitones in choices)
              SizedBox(
                width: cell,
                child: Builder(
                  builder: (context) {
                    final name = kIntervalNames[semitones];
                    final label = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis);
                    if (result == null) {
                      return OutlinedButton(
                        onPressed: enabled ? () => onAnswer(semitones) : null,
                        child: label,
                      );
                    }
                    final right = semitones == result.question.answer;
                    final chosen = semitones == result.given;
                    if (!right && !chosen) return OutlinedButton(onPressed: null, child: label);
                    final color = right ? c.success : c.danger;
                    return Semantics(
                      label: right ? 'Right answer' : 'Your answer, wrong',
                      child: OutlinedButton.icon(
                        onPressed: null,
                        style: OutlinedButton.styleFrom(
                          disabledForegroundColor: c.text,
                          side: BorderSide(color: color, width: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: Icon(
                          right ? Icons.check_circle_rounded : Icons.cancel_rounded,
                          size: 18,
                          color: color,
                        ),
                        label: label,
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Whether the answer was right, the right answer in words, and Next.
class _Feedback extends StatelessWidget {
  const _Feedback({required this.result, required this.onNext});

  final EarResult result;
  final VoidCallback onNext;

  static String _article(String word) => 'aeiou'.contains(word[0].toLowerCase()) ? 'an' : 'a';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final question = result.question;
    final correct = result.correct;
    final color = correct ? c.success : c.danger;

    final String detail, spoken;
    switch (question.mode) {
      case EarMode.intervals:
        final answer = kIntervalNames[question.answer].toLowerCase();
        final given = kIntervalNames[result.given].toLowerCase();
        detail = correct
            ? 'It was ${_article(answer)} $answer.'
            : 'It was ${_article(answer)} $answer. You chose ${_article(given)} $given.';
        spoken = detail;
      case EarMode.notes:
        detail = correct
            ? 'It was ${pitchName(question.answer)}.'
            : 'It was ${pitchName(question.answer)}. You played ${pitchName(result.given)}.';
        spoken = correct
            ? 'It was ${pitchSpoken(question.answer)}.'
            : 'It was ${pitchSpoken(question.answer)}. You played ${pitchSpoken(result.given)}.';
    }
    final verdict = correct ? 'Correct' : 'Not quite';

    return MCard(
      borderColor: color,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: true,
              label: '$verdict. $spoken',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    correct ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    color: color,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(verdict, style: context.text.titleMedium),
                        const SizedBox(height: 2),
                        Text(detail, style: context.text.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: onNext,
            child: const Text('Next', semanticsLabel: 'Next question'),
          ),
        ],
      ),
    );
  }
}
