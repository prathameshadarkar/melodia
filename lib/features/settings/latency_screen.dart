import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/transport.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'latency_logic.dart';

/// Reads the microseconds since a clock was started.
typedef ElapsedMicros = int Function();

/// Starts the clock that timestamps taps during calibration: a [Stopwatch],
/// started at the moment the clicks are scheduled. Tests supply their own.
final latencyClockProvider = Provider<ElapsedMicros Function()>((ref) {
  return () {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsedMicroseconds;
  };
});

/// Latency calibration: plays a count-in and eight clicks, measures how late
/// the user's taps land, and saves the result. The value can also be set by
/// hand.
class LatencyScreen extends ConsumerStatefulWidget {
  const LatencyScreen({super.key});

  @override
  ConsumerState<LatencyScreen> createState() => _LatencyScreenState();
}

enum _Phase { idle, countIn, tapping, result }

class _LatencyScreenState extends ConsumerState<LatencyScreen> {
  // Kept in fields because `ref` can't be used in dispose.
  late final AudioEngine _engine;
  late final Transport _transport;

  final GlobalKey _padKey = GlobalKey();
  final List<Timer> _timers = [];
  final List<int> _taps = [];
  List<int> _clicks = const [];
  ElapsedMicros? _elapsed;

  _Phase _phase = _Phase.idle;
  bool _starting = false;

  /// Count-in click sounding now, 1..4; 0 before the first.
  int _beat = 0;

  /// Taps made since the count-in ended.
  int _tapCount = 0;
  bool _pressed = false;

  /// The measurement, when [_phase] is result; null if too few taps matched.
  int? _measured;

  bool get _running => _phase == _Phase.countIn || _phase == _Phase.tapping;

  @override
  void initState() {
    super.initState();
    _engine = ref.read(audioEngineProvider);
    _transport = ref.read(transportProvider);
  }

  @override
  void dispose() {
    _cancelTimers();
    // Clicks are scheduled ahead on the audio clock: silence the rest.
    if (_running) _engine.stopAll();
    super.dispose();
  }

  void _cancelTimers() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  Future<void> _start() async {
    if (_starting || _running) return;
    _starting = true;
    _transport.stop();
    try {
      if (!_engine.isReady) await _engine.init();
    } catch (_) {
      // Reported just below, through isReady.
    }
    _starting = false;
    if (!mounted) return;
    if (!_engine.isReady) {
      showSnack(context, 'Sound is not available right now, so latency cannot be measured.');
      return;
    }

    final times = calibrationClickTimes();
    // The audio clock and the tap clock start together, so a click time and
    // a tap time can be compared directly.
    final start = _engine.now;
    _elapsed = ref.read(latencyClockProvider)();
    for (final (i, micros) in times.indexed) {
      _engine.click(
        accent: i >= kCalibrationCountIn,
        at: start + Duration(microseconds: micros),
      );
    }
    _clicks = times.sublist(kCalibrationCountIn);
    _taps.clear();
    setState(() {
      _phase = _Phase.countIn;
      _beat = 0;
      _tapCount = 0;
      _measured = null;
    });

    for (var i = 0; i < kCalibrationCountIn; i++) {
      _timers.add(Timer(Duration(microseconds: times[i]), () => setState(() => _beat = i + 1)));
    }
    // Hand over to tapping midway between the last count-in click and the
    // first measured one.
    final handOver = (times[kCalibrationCountIn - 1] + times[kCalibrationCountIn]) ~/ 2;
    _timers.add(
      Timer(Duration(microseconds: handOver), () => setState(() => _phase = _Phase.tapping)),
    );
    _timers.add(Timer(Duration(microseconds: times.last + 600000), _finish));

    // Bring the pad into view; it stays put while the run lasts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pad = _padKey.currentContext;
      if (pad == null || !mounted) return;
      Scrollable.ensureVisible(
        pad,
        alignment: 0.5,
        duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      );
    });
  }

  void _stop() {
    _cancelTimers();
    _engine.stopAll();
    setState(() {
      _phase = _Phase.idle;
      _pressed = false;
    });
  }

  void _finish() {
    _cancelTimers();
    setState(() {
      _measured = estimateLatencyMs(_clicks, _taps);
      _phase = _Phase.result;
      _pressed = false;
    });
  }

  void _tap() {
    final elapsed = _elapsed;
    if (!_running || elapsed == null) return;
    _taps.add(elapsed());
    if (_phase == _Phase.tapping) setState(() => _tapCount++);
  }

  void _save(int ms) {
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(latencyMs: ms));
  }

  void _saveMeasured() {
    final ms = _measured;
    if (ms == null) return;
    _save(ms);
    setState(() => _phase = _Phase.idle);
    showSnack(context, 'Latency saved: $ms ms.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final latency = ref.watch(settingsProvider.select((s) => s.latencyMs));
    final short = MediaQuery.sizeOf(context).height < 480;
    final measured = _measured;
    final instructionHeight =
        MediaQuery.textScalerOf(context).scale(context.text.titleMedium!.fontSize!) * 1.3 * 2;

    return Scaffold(
      appBar: AppBar(title: const Text('Latency')),
      body: SafeArea(
        child: ContentWidth(
          maxWidth: 560,
          child: ListView(
            // Held still during a run, so a tap can't turn into a scroll.
            physics: _running ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                'Phones play sound and register touches slightly late. Measuring '
                'that delay lets Melodia line up your recordings and practice '
                'scores with what you heard.',
                style: context.text.bodyLarge!.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: 20),
              MCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Two lines are kept free for the instruction, so the pad
                    // doesn't move when the wording changes mid-run.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: _phase == _Phase.result ? 0 : instructionHeight,
                      ),
                      child: Semantics(
                        container: true,
                        liveRegion: true,
                        child: Text(_instruction, style: context.text.titleMedium),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_phase == _Phase.result) ...[
                      _Result(ms: measured),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          if (measured != null) ...[
                            FilledButton(onPressed: _saveMeasured, child: const Text('Save')),
                            OutlinedButton(onPressed: _start, child: const Text('Try again')),
                          ] else
                            FilledButton(onPressed: _start, child: const Text('Try again')),
                        ],
                      ),
                    ] else ...[
                      Wrap(
                        spacing: 16,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (_running)
                            OutlinedButton(onPressed: _stop, child: const Text('Stop'))
                          else
                            FilledButton(onPressed: _start, child: const Text('Start')),
                          _BeatDots(
                            countInBeat: _phase == _Phase.countIn ? _beat : null,
                            countInDone: _phase == _Phase.tapping,
                            taps: _phase == _Phase.tapping ? _tapCount : 0,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _TapPad(
                        key: _padKey,
                        enabled: _running,
                        pressed: _pressed,
                        height: short ? 104 : 148,
                        onDown: () {
                          _tap();
                          if (_running) setState(() => _pressed = true);
                        },
                        onUp: () {
                          if (_pressed) setState(() => _pressed = false);
                        },
                        onSemanticTap: _tap,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionLabel('Set it by hand'),
              MCard(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Read out as one control: "Latency, 85 milliseconds, slider".
                    MergeSemantics(
                      child: Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Expanded(child: Text('Latency', style: context.text.titleSmall)),
                              ExcludeSemantics(child: Text('$latency', style: context.numeral(20))),
                              const SizedBox(width: 4),
                              ExcludeSemantics(child: Text('ms', style: context.text.labelMedium)),
                            ],
                          ),
                          Slider(
                            value: latency.clamp(0, kLatencyMaxMs).toDouble(),
                            max: kLatencyMaxMs.toDouble(),
                            divisions: kLatencyMaxMs ~/ 5,
                            semanticFormatterCallback: (v) => '${v.round()} milliseconds',
                            onChanged: _running ? null : (v) => _save(v.round()),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: latency == 0 || _running ? null : () => _save(0),
                      child: const Text('Reset to 0'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _instruction => switch (_phase) {
    _Phase.idle => 'Four clicks to get ready, then tap on the next eight.',
    _Phase.countIn => 'Listen: four clicks to get ready.',
    _Phase.tapping => 'Tap the pad on every click.',
    _Phase.result => _measured == null ? 'That did not work' : 'Your result',
  };
}

/// Four count-in dots and eight tap dots. The count-in dot for the click
/// that is sounding is coral and larger; tap dots fill as taps arrive. The
/// measured clicks are deliberately not shown as they play: the point is to
/// tap to the sound, and a light would arrive before it.
class _BeatDots extends StatelessWidget {
  const _BeatDots({required this.countInBeat, required this.countInDone, required this.taps});

  /// The count-in click sounding now (1..4), 0 before the first, or null
  /// when the count-in isn't running.
  final int? countInBeat;
  final bool countInDone;
  final int taps;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final beat = countInBeat;
    final String label;
    if (beat != null) {
      label = beat == 0 ? 'Get ready' : 'Count-in $beat of $kCalibrationCountIn';
    } else if (countInDone) {
      label = '${taps.clamp(0, kCalibrationMeasured)} of $kCalibrationMeasured taps';
    } else {
      label = '$kCalibrationCountIn clicks to listen to, then $kCalibrationMeasured to tap';
    }

    Widget dot({required bool filled, required bool live, double size = 10}) {
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        child: Container(
          width: live ? size + 6 : size,
          height: live ? size + 6 : size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: live
                ? c.accent
                : filled
                ? c.textSecondary
                : null,
            border: filled || live ? null : Border.all(color: c.textMuted, width: 1.5),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        children: [
          for (var i = 1; i <= kCalibrationCountIn; i++)
            dot(size: 7, live: beat == i, filled: countInDone || (beat != null && i < beat)),
          const SizedBox(width: 14),
          for (var i = 1; i <= kCalibrationMeasured; i++)
            dot(live: countInDone && i == taps, filled: countInDone && i < taps),
          const SizedBox(width: 12),
          Text(
            countInDone ? '${taps.clamp(0, kCalibrationMeasured)} of $kCalibrationMeasured' : '',
            style: context.numeral(13, weight: FontWeight.w500, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// The big pad tapped in time with the clicks. Taps are timestamped on
/// touch-down, not on release.
class _TapPad extends StatelessWidget {
  const _TapPad({
    super.key,
    required this.enabled,
    required this.pressed,
    required this.height,
    required this.onDown,
    required this.onUp,
    required this.onSemanticTap,
  });

  final bool enabled;
  final bool pressed;
  final double height;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final VoidCallback onSemanticTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final foreground = enabled ? c.text : c.textMuted;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: 'Tap pad',
      hint: enabled ? 'Tap in time with each click' : 'Press Start first',
      onTap: enabled ? onSemanticTap : null,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: enabled ? (_) => onDown() : null,
        onPointerUp: (_) => onUp(),
        onPointerCancel: (_) => onUp(),
        child: AnimatedContainer(
          duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 60),
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pressed ? Color.alphaBlend(c.accent.withValues(alpha: 0.28), c.inset) : c.inset,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: pressed
                  ? c.accent
                  : enabled
                  ? c.textSecondary
                  : c.outline,
              width: pressed || enabled ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.touch_app_rounded, color: foreground, size: 30),
              const SizedBox(height: 6),
              Text(
                enabled ? 'Tap here' : 'Press Start, then tap here',
                style: context.text.titleSmall!.copyWith(color: foreground),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The outcome of a run, in a figure and in words.
class _Result extends StatelessWidget {
  const _Result({required this.ms});

  /// Null when too few taps matched the clicks.
  final int? ms;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ms = this.ms;
    if (ms == null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(Icons.info_outline_rounded, color: c.textSecondary)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Not enough taps matched the clicks. Tap once on each of the eight '
              'higher clicks, then try again.',
              style: context.text.bodyMedium,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          label: '$ms milliseconds',
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$ms', style: context.numeral(44, weight: FontWeight.w700)),
              const SizedBox(width: 6),
              Text('ms', style: context.text.titleMedium),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          ms == 0
              ? 'Your taps were on the clicks or just ahead of them, so no '
                    'correction is needed.'
              : 'Your taps landed about $ms ms after the clicks. Save this and '
                    'Melodia takes it off recordings and practice scores.',
          style: context.text.bodyMedium,
        ),
      ],
    );
  }
}
