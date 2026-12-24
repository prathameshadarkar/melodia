import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/transport.dart';
import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/tempo.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/playback_tracker.dart';
import 'tap_tempo.dart';
import 'time_signature.dart';

/// Metronome and tempo: set a tempo by slider, buttons, presets or tapping,
/// pick a time signature, and hear it clicked with beat 1 accented.
///
/// Opened on its own it starts from the default tempo and changes nothing
/// else. Opened with [compositionId] it starts from that composition's tempo
/// and time signature and saves changes back to it.
class MetronomeScreen extends ConsumerStatefulWidget {
  const MetronomeScreen({super.key, this.compositionId});

  /// The composition whose tempo and time signature are being set, if any.
  final String? compositionId;

  @override
  ConsumerState<MetronomeScreen> createState() => _MetronomeScreenState();
}

class _MetronomeScreenState extends ConsumerState<MetronomeScreen>
    with SingleTickerProviderStateMixin {
  static const _playId = 'metronome';

  late final Transport _transport;
  late final CompositionRepository _repository;
  late final PlaybackTracker _tracker;
  final TapTempo _tapTempo = TapTempo();

  int _bpm = 120;
  TimeSignature _signature = TimeSignature.common;

  /// Tempo and signature as last applied to the click and saved.
  int _appliedBpm = 120;
  TimeSignature _appliedSignature = TimeSignature.common;

  /// The composition's own time signature when it isn't one the picker
  /// lists, kept on offer so it can be chosen again after trying another.
  TimeSignature? _ownSignature;

  /// False until the composition (if any) has loaded and set the controls.
  bool _seeded = false;

  /// Taps in the current tap-tempo count, for the pad's hint.
  int _taps = 0;
  Timer? _tapIdle;

  /// When the finger landed on the tap pad, on the tap counter's clock.
  Duration? _tapDownAt;

  /// True between a tap being counted on touch-down and the same gesture's
  /// `onTap`, so it isn't counted twice.
  bool _tapCounted = false;

  @override
  void initState() {
    super.initState();
    _transport = ref.read(transportProvider);
    _repository = ref.read(compositionRepositoryProvider);
    _tracker = PlaybackTracker(transport: _transport, vsync: this, playId: _playId);
    if (widget.compositionId == null) {
      _bpm = ref.read(settingsProvider).defaultBpm.clamp(kMinBpm, kMaxBpm);
      _appliedBpm = _bpm;
      _seeded = true;
    }
  }

  @override
  void dispose() {
    _tapIdle?.cancel();
    _tracker.dispose();
    // Normally already stopped when the route popped; this covers the screen
    // being removed any other way.
    _stopClick();
    super.dispose();
  }

  bool get _running => _transport.isPlayingId(_playId);

  void _stopClick() {
    if (_running) _transport.stop();
  }

  void _startClick() {
    unawaited(
      _transport.play(
        id: _playId,
        notes: const [],
        bpm: _signature.clickBpm(_bpm),
        endBeat: double.infinity,
        metronome: true,
        beatsPerBar: _signature.beats,
      ),
    );
  }

  /// Starts the controls from [composition]'s tempo and time signature.
  void _seed(Composition composition) {
    _bpm = composition.bpm.clamp(kMinBpm, kMaxBpm);
    _signature = TimeSignature(
      math.max(1, composition.beatsPerBar),
      math.max(1, composition.beatUnit),
    );
    if (!TimeSignature.presets.contains(_signature)) _ownSignature = _signature;
    _appliedBpm = _bpm;
    _appliedSignature = _signature;
    _seeded = true;
  }

  /// Applies the tempo and signature on screen: restarts the click if it is
  /// running and saves to the composition, if there is one. Called when a
  /// slider drag ends or a button is pressed, not on every slider tick.
  void _commit() {
    if (_bpm == _appliedBpm && _signature == _appliedSignature) return;
    _appliedBpm = _bpm;
    _appliedSignature = _signature;
    if (_running) _startClick();
    unawaited(_save(_bpm, _signature));
  }

  Future<void> _save(int bpm, TimeSignature signature) async {
    final id = widget.compositionId;
    if (id == null) return;
    try {
      // Read the row again so nothing else about it is overwritten.
      final current = await _repository.get(id);
      if (current == null) return;
      await _repository.save(
        current.copyWith(bpm: bpm, beatsPerBar: signature.beats, beatUnit: signature.unit),
      );
    } catch (_) {
      if (mounted) showSnack(context, 'Could not save the tempo.');
    }
  }

  void _setBpm(int bpm) {
    final next = bpm.clamp(kMinBpm, kMaxBpm);
    if (next == _bpm) return;
    setState(() => _bpm = next);
    _commit();
  }

  void _setSignature(TimeSignature signature) {
    if (signature == _signature) return;
    setState(() => _signature = signature);
    _commit();
  }

  /// Counts a tap made at [at], or now when no touch-down time is known.
  void _countTap([Duration? at]) {
    final bpm = at == null ? _tapTempo.tap() : _tapTempo.tapAt(at);
    _tapIdle?.cancel();
    _tapIdle = Timer(_tapTempo.timeout, () {
      if (mounted) setState(() => _taps = 0);
    });
    setState(() {
      _taps = _tapTempo.tapCount;
      if (bpm != null) _bpm = bpm;
    });
    if (bpm != null) _commit();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.compositionId;
    final loaded = id == null ? null : ref.watch(compositionProvider(id));
    final composition = loaded?.value;
    if (composition != null && !_seeded) _seed(composition);
    if (id != null) {
      // The composition was deleted while the click was running.
      ref.listen(compositionProvider(id), (_, next) {
        if (!next.isLoading && next.value == null) _stopClick();
      });
    }

    final ready = _seeded && (id == null || composition != null);
    final Widget body;
    if (ready) {
      body = _controls(context, composition);
    } else if (loaded != null && loaded.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = const EmptyState(
        icon: Icons.music_off_rounded,
        title: 'Composition not found',
        message: 'It may have been deleted. Go back and open the metronome from another one.',
      );
    }

    return PopScope(
      // Stop the click as the screen is left, while the tree can still
      // rebuild in response.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _stopClick();
      },
      child: Scaffold(
        appBar: AppBar(
          title: composition == null
              ? const Text('Metronome')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Metronome'),
                    Text(
                      composition.title,
                      style: context.serif(14, color: context.colors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
        ),
        body: SafeArea(child: body),
      ),
    );
  }

  Widget _controls(BuildContext context, Composition? composition) {
    final c = context.colors;
    // A composition can carry a signature the picker doesn't list.
    final signatures = [?_ownSignature, ...TimeSignature.presets];

    // What the metronome shows: where the changes go, the beat, the tempo.
    final face = <Widget>[
      if (composition != null) ...[
        _SavedToLine(title: composition.title),
        const SizedBox(height: 14),
      ],
      _BeatWell(
        signature: _signature,
        position: _tracker.position,
        reduceMotion: context.reduceMotion,
      ),
      const SizedBox(height: 22),
      _TempoReadout(bpm: _bpm),
    ];

    // What changes it.
    final adjusters = <Widget>[
      Row(
        children: [
          IconButton(
            tooltip: 'Decrease tempo',
            onPressed: _bpm > kMinBpm ? () => _setBpm(_bpm - 1) : null,
            style: IconButton.styleFrom(backgroundColor: c.card, foregroundColor: c.text),
            icon: const Icon(Icons.remove_rounded),
          ),
          Expanded(
            child: Slider(
              value: _bpm.toDouble(),
              min: kMinBpm.toDouble(),
              max: kMaxBpm.toDouble(),
              semanticFormatterCallback: (v) => '${v.round()} beats per minute',
              onChanged: (v) => setState(() => _bpm = v.round()),
              onChangeEnd: (_) => _commit(),
            ),
          ),
          IconButton(
            tooltip: 'Increase tempo',
            onPressed: _bpm < kMaxBpm ? () => _setBpm(_bpm + 1) : null,
            style: IconButton.styleFrom(backgroundColor: c.card, foregroundColor: c.text),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 48,
        child: _EdgeFade(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kTempoPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final preset = kTempoPresets[i];
              return ActionChip(
                tooltip: 'Set the tempo to $preset',
                onPressed: () => _setBpm(preset),
                label: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: tempoMarking(preset),
                        style: context.marking(size: 14.5, color: c.text),
                      ),
                      TextSpan(
                        text: '  $preset',
                        style: context.numeral(13, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 26),
      const SectionLabel('Time signature'),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final signature in signatures)
            ChoiceChip(
              label: Text(signature.label, semanticsLabel: signature.spoken),
              selected: signature == _signature,
              showCheckmark: true,
              onSelected: (_) => _setSignature(signature),
            ),
        ],
      ),
      const SizedBox(height: 26),
      _tapPad(context),
    ];

    final startStop = SizedBox(
      width: double.infinity,
      height: 56,
      child: ListenableBuilder(
        listenable: _transport,
        builder: (context, _) {
          final running = _running;
          return FilledButton.icon(
            onPressed: running ? _transport.stop : _startClick,
            // Coral while the click is live.
            style: running
                ? FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: c.onAccent)
                : null,
            icon: Icon(running ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(running ? 'Stop' : 'Start'),
          );
        },
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // A phone on its side is too short for one column: the beat and the
        // Start button stay on the left while the controls scroll beside them.
        final sideBySide = constraints.maxHeight < 520 && constraints.maxWidth >= 560;
        if (sideBySide) {
          return ContentWidth(
            maxWidth: 960,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [...face, const SizedBox(height: 18), startStop],
                    ),
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 20, 16),
                    children: adjusters,
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          children: [
            Expanded(
              child: ContentWidth(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [...face, const SizedBox(height: 10), ...adjusters],
                ),
              ),
            ),
            ContentWidth(
              child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: startStop),
            ),
          ],
        );
      },
    );
  }

  /// A pad to tap in time. The moment of each tap is read when the finger
  /// lands, but the tap only counts once the gesture is known to be a tap,
  /// so starting a scroll on the pad doesn't change the tempo.
  Widget _tapPad(BuildContext context) {
    final c = context.colors;
    final hint = switch (_taps) {
      0 => 'Tap here in time with the music',
      1 => 'Tap again',
      _ => 'Keep tapping to steady it',
    };
    return Listener(
      onPointerDown: (_) => _tapDownAt = _tapTempo.now,
      child: Semantics(
        button: true,
        label: 'Tap tempo',
        hint: 'Activate repeatedly in time with the music to set the tempo',
        child: Material(
          color: c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: c.isDark ? BorderSide.none : BorderSide(color: c.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTapDown: (_) {
              _tapCounted = true;
              _countTap(_tapDownAt);
            },
            onTapCancel: () => _tapCounted = false,
            // Keyboards and screen readers activate without a touch-down.
            onTap: () {
              if (_tapCounted) {
                _tapCounted = false;
              } else {
                _countTap();
              }
            },
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 96),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Row(
                    children: [
                      Icon(Icons.touch_app_rounded, size: 30, color: c.primaryText),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('Tap tempo', style: context.text.titleMedium),
                            const SizedBox(height: 2),
                            Text(hint, style: context.text.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades whichever end of a sideways-scrolling row has more beyond it, so
/// it is plain that the row scrolls.
class _EdgeFade extends StatefulWidget {
  const _EdgeFade({required this.child});

  final Widget child;

  @override
  State<_EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<_EdgeFade> {
  bool _moreBefore = false;
  bool _moreAfter = false;

  bool _update(ScrollMetrics metrics) {
    final before = metrics.extentBefore > 0.5, after = metrics.extentAfter > 0.5;
    if (before != _moreBefore || after != _moreAfter) {
      setState(() {
        _moreBefore = before;
        _moreAfter = after;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    const clear = Color(0x00FFFFFF), solid = Color(0xFFFFFFFF);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _update(n.metrics),
        child: ShaderMask(
          // Only the alpha of these colours is used: the mask keeps the row
          // where it is solid and lets it fade out where it is clear.
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: [_moreBefore ? clear : solid, solid, solid, _moreAfter ? clear : solid],
            stops: const [0, 0.1, 0.9, 1],
          ).createShader(bounds),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Says which composition the changes go to.
class _SavedToLine extends StatelessWidget {
  const _SavedToLine({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.save_outlined, size: 18, color: c.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Changes are saved to '),
                TextSpan(
                  text: title,
                  style: context.serif(15, color: c.textSecondary),
                ),
                const TextSpan(text: '.'),
              ],
            ),
            style: context.text.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// The tempo as a score writes it: the Italian marking, then the number.
/// The number sits in the middle on tabular figures, so it holds still while
/// the marking beside it changes.
class _TempoReadout extends StatelessWidget {
  const _TempoReadout({required this.bpm});

  final int bpm;

  @override
  Widget build(BuildContext context) {
    final marking = tempoMarking(bpm);
    return Semantics(
      container: true,
      label: 'Tempo: $bpm beats per minute, $marking',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(marking, style: context.marking(size: 22), maxLines: 1),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text('$bpm', style: context.numeral(64, weight: FontWeight.w700)),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('BPM', style: context.text.labelMedium, maxLines: 1),
            ),
          ),
        ],
      ),
    );
  }
}

/// The beat indicator in its recessed well: one dot for each beat of the bar.
class _BeatWell extends StatelessWidget {
  const _BeatWell({required this.signature, required this.position, required this.reduceMotion});

  final TimeSignature signature;

  /// Clicks since the metronome started, or null while it is stopped.
  final ValueListenable<double?> position;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final beats = signature.beats;
    return Semantics(
      container: true,
      label:
          'Beat indicator, ${signature.spoken}, $beats ${beats == 1 ? 'beat' : 'beats'} in a bar',
      child: Container(
        decoration: BoxDecoration(color: c.inset, borderRadius: BorderRadius.circular(20)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _BeatLayout(beats: beats, width: constraints.maxWidth);
            return CustomPaint(
              size: Size(constraints.maxWidth, layout.height),
              painter: _BeatPainter(
                layout: layout,
                position: position,
                colors: c,
                reduceMotion: reduceMotion,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Where each beat's dot goes: one row when they fit, more when they don't.
@immutable
class _BeatLayout {
  _BeatLayout({required this.beats, required this.width})
    : slot = (width / beats).clamp(_minSlot, _maxSlot),
      perRow = math.max(1, math.min(beats, width ~/ _minSlot));

  static const double _minSlot = 24;
  static const double _maxSlot = 46;

  final int beats;
  final double width;

  /// Side of the square each dot sits in.
  final double slot;
  final int perRow;

  int get rows => (beats / perRow).ceil();

  double get height => rows * slot;

  /// Centre of the dot for beat [index] (0 is the first beat of the bar).
  Offset center(int index) {
    final row = index ~/ perRow;
    final inRow = row == rows - 1 ? beats - row * perRow : perRow;
    final left = (width - inRow * slot) / 2;
    return Offset(left + (index % perRow + 0.5) * slot, (row + 0.5) * slot);
  }

  @override
  bool operator ==(Object other) =>
      other is _BeatLayout && other.beats == beats && other.width == width;

  @override
  int get hashCode => Object.hash(beats, width);
}

class _BeatPainter extends CustomPainter {
  _BeatPainter({
    required this.layout,
    required this.position,
    required this.colors,
    required this.reduceMotion,
  }) : super(repaint: position);

  final _BeatLayout layout;
  final ValueListenable<double?> position;
  final MelodiaColors colors;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final at = position.value;
    // Nothing is lit while stopped or in the instant before the first click.
    final playing = at != null && at >= 0;
    final current = playing ? at.floor() % layout.beats : -1;
    final phase = playing ? at - at.floorToDouble() : 0.0;
    final slot = layout.slot;

    final idle = Paint()..color = colors.textMuted.withValues(alpha: 0.42);
    final lit = Paint()..color = colors.accent;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (var i = 0; i < layout.beats; i++) {
      final center = layout.center(i);
      final first = i == 0;
      final on = i == current;
      // Beat 1 is told apart by its size and its ring, not by colour.
      var radius = slot * (first ? 0.25 : 0.17);
      if (on) {
        // The lit dot is larger. With motion allowed it also swells on the
        // click and settles through the beat.
        final ease = 1 - phase;
        radius *= reduceMotion ? 1.3 : 1.15 + 0.35 * ease * ease * ease;
      }
      if (first) {
        ring.color = on ? colors.accent : colors.textSecondary;
        canvas.drawCircle(center, slot * 0.5 - 2, ring);
      }
      canvas.drawCircle(center, radius, on ? lit : idle);
    }
  }

  @override
  bool shouldRepaint(_BeatPainter old) =>
      old.layout != layout || old.colors != colors || old.reduceMotion != reduceMotion;
}
