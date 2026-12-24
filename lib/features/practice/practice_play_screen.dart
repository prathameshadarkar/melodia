import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/transport.dart';
import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/music/tempo.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/piano_keyboard.dart';
import '../../core/widgets/sound_loading.dart';
import '../explore/data/demo_feed.dart';
import 'data/melodies.dart';
import 'practice_scorer.dart';

enum _Phase { loading, ready, running, listening, finished, missing }

/// Practice mode: notes fall toward the keyboard and you play each one as it
/// reaches the line. Works with your own compositions, the built-in
/// public-domain melodies and demo posts, and ends with an accuracy score.
class PracticePlayScreen extends ConsumerStatefulWidget {
  const PracticePlayScreen({super.key, this.compositionId, this.melodyId, this.postId});

  final String? compositionId;
  final String? melodyId;
  final String? postId;

  @override
  ConsumerState<PracticePlayScreen> createState() => _PracticePlayScreenState();
}

class _PracticePlayScreenState extends ConsumerState<PracticePlayScreen>
    with SingleTickerProviderStateMixin {
  static const _playId = 'practice';

  late final Transport _transport;
  late final AudioEngine _engine;
  late final SessionRepository _sessions;
  late final Ticker _ticker;

  _Phase _phase = _Phase.loading;
  String _title = '';
  List<Note> _notes = const [];
  int _bpm = 100;
  int _beatsPerBar = 4;
  Instrument _instrument = Instrument.piano;

  double _tempoScale = 1;
  bool _click = true;
  int _whiteKeys = 0;
  PracticeRange _range = const PracticeRange(60, 76);
  List<Note> _targets = const [];
  List<Note> _accompaniment = const [];
  PracticeScorer? _scorer;

  /// Repaints the falling notes every frame.
  final _frame = ValueNotifier<double>(0);

  /// Keys to press right now.
  final _due = ValueNotifier<Set<int>>(const {});
  final _feedback = ValueNotifier<Judgement?>(null);
  Timer? _feedbackTimer;
  final Map<int, int> _voices = {};

  DateTime? _startedAt;
  int _keysPlayed = 0;
  double? _lastAccuracy;
  bool _everScored = false;

  double get _playBpm => _bpm * _tempoScale;

  double get _latencyBeats => ref.read(settingsProvider).latencyMs / 1000 * _playBpm / 60;

  @override
  void initState() {
    super.initState();
    _transport = ref.read(transportProvider);
    _engine = ref.read(audioEngineProvider);
    _sessions = ref.read(sessionRepositoryProvider);
    _ticker = createTicker(_onTick);
    _load();
  }

  Future<void> _load() async {
    String? title;
    List<Note> notes = const [];
    if (widget.melodyId != null) {
      final m = BuiltInMelody.byId(widget.melodyId);
      if (m != null) {
        title = m.title;
        notes = m.notes;
        _bpm = m.bpm;
        _beatsPerBar = m.beatsPerBar;
        _instrument = ref.read(settingsProvider).defaultInstrument;
      }
    } else if (widget.postId != null) {
      final post = demoFeed(DateTime.now()).where((p) => p.id == widget.postId).firstOrNull;
      if (post != null) {
        final c = post.composition;
        title = c.title;
        notes = c.notes;
        _bpm = c.bpm;
        _beatsPerBar = c.beatsPerBar;
        _instrument = c.instrument;
      }
    } else if (widget.compositionId != null) {
      final c = await ref.read(compositionRepositoryProvider).get(widget.compositionId!);
      if (c != null) {
        title = c.title;
        notes = c.notes;
        _bpm = c.bpm;
        _beatsPerBar = c.beatsPerBar;
        _instrument = c.instrument;
      }
    }
    if (!mounted) return;
    if (title == null || notes.isEmpty) {
      setState(() => _phase = _Phase.missing);
      return;
    }
    unawaited(_engine.useInstrument(_instrument).catchError((Object _) {}));
    setState(() {
      _title = title!;
      _notes = sortedNotes(notes);
      _phase = _Phase.ready;
      _whiteKeys = 0; // forces the range to be chosen on first layout
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    if (_transport.isPlayingId(_playId)) _transport.stop();
    for (final v in _voices.values) {
      _engine.noteOff(v);
    }
    _feedbackTimer?.cancel();
    _logSession();
    _frame.dispose();
    _due.dispose();
    _feedback.dispose();
    super.dispose();
  }

  void _logSession() {
    final started = _startedAt;
    // Listening without touching a key isn't practice.
    if (started == null || _keysPlayed == 0) return;
    unawaited(
      _sessions.log(
        kind: SessionKind.practice,
        startedAt: started,
        durationSeconds: DateTime.now().difference(started).inSeconds,
        notesPlayed: _keysPlayed,
        accuracy: _everScored ? _lastAccuracy : null,
        label: _title,
      ),
    );
  }

  /// Fits as many keys as stay comfortably playable, then picks which ones.
  void _fitRange(double width) {
    // Keys stay at least 44 wide, the minimum comfortable touch target.
    final keys = (width / 44).floor().clamp(7, 22);
    if (keys == _whiteKeys) return;
    _whiteKeys = keys;
    _range = choosePracticeRange(_notes, keys);
    _targets = [
      for (final n in _notes)
        if (_range.contains(n.pitch)) n,
    ];
    _accompaniment = [
      for (final n in _notes)
        if (!_range.contains(n.pitch)) n,
    ];
  }

  // ---- running ----------------------------------------------------------

  Future<void> _start({required bool listen}) async {
    _transport.stop();
    _startedAt ??= DateTime.now();
    final scorer = listen ? null : PracticeScorer(_targets, bpm: _playBpm);
    setState(() {
      _scorer = scorer;
      _phase = listen ? _Phase.listening : _Phase.running;
    });
    _feedback.value = null;
    if (!_ticker.isActive) unawaited(_ticker.start());
    final finished = await _transport.play(
      id: _playId,
      // When you play, the app only plays what is outside your keys.
      notes: listen ? _notes : _accompaniment,
      bpm: _playBpm,
      instrument: _instrument,
      endBeat: notesLength(_notes) + 1,
      countInBeats: _beatsPerBar,
      metronome: _click,
      beatsPerBar: _beatsPerBar,
    );
    if (!mounted) return;
    _ticker.stop();
    _due.value = const {};
    if (!finished) {
      // Stopped early: back to the start card, nothing scored.
      if (_phase != _Phase.finished) setState(() => _phase = _Phase.ready);
      return;
    }
    if (scorer != null) {
      scorer.advance(double.infinity);
      _lastAccuracy = scorer.accuracy;
      _everScored = true;
      setState(() => _phase = _Phase.finished);
    } else {
      setState(() => _phase = _Phase.ready);
    }
  }

  void _stop() => _transport.stop();

  void _onTick(Duration _) {
    final beat = _transport.positionBeats;
    _frame.value = beat;
    final scorer = _scorer;
    if (scorer != null && _phase == _Phase.running) {
      if (scorer.advance(beat - _latencyBeats) > 0) _flash(Judgement.miss);
    }
    // Light the keys whose notes are at the line.
    final due = <int>{};
    for (final n in _targets) {
      if (n.start > beat + 0.05) break;
      if (beat < n.end) due.add(n.pitch);
    }
    if (due.length != _due.value.length || !due.containsAll(_due.value)) _due.value = due;
  }

  void _flash(Judgement judgement) {
    _feedback.value = judgement;
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(milliseconds: 700), () => _feedback.value = null);
  }

  void _keyDown(int pitch, int velocity) {
    _keysPlayed++;
    final old = _voices.remove(pitch);
    if (old != null) _engine.noteOff(old);
    _voices[pitch] = _engine.noteOn(pitch, velocity: velocity);
    final scorer = _scorer;
    if (scorer != null && _phase == _Phase.running) {
      final judgement = scorer.press(pitch, _transport.positionBeats - _latencyBeats);
      if (judgement != null) _flash(judgement);
    }
  }

  void _keyUp(int pitch) {
    final v = _voices.remove(pitch);
    if (v != null) _engine.noteOff(v);
  }

  // ---- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_phase == _Phase.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_phase == _Phase.missing) {
      return Scaffold(
        appBar: AppBar(title: const Text('Practice')),
        body: const EmptyState(
          icon: Icons.music_off_rounded,
          title: 'Nothing to practise',
          message: 'This piece has no notes yet, or it is no longer here.',
        ),
      );
    }
    final colors = context.colors;
    final active = _phase == _Phase.running || _phase == _Phase.listening;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            _fitRange(box.maxWidth);
            final compact = box.maxHeight < 520;
            final keyboardHeight = compact ? box.maxHeight * 0.36 : 190.0;
            final layout = KeyboardLayout(
              lowPitch: _range.low,
              highPitch: _range.high,
              whiteWidth: box.maxWidth / _whiteKeys,
              height: keyboardHeight,
            );
            return Column(
              children: [
                _topBar(active),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ExcludeSemantics(
                          // Clipped, so notes still above the area don't
                          // paint over the title.
                          child: ClipRect(
                            child: CustomPaint(
                              painter: _FallingPainter(
                                frame: _frame,
                                layout: layout,
                                targets: _targets,
                                scorer: _scorer,
                                colors: colors,
                                beatsPerBar: _beatsPerBar,
                                active: active,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (active)
                        Positioned(left: 0, right: 0, bottom: 14, child: _feedbackLabel()),
                      if (active) Positioned(top: 8, left: 0, right: 0, child: _countIn()),
                      if (_phase == _Phase.ready) Positioned.fill(child: _startCard(compact)),
                      if (_phase == _Phase.finished) Positioned.fill(child: _results(compact)),
                    ],
                  ),
                ),
                SizedBox(
                  height: keyboardHeight,
                  child: SoundLoadingNotice(
                    child: PianoKeyboard(
                      lowPitch: _range.low,
                      highPitch: _range.high,
                      onNoteOn: _keyDown,
                      onNoteOff: _keyUp,
                      highlights: _due,
                      labelAllKeys: layout.whiteWidth >= 34,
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

  Widget _topBar(bool active) {
    final colors = context.colors;
    return Row(
      children: [
        const CloseButton(),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_title, style: context.serif(19), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: tempoMarking(_playBpm.round()),
                      style: context.marking(size: 14),
                    ),
                    TextSpan(
                      text: '  ${_playBpm.round()}',
                      style: context.numeral(12.5, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (active)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton.icon(
              onPressed: _stop,
              icon: const Icon(Icons.stop_rounded, size: 18),
              label: const Text('Stop'),
            ),
          )
        else
          IconButton(
            tooltip: 'Sheet music',
            onPressed: () => context.push(
              Routes.score(
                compositionId: widget.compositionId,
                melodyId: widget.melodyId,
                postId: widget.postId,
              ),
            ),
            icon: const Icon(Icons.queue_music_rounded),
          ),
      ],
    );
  }

  Widget _countIn() {
    return ValueListenableBuilder<double>(
      valueListenable: _frame,
      builder: (context, beat, _) {
        if (beat >= 0) return const SizedBox.shrink();
        return Center(
          child: Semantics(
            liveRegion: true,
            child: Text('${(-beat).ceil()}', style: context.serif(64)),
          ),
        );
      },
    );
  }

  Widget _feedbackLabel() {
    final colors = context.colors;
    return ValueListenableBuilder<Judgement?>(
      valueListenable: _feedback,
      builder: (context, j, _) {
        if (j == null) return const SizedBox(height: 28);
        final (icon, color) = switch (j) {
          Judgement.perfect => (Icons.done_all_rounded, colors.success),
          Judgement.good => (Icons.done_rounded, colors.success),
          Judgement.miss => (Icons.remove_rounded, colors.textMuted),
          Judgement.extra => (Icons.close_rounded, colors.danger),
        };
        return Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: colors.bg.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Text(j.label, style: context.text.labelLarge!.copyWith(color: color)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tempoChoice() {
    return SegmentedButton<double>(
      segments: const [
        ButtonSegment(value: 0.5, label: Text('Half')),
        ButtonSegment(value: 0.75, label: Text('Slower')),
        ButtonSegment(value: 1, label: Text('Full')),
      ],
      selected: {_tempoScale},
      showSelectedIcon: false,
      onSelectionChanged: (s) => setState(() => _tempoScale = s.first),
    );
  }

  Widget _panel(bool compact, List<Widget> children) {
    final colors = context.colors;
    // A Material, so the switch and buttons inside draw their ink on it.
    return Material(
      color: colors.bg.withValues(alpha: 0.9),
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 6 : 20),
          child: ConstrainedBox(
            // Sideways there is width to spare and little height.
            constraints: BoxConstraints(maxWidth: compact ? 640 : 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }

  Widget _startCard(bool compact) {
    final outside = _accompaniment.length;
    final intro = Text(
      'Play each note as it reaches the line.',
      style: context.text.bodyLarge,
      textAlign: TextAlign.center,
    );
    final played = outside == 0
        ? null
        : Text(
            '$outside ${outside == 1 ? 'note is' : 'notes are'} outside these keys and '
            'will be played for you.${compact ? '' : ' Turn the phone sideways for more keys.'}',
            style: context.text.bodySmall,
            textAlign: TextAlign.center,
          );
    final buttons = Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _start(listen: true),
            icon: const Icon(Icons.hearing_rounded),
            label: const Text('Listen first'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: _targets.isEmpty ? null : () => _start(listen: false),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Start'),
          ),
        ),
      ],
    );
    if (compact) {
      // One row for tempo and click, one for the buttons.
      return _panel(compact, [
        intro,
        ?played,
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _tempoChoice(),
            const SizedBox(width: 20),
            MergeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Metronome click', style: context.text.labelLarge),
                  const SizedBox(width: 8),
                  Switch(value: _click, onChanged: (v) => setState(() => _click = v)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        buttons,
      ]);
    }
    return _panel(compact, [
      intro,
      if (played != null) ...[const SizedBox(height: 6), played],
      const SizedBox(height: 18),
      _tempoChoice(),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Metronome click'),
        value: _click,
        onChanged: (v) => setState(() => _click = v),
      ),
      const SizedBox(height: 10),
      buttons,
    ]);
  }

  Widget _results(bool compact) {
    final s = _scorer!;
    final colors = context.colors;
    final percent = (s.accuracy * 100).round();
    final verdict = percent >= 95
        ? 'Beautifully played'
        : percent >= 80
        ? 'Well played'
        : percent >= 50
        ? 'Getting there'
        : 'Try it slower';
    Widget count(String label, int value, IconData icon, Color color) => Expanded(
      child: MergeSemantics(
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 2),
            Text('$value', style: context.numeral(20)),
            Text(label, style: context.text.labelSmall),
          ],
        ),
      ),
    );
    final score = Semantics(
      liveRegion: true,
      label: '$verdict. Accuracy $percent percent',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: compact ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Text(verdict, style: context.marking(size: compact ? 16 : 20)),
          Text('$percent%', style: context.serif(compact ? 40 : 64)),
        ],
      ),
    );
    final counts = Row(
      children: [
        count('Perfect', s.perfect, Icons.done_all_rounded, colors.success),
        count('Good', s.good, Icons.done_rounded, colors.success),
        count('Missed', s.missed, Icons.remove_rounded, colors.textMuted),
        count('Extra', s.extra, Icons.close_rounded, colors.danger),
      ],
    );
    final done = OutlinedButton(
      onPressed: () => Navigator.of(context).maybePop(),
      child: const Text('Done'),
    );
    final again = FilledButton.icon(
      onPressed: () => _start(listen: false),
      icon: const Icon(Icons.replay_rounded),
      label: const Text('Try again'),
    );
    if (compact) {
      // Score beside the counts, then tempo and buttons on one row.
      return _panel(compact, [
        Row(
          children: [
            score,
            const SizedBox(width: 24),
            Expanded(child: counts),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _tempoChoice(),
            const SizedBox(width: 12),
            Expanded(child: done),
            const SizedBox(width: 8),
            Expanded(child: again),
          ],
        ),
      ]);
    }
    return _panel(compact, [
      score,
      const SizedBox(height: 14),
      counts,
      const SizedBox(height: 18),
      _tempoChoice(),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(child: done),
          const SizedBox(width: 10),
          Expanded(child: again),
        ],
      ),
    ]);
  }
}

class _FallingPainter extends CustomPainter {
  _FallingPainter({
    required this.frame,
    required this.layout,
    required this.targets,
    required this.scorer,
    required this.colors,
    required this.beatsPerBar,
    required this.active,
  }) : super(repaint: frame);

  final ValueListenable<double> frame;
  final KeyboardLayout layout;
  final List<Note> targets;
  final PracticeScorer? scorer;
  final MelodiaColors colors;
  final int beatsPerBar;
  final bool active;

  /// Beats visible between the top of the area and the line.
  static const _visibleBeats = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.inset);
    final beat = active ? frame.value : -beatsPerBar.toDouble();
    final pxPerBeat = size.height / _visibleBeats;
    double yAt(double b) => size.height - (b - beat) * pxPerBeat;

    // Lanes: a faint column above every black key, so notes line up by eye.
    final lane = Paint()..color = colors.text.withValues(alpha: 0.035);
    for (var p = layout.lowPitch; p <= layout.highPitch; p++) {
      if (isBlackKey(p)) {
        final r = layout.keyRect(p);
        canvas.drawRect(Rect.fromLTWH(r.left, 0, r.width, size.height), lane);
      }
    }
    // Beat and bar lines sliding down with the music.
    final line = Paint()..strokeWidth = 1;
    final first = beat.floor();
    for (var b = first; b <= first + _visibleBeats + 1; b++) {
      if (b < 0) continue;
      final y = yAt(b.toDouble());
      if (y < 0 || y > size.height) continue;
      line.color = colors.text.withValues(alpha: b % beatsPerBar == 0 ? 0.16 : 0.06);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    for (var i = 0; i < targets.length; i++) {
      final n = targets[i];
      final bottom = yAt(n.start);
      final top = yAt(n.end);
      if (bottom < -4) break; // everything after is higher still
      if (top > size.height + 4) continue;
      final key = layout.keyRect(n.pitch);
      final inset = isBlackKey(n.pitch) ? 1.0 : math.min(6.0, key.width * 0.14);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTRB(key.left + inset, top + 1, key.right - inset, math.max(bottom - 1, top + 6)),
        const Radius.circular(6),
      );
      final result = scorer?.resultAt(i);
      final base = colors.note(n.pitch);
      switch (result) {
        case null:
          canvas.drawRRect(rect, Paint()..color = base);
        case Judgement.perfect || Judgement.good:
          // Hit: filled, with a ring in the page's ink and a tick.
          canvas.drawRRect(rect, Paint()..color = colors.success);
          canvas.drawRRect(
            rect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = colors.isDark ? Colors.white : colors.text,
          );
          _tick(canvas, rect.outerRect);
        case Judgement.miss || Judgement.extra:
          // Missed: hollow.
          canvas.drawRRect(
            rect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = colors.textMuted,
          );
      }
    }
  }

  void _tick(Canvas canvas, Rect r) {
    if (r.width < 14 || r.height < 14) return;
    final c = Offset(r.center.dx, r.bottom - 9);
    final path = Path()
      ..moveTo(c.dx - 4, c.dy)
      ..lineTo(c.dx - 1, c.dy + 3)
      ..lineTo(c.dx + 4, c.dy - 3);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        // On the fill it sits on: mint in the dark themes, deep green in Light.
        ..color = colors.isDark ? const Color(0xFF0E2A24) : Colors.white,
    );
  }

  @override
  bool shouldRepaint(_FallingPainter old) =>
      old.layout != layout ||
      old.scorer != scorer ||
      old.colors != colors ||
      old.active != active ||
      !identical(old.targets, targets);
}
