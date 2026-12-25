import 'note.dart';
import 'pitch.dart';

/// A scale as semitone offsets from its root.
class ScaleType {
  const ScaleType(this.id, this.name, this.intervals);

  final String id;
  final String name;
  final List<int> intervals;

  static const major = ScaleType('major', 'Major', [0, 2, 4, 5, 7, 9, 11]);
  static const minor = ScaleType('minor', 'Natural minor', [0, 2, 3, 5, 7, 8, 10]);
  static const harmonicMinor = ScaleType('harmonicMinor', 'Harmonic minor', [0, 2, 3, 5, 7, 8, 11]);
  static const melodicMinor = ScaleType('melodicMinor', 'Melodic minor', [0, 2, 3, 5, 7, 9, 11]);
  static const dorian = ScaleType('dorian', 'Dorian', [0, 2, 3, 5, 7, 9, 10]);
  static const phrygian = ScaleType('phrygian', 'Phrygian', [0, 1, 3, 5, 7, 8, 10]);
  static const lydian = ScaleType('lydian', 'Lydian', [0, 2, 4, 6, 7, 9, 11]);
  static const mixolydian = ScaleType('mixolydian', 'Mixolydian', [0, 2, 4, 5, 7, 9, 10]);
  static const majorPentatonic = ScaleType('majorPentatonic', 'Major pentatonic', [0, 2, 4, 7, 9]);
  static const minorPentatonic = ScaleType('minorPentatonic', 'Minor pentatonic', [0, 3, 5, 7, 10]);
  static const blues = ScaleType('blues', 'Blues', [0, 3, 5, 6, 7, 10]);
  static const wholeTone = ScaleType('wholeTone', 'Whole tone', [0, 2, 4, 6, 8, 10]);

  static const all = [
    major, minor, harmonicMinor, melodicMinor, dorian, phrygian, lydian, //
    mixolydian, majorPentatonic, minorPentatonic, blues, wholeTone,
  ];

  static ScaleType byId(String? id) => all.firstWhere((s) => s.id == id, orElse: () => major);

  /// Pitch classes (0..11) of this scale on [root].
  Set<int> pitchClasses(int root) => {for (final i in intervals) (root + i) % 12};

  bool contains(int root, int pitch) => pitchClasses(root).contains(pitch % 12);

  /// Seven-note scales have a chord on every degree.
  bool get hasDiatonicChords => intervals.length == 7;
}

/// A chord quality as semitone offsets from its root.
class ChordType {
  const ChordType(this.id, this.name, this.symbol, this.intervals);

  final String id;
  final String name;

  /// Suffix after the root letter: "" for major, "m" for minor, …
  final String symbol;
  final List<int> intervals;

  static const major = ChordType('maj', 'Major', '', [0, 4, 7]);
  static const minor = ChordType('min', 'Minor', 'm', [0, 3, 7]);
  static const diminished = ChordType('dim', 'Diminished', 'dim', [0, 3, 6]);
  static const augmented = ChordType('aug', 'Augmented', 'aug', [0, 4, 8]);
  static const sus2 = ChordType('sus2', 'Suspended 2nd', 'sus2', [0, 2, 7]);
  static const sus4 = ChordType('sus4', 'Suspended 4th', 'sus4', [0, 5, 7]);
  static const major7 = ChordType('maj7', 'Major 7th', 'maj7', [0, 4, 7, 11]);
  static const dominant7 = ChordType('7', 'Dominant 7th', '7', [0, 4, 7, 10]);
  static const minor7 = ChordType('m7', 'Minor 7th', 'm7', [0, 3, 7, 10]);
  static const halfDiminished = ChordType('m7b5', 'Half-diminished', 'm7♭5', [0, 3, 6, 10]);

  static const all = [
    major, minor, diminished, augmented, sus2, sus4, //
    major7, dominant7, minor7, halfDiminished,
  ];

  static const _triads = [major, minor, diminished, augmented];
  static const _sevenths = [major7, dominant7, minor7, halfDiminished];
}

/// A concrete chord: a root pitch class and a quality.
class Chord {
  const Chord(this.root, this.type, {this.degree});

  /// Pitch class 0..11.
  final int root;
  final ChordType type;

  /// Scale degree 0..6 when the chord came from a scale.
  final int? degree;

  /// "C", "Dm", "Bdim", "G7".
  String get symbol => symbolIn();

  /// The symbol with the root spelled for a flat key when [flats] is set:
  /// "Eb" rather than "D#".
  String symbolIn({bool flats = false}) => '${pitchClassName(root, flats: flats)}${type.symbol}';

  /// "I", "ii", "vii°": upper case for major and augmented chords.
  String? get roman {
    final d = degree;
    if (d == null) return null;
    const numerals = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII'];
    final upper = type.intervals[1] == 4;
    final base = upper ? numerals[d] : numerals[d].toLowerCase();
    if (type.id == 'dim') return '$base°';
    if (type.id == 'aug') return '$base+';
    if (type.id == 'm7b5') return '$baseø7';
    if (type.intervals.length == 4) return '${base}7';
    return base;
  }

  /// Pitches of the chord in root position, with the root placed in
  /// [octave] (scientific pitch, so 4 puts a C chord on middle C).
  List<int> pitches({int octave = 4}) {
    final base = (octave + 1) * 12 + root;
    return [for (final i in type.intervals) base + i];
  }

  /// Notes for inserting the chord into a composition.
  List<Note> notes({
    required double start,
    required double duration,
    int octave = 4,
    int velocity = 90,
  }) {
    var pitches = this.pitches(octave: octave);
    // Keep the whole chord inside the sampled range.
    while (pitches.last > kHighestPitch) {
      pitches = [for (final p in pitches) p - 12];
    }
    return [
      for (final p in pitches) Note(pitch: p, start: start, duration: duration, velocity: velocity),
    ];
  }
}

/// The chord on each degree of a seven-note [scale], built by stacking
/// thirds. Empty for scales with fewer or more notes.
List<Chord> diatonicChords(int root, ScaleType scale, {bool sevenths = false}) {
  if (!scale.hasDiatonicChords) return const [];
  final iv = scale.intervals;
  final chords = <Chord>[];
  for (var d = 0; d < 7; d++) {
    int step(int n) {
      final i = d + n;
      return iv[i % 7] + 12 * (i ~/ 7) - iv[d];
    }

    final shape = sevenths ? [0, step(2), step(4), step(6)] : [0, step(2), step(4)];
    final candidates = sevenths ? ChordType._sevenths : ChordType._triads;
    final type = candidates.where((t) => _same(t.intervals, shape)).firstOrNull;
    if (type == null) {
      // Exotic stacks (e.g. the minor-major 7th in harmonic minor) fall
      // back to the triad on that degree.
      final triad = [0, step(2), step(4)];
      final t = ChordType._triads.where((t) => _same(t.intervals, triad)).firstOrNull;
      if (t != null) chords.add(Chord((root + iv[d]) % 12, t, degree: d));
      continue;
    }
    chords.add(Chord((root + iv[d]) % 12, type, degree: d));
  }
  return chords;
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Interval names for ear training, indexed by semitones (0..12).
const List<String> kIntervalNames = [
  'Unison',
  'Minor 2nd',
  'Major 2nd',
  'Minor 3rd',
  'Major 3rd',
  'Perfect 4th',
  'Tritone',
  'Perfect 5th',
  'Minor 6th',
  'Major 6th',
  'Minor 7th',
  'Major 7th',
  'Octave',
];

const List<String> kIntervalShort = [
  'P1', 'm2', 'M2', 'm3', 'M3', 'P4', 'TT', 'P5', 'm6', 'M6', 'm7', 'M7', 'P8', //
];
