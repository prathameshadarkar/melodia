/// Slowest and fastest tempo the metronome offers, in quarter notes a minute.
const int kMinBpm = 30;
const int kMaxBpm = 300;

/// One-tap tempos shown under the slider: one for each tempo marking, from
/// Largo to Presto.
const List<int> kTempoPresets = [46, 54, 66, 84, 104, 120, 144, 176, 208];

/// A time signature, and how the metronome counts it.
class TimeSignature {
  const TimeSignature(this.beats, this.unit) : assert(beats > 0), assert(unit > 0);

  /// Beats in a bar: the top number.
  final int beats;

  /// Note value that gets one beat: the bottom number (4 is a quarter note).
  final int unit;

  static const common = TimeSignature(4, 4);

  /// The signatures the metronome offers.
  static const presets = [
    TimeSignature(2, 4),
    TimeSignature(3, 4),
    common,
    TimeSignature(5, 4),
    TimeSignature(6, 8),
    TimeSignature(7, 8),
    TimeSignature(9, 8),
    TimeSignature(12, 8),
  ];

  /// "6/8"
  String get label => '$beats/$unit';

  /// "6 8 time", for screen readers.
  String get spoken => '$beats $unit time';

  /// Clicks a minute for a tempo of [bpm] quarter notes a minute. The click
  /// follows the bottom number, so in 6/8 every eighth note clicks and the
  /// click runs twice as fast as the quarter-note tempo.
  double clickBpm(int bpm) => bpm * unit / 4;

  @override
  bool operator ==(Object other) =>
      other is TimeSignature && other.beats == beats && other.unit == unit;

  @override
  int get hashCode => Object.hash(beats, unit);

  @override
  String toString() => label;
}
