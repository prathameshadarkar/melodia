import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/transport.dart';
import '../../core/data/composition_repository.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/music/score.dart';
import '../../core/music/score_words.dart';
import '../../core/music/tempo.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../explore/data/demo_feed.dart';
import '../practice/data/melodies.dart';
import 'score_layout.dart';
import 'score_painter.dart';

/// What the score screen needs to know about a piece, wherever it came from.
class ScoreSource {
  const ScoreSource({
    required this.id,
    required this.title,
    required this.credit,
    required this.notes,
    required this.bpm,
    required this.beatsPerBar,
    this.beatUnit = 4,
    this.keyRoot,
    this.scale,
    this.instrument,
    this.own = false,
  });

  final String id;
  final String title;
  final String credit;
  final List<Note> notes;
  final int bpm;
  final int beatsPerBar;
  final int beatUnit;
  final int? keyRoot;
  final String? scale;
  final Instrument? instrument;

  /// One of the user's own pieces, whose key they can set.
  final bool own;

  bool get hasKey => keyRoot != null && scale != null;
}

/// A piece written out as sheet music: read-only, with playback that lights
/// the notes as they sound. Shows one of your compositions, a built-in
/// practice melody, or a demo post.
class ScoreScreen extends ConsumerStatefulWidget {
  const ScoreScreen({super.key, this.compositionId, this.melodyId, this.postId});

  final String? compositionId;
  final String? melodyId;
  final String? postId;

  @override
  ConsumerState<ScoreScreen> createState() => _ScoreScreenState();
}

class _ScoreScreenState extends ConsumerState<ScoreScreen> with SingleTickerProviderStateMixin {
  late final Transport _transport = ref.read(transportProvider);
  late final Ticker _ticker;
  final ScrollController _scroll = ScrollController();

  /// Sixteenths from the start to what is sounding; -1 when not playing.
  final ValueNotifier<int> _playhead = ValueNotifier(-1);

  bool _loading = true;
  ScoreSource? _source;
  ScoreResult? _result;

  // The layout depends on the width, so it is kept until the width changes.
  ScoreLayout? _layout;
  double _layoutWidth = 0;
  double _space = 8;
  int _system = -1;
  final Map<int, GlobalKey> _systemKeys = {};

  String get _playId => 'score-${_source?.id}';

  @override
  void initState() {
    super.initState();
    // Made here, not when first used: a page that never played would
    // otherwise make its ticker while being disposed.
    _ticker = createTicker(_onTick);
    _transport.addListener(_onTransport);
    _load();
  }

  @override
  void dispose() {
    _transport.removeListener(_onTransport);
    if (_source != null && _transport.isPlayingId(_playId)) _transport.stop();
    _ticker.dispose();
    _scroll.dispose();
    _playhead.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    ScoreSource? source;
    if (widget.melodyId != null) {
      final m = BuiltInMelody.byId(widget.melodyId);
      if (m != null) {
        source = ScoreSource(
          id: 'melody-${m.id}',
          title: m.title,
          credit: m.credit,
          notes: m.notes,
          bpm: m.bpm,
          beatsPerBar: m.beatsPerBar,
        );
      }
    } else if (widget.postId != null) {
      final post = demoFeed(DateTime.now()).where((p) => p.id == widget.postId).firstOrNull;
      if (post != null) {
        final c = post.composition;
        source = ScoreSource(
          id: post.id,
          title: c.title,
          credit: post.author.name,
          notes: c.notes,
          bpm: c.bpm,
          beatsPerBar: c.beatsPerBar,
          beatUnit: c.beatUnit,
          keyRoot: c.keyRoot,
          scale: c.scale,
          instrument: c.instrument,
        );
      }
    } else if (widget.compositionId != null) {
      final c = await ref.read(compositionRepositoryProvider).get(widget.compositionId!);
      if (c != null) {
        source = ScoreSource(
          id: c.id,
          title: c.title,
          credit: '',
          notes: c.notes,
          bpm: c.bpm,
          beatsPerBar: c.beatsPerBar,
          beatUnit: c.beatUnit,
          keyRoot: c.keyRoot,
          scale: c.scale,
          instrument: c.instrument,
          own: true,
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _source = source;
      _result = source == null
          ? null
          : spellScore(
              source.notes,
              beatsPerBar: source.beatsPerBar,
              beatUnit: source.beatUnit,
              keyRoot: source.keyRoot,
              scale: source.scale,
              // With no key set, the signature that needs the fewest signs.
              fifths: source.hasKey ? null : fitKeySignature(source.notes),
            );
    });
  }

  // ---- playback ---------------------------------------------------------

  bool get _playing => _source != null && _transport.isPlayingId(_playId);

  void _onTransport() {
    if (!mounted) return;
    if (_playing) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      _playhead.value = -1;
      _system = -1;
    }
    setState(() {});
  }

  void _onTick(Duration _) {
    final beat = _transport.positionBeats;
    final sixteenth = beat < 0 ? -1 : (beat * kSixteenthsPerBeat).floor();
    if (sixteenth == _playhead.value) return;
    _playhead.value = sixteenth;
    final layout = _layout;
    if (layout == null || sixteenth < 0) return;
    final system = layout.systemOfBar(sixteenth ~/ layout.score.barLength);
    if (system != _system) {
      _system = system;
      _follow(system);
    }
  }

  /// Keeps the line being played in view.
  void _follow(int system) {
    final target = _systemKeys[system]?.currentContext;
    if (target == null) return;
    final still = MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(
      target,
      alignment: 0.3,
      duration: still ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _toggle() {
    if (_playing) {
      _transport.stop();
    } else {
      _playFrom(0);
    }
  }

  /// Starts playing at the first beat of [bar] (counted from 0), whatever
  /// was playing before.
  void _playFrom(int bar) {
    final source = _source!;
    final score = _result;
    if (score is! Score) return;
    _transport.play(
      id: _playId,
      notes: source.notes,
      bpm: source.bpm.toDouble(),
      instrument: source.instrument,
      // Bars are counted in sixteenths; the transport in quarter-note beats.
      startBeat: bar * score.barLength / kSixteenthsPerBeat,
      beatsPerBar: source.beatsPerBar,
    );
  }

  // ---- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sheet music'),
        actions: [
          // In the bar, not floating over the page: nothing covers the music.
          if (result is Score)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _toggle,
                icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 18),
                label: Text(_playing ? 'Stop' : 'Play'),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : source == null
          ? const EmptyState(
              icon: Icons.music_off_rounded,
              title: 'Nothing to show',
              message: 'This piece is no longer here.',
            )
          : switch (result!) {
              Unscorable(:final reason) => EmptyState(
                icon: Icons.music_off_rounded,
                title: 'No sheet music for this piece',
                message: reason,
              ),
              final Score score => _page(source, score),
            },
    );
  }

  Widget _page(ScoreSource source, Score score) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          const margin = 16.0;
          final width = constraints.maxWidth.clamp(0.0, 960.0) - margin * 2;
          if (_layout == null || width != _layoutWidth) {
            // Large enough to read; smaller only if the widest bar needs it.
            var space = (width / 44).clamp(7.0, 11.0);
            final needed = widestBar(score) * space;
            if (needed > width) space = width / widestBar(score);
            _space = space;
            _layoutWidth = width;
            _layout = layoutScore(score, width: width / space);
            _systemKeys.clear();
          }
          final layout = _layout!;
          final colors = context.colors;
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: width + margin * 2,
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(margin, 8, margin, 32),
                itemCount: layout.systems.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) return _heading(source, score);
                  final index = i - 1;
                  final system = layout.systems[index];
                  return Padding(
                    key: _systemKeys.putIfAbsent(index, GlobalKey.new),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      width: width,
                      height: system.height * _space,
                      child: Stack(
                        children: [
                          // The drawing says nothing to a screen reader;
                          // the bars laid over it do.
                          Positioned.fill(
                            child: ExcludeSemantics(
                              child: CustomPaint(
                                painter: SystemPainter(
                                  layout: layout,
                                  index: index,
                                  space: _space,
                                  ink: colors.text,
                                  live: colors.accent,
                                  playhead: _playhead,
                                ),
                              ),
                            ),
                          ),
                          for (final bar in system.bars) _barTarget(score, system, bar),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// One bar of a line, as something to tap: it plays from there. Also the
  /// bar in words, for screen readers.
  Widget _barTarget(Score score, SystemLayout system, BarLayout bar) {
    // The first bar of a line takes the clef and key signature with it, so
    // there is no dead strip at the left.
    final left = identical(bar, system.bars.first) ? 0.0 : bar.x * _space;
    final right = (bar.x + bar.width) * _space;
    return Positioned(
      left: left,
      width: right - left,
      top: 0,
      bottom: 0,
      child: Semantics(
        container: true,
        button: true,
        label: barWords(score, bar.index),
        onTapHint: 'play from this bar',
        excludeSemantics: true,
        onTap: () => _playFrom(bar.index),
        child: InkWell(borderRadius: BorderRadius.circular(8), onTap: () => _playFrom(bar.index)),
      ),
    );
  }

  Widget _heading(ScoreSource source, Score score) {
    final remarks = [
      if (score.rounded) 'Timing is rounded to the nearest sixteenth note.',
      if (score.shortened) 'Notes that run into the next one are written shorter.',
      if (source.own && !source.hasKey && score.fifths != 0)
        'This piece has no key set, so the key signature is the one that fits its notes. '
            'Set the key on the piece\'s page.',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 18),
      child: Column(
        children: [
          Semantics(
            header: true,
            child: Text(source.title, textAlign: TextAlign.center, style: context.serif(28)),
          ),
          if (source.credit.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(source.credit, textAlign: TextAlign.center, style: context.text.bodyMedium),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              label:
                  '${tempoMarking(source.bpm)}, ${source.bpm} beats a minute. '
                  '${headingWords(score)}.',
              child: ExcludeSemantics(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: tempoMarking(source.bpm), style: context.marking(size: 17)),
                      TextSpan(
                        text: '   ${source.bpm}',
                        style: context.numeral(14, color: context.colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Tap a bar to play from there.', style: context.text.bodySmall),
            ),
          ),
          for (final remark in remarks)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(remark, style: context.text.bodySmall),
              ),
            ),
        ],
      ),
    );
  }
}
