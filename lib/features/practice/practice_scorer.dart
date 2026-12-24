import '../../core/music/note.dart';
import '../../core/music/pitch.dart';

enum Judgement {
  perfect('Perfect'),
  good('Good'),
  miss('Missed'),
  extra('Extra note');

  const Judgement(this.label);

  final String label;
}

/// Scores a play-along: every expected note is hit (perfect or good) or
/// missed, and presses that match nothing count as extra notes.
class PracticeScorer {
  PracticeScorer(Iterable<Note> notes, {required double bpm, int perfectMs = 90, int goodMs = 220})
    : targets = sortedNotes(notes),
      _perfect = perfectMs / 1000 * bpm / 60,
      _good = goodMs / 1000 * bpm / 60 {
    _results = List<Judgement?>.filled(targets.length, null);
  }

  /// The notes to play, in time order.
  final List<Note> targets;
  late final List<Judgement?> _results;

  /// Timing windows in beats, either side of a note's start.
  final double _perfect, _good;

  int _extra = 0;
  int _presses = 0;
  int _firstPending = 0;

  /// The result for target [index], or null while it is still to come.
  Judgement? resultAt(int index) => _results[index];

  int get total => targets.length;

  int get perfect => _results.where((r) => r == Judgement.perfect).length;

  int get good => _results.where((r) => r == Judgement.good).length;

  int get missed => _results.where((r) => r == Judgement.miss).length;

  int get extra => _extra;

  /// Every key press, right or wrong.
  int get presses => _presses;

  bool get isComplete => _firstPending >= targets.length;

  /// Hits divided by everything that was asked for or played by mistake,
  /// so mashing every key doesn't score well.
  double get accuracy {
    final denominator = total + _extra;
    return denominator == 0 ? 0 : (perfect + good) / denominator;
  }

  /// A key went down at [beat]. Matches the nearest pending note of that
  /// pitch within the timing window.
  ///
  /// Returns null, and counts nothing, for a press during the count-in (a
  /// negative beat) that isn't an early hit on the first note: the player is
  /// finding their place on the keyboard, not making a mistake.
  Judgement? press(int pitch, double beat) {
    var best = -1;
    var bestDistance = double.infinity;
    for (var i = _firstPending; i < targets.length; i++) {
      final t = targets[i];
      if (t.start - beat > _good) break;
      if (_results[i] != null || t.pitch != pitch) continue;
      final distance = (t.start - beat).abs();
      if (distance <= _good && distance < bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    if (best < 0) {
      if (beat < 0) return null;
      _presses++;
      _extra++;
      return Judgement.extra;
    }
    _presses++;
    final result = bestDistance <= _perfect ? Judgement.perfect : Judgement.good;
    _results[best] = result;
    _skipJudged();
    return result;
  }

  /// Marks notes whose window has passed as missed. Returns how many.
  int advance(double beat) {
    var missed = 0;
    for (var i = _firstPending; i < targets.length; i++) {
      final t = targets[i];
      if (t.start + _good >= beat) break;
      if (_results[i] == null) {
        _results[i] = Judgement.miss;
        missed++;
      }
    }
    _skipJudged();
    return missed;
  }

  void _skipJudged() {
    while (_firstPending < targets.length && _results[_firstPending] != null) {
      _firstPending++;
    }
  }
}

/// The keys shown in practice mode.
class PracticeRange {
  const PracticeRange(this.low, this.high);

  /// First and last key, both white.
  final int low, high;

  bool contains(int pitch) => pitch >= low && pitch <= high;
}

/// Chooses which [whiteKeys] white keys to show for [notes].
///
/// If the whole piece fits, it is centred. If not (a two-hand piece on a
/// narrow phone), the window that covers the most notes wins, with ties
/// going to the higher one, where the tune usually is. Notes outside it are
/// played by the app.
PracticeRange choosePracticeRange(Iterable<Note> notes, int whiteKeys) {
  final keys = whiteKeys.clamp(5, 36);
  final whites = [
    for (var p = kLowestPitch; p <= kHighestPitch; p++)
      if (!isBlackKey(p)) p,
  ];
  if (notes.isEmpty) {
    final start = whites.indexOf(60);
    return PracticeRange(whites[start], whites[(start + keys - 1).clamp(0, whites.length - 1)]);
  }
  var best = 0;
  var bestCount = -1;
  double bestOffset = double.infinity;
  var low = 127, high = 0;
  for (final n in notes) {
    if (n.pitch < low) low = n.pitch;
    if (n.pitch > high) high = n.pitch;
  }
  final centre = (low + high) / 2;
  final last = (whites.length - keys).clamp(0, whites.length);
  for (var i = 0; i <= last; i++) {
    final lo = whites[i];
    final hi = whites[(i + keys - 1).clamp(0, whites.length - 1)];
    var count = 0;
    for (final n in notes) {
      if (n.pitch >= lo && n.pitch <= hi) count++;
    }
    final offset = ((lo + hi) / 2 - centre).abs();
    final everything = low >= lo && high <= hi;
    // Prefer more notes; then, if everything fits, the most centred window;
    // otherwise the higher window.
    final better =
        count > bestCount || (count == bestCount && (everything ? offset < bestOffset : true));
    if (better) {
      best = i;
      bestCount = count;
      bestOffset = offset;
    }
  }
  return PracticeRange(whites[best], whites[(best + keys - 1).clamp(0, whites.length - 1)]);
}
