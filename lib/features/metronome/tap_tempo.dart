import 'time_signature.dart';

/// Works out a tempo from taps: the average of the most recent gaps between
/// them. Pausing for longer than [timeout] starts a new count.
class TapTempo {
  TapTempo({
    Duration Function()? clock,
    this.maxIntervals = 6,
    this.timeout = const Duration(seconds: 2),
  }) : assert(maxIntervals > 0) {
    if (clock == null) {
      final stopwatch = Stopwatch()..start();
      _clock = () => stopwatch.elapsed;
    } else {
      _clock = clock;
    }
  }

  /// How many of the latest gaps between taps are averaged.
  final int maxIntervals;

  /// A gap longer than this forgets the earlier taps.
  final Duration timeout;

  late final Duration Function() _clock;
  final List<Duration> _taps = [];

  /// The current time on this counter's clock, for [tapAt].
  Duration get now => _clock();

  /// Taps counted since the last pause.
  int get tapCount => _taps.length;

  /// Tempo from the taps so far, kept inside the metronome's range, or null
  /// until there are two taps to measure between.
  int? get bpm {
    if (_taps.length < 2) return null;
    final span = _taps.last - _taps.first;
    final average = span.inMicroseconds / (_taps.length - 1);
    if (average <= 0) return kMaxBpm;
    return (60e6 / average).round().clamp(kMinBpm, kMaxBpm);
  }

  /// Registers a tap now and returns [bpm].
  int? tap() => tapAt(_clock());

  /// Registers a tap that happened at [time] (a reading of [now] taken when
  /// the finger landed) and returns [bpm].
  int? tapAt(Duration time) {
    if (_taps.isNotEmpty && time - _taps.last > timeout) _taps.clear();
    _taps.add(time);
    if (_taps.length > maxIntervals + 1) _taps.removeAt(0);
    return bpm;
  }
}
