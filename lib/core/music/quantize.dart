import 'note.dart';

/// Grid sizes offered in the UI, in beats.
enum QuantizeGrid {
  off(0, 'Off'),
  whole(4, '1 bar'),
  half(2, '1/2'),
  quarter(1, '1/4'),
  eighth(0.5, '1/8'),
  eighthTriplet(1 / 3, '1/8T'),
  sixteenth(0.25, '1/16'),
  thirtySecond(0.125, '1/32');

  const QuantizeGrid(this.beats, this.label);

  /// Grid step in beats; 0 means "don't quantize".
  final double beats;
  final String label;

  static QuantizeGrid byName(String? name) => values.firstWhere(
    (g) => g.name == name,
    orElse: () => QuantizeGrid.off,
  );
}

/// Snaps [value] to the nearest multiple of [grid].
///
/// [strength] 1 moves it all the way, 0.5 halfway, 0 not at all.
double quantizeValue(double value, double grid, {double strength = 1}) {
  if (grid <= 0 || strength <= 0) return value;
  final snapped = (value / grid).round() * grid;
  final result = value + (snapped - value) * strength.clamp(0, 1);
  // Kill float noise such as 0.9999999999 so equal starts compare equal.
  return (result * 1e6).roundToDouble() / 1e6;
}

/// Quantizes note starts to [grid].
///
/// With [lengths] true, durations snap to the grid as well and never drop
/// below one grid step; otherwise each note keeps its length. Starts never go
/// below zero. Notes that land on the same pitch and start are merged into
/// the longest one. The result is sorted.
List<Note> quantizeNotes(
  Iterable<Note> notes,
  double grid, {
  bool lengths = false,
  double strength = 1,
}) {
  if (grid <= 0 || strength <= 0) return sortedNotes(notes);
  final byKey = <(int, double), Note>{};
  for (final n in notes) {
    var start = quantizeValue(n.start, grid, strength: strength);
    if (start < 0) start = 0;
    var duration = n.duration;
    if (lengths) {
      duration = quantizeValue(n.duration, grid, strength: strength);
      if (duration < grid) duration = grid;
    }
    final moved = n.copyWith(start: start, duration: duration);
    final key = (moved.pitch, moved.start);
    final existing = byKey[key];
    if (existing == null || moved.duration > existing.duration) {
      byKey[key] = moved;
    }
  }
  return sortedNotes(byKey.values);
}

/// Moves notes by [semitones], dropping nothing: notes that would leave the
/// playable range [low]..[high] are shifted by octaves back into it.
List<Note> transposeNotes(
  Iterable<Note> notes,
  int semitones, {
  required int low,
  required int high,
}) {
  return [
    for (final n in notes) n.copyWith(pitch: _fold(n.pitch + semitones, low, high)),
  ];
}

int _fold(int pitch, int low, int high) {
  while (pitch > high) {
    pitch -= 12;
  }
  while (pitch < low) {
    pitch += 12;
  }
  return pitch;
}
