import '../../core/models/composition.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/music/score.dart';
import '../../core/music/theory.dart';

/// The beat at which something appended to [composition] starts: the end of
/// its last note, rounded up to a whole beat. An empty composition starts
/// at 0.
double appendStart(Composition composition) {
  // Stored times are rounded to four decimals, so a note meant to end on the
  // beat can end a hair after it; don't let that push the chord a beat later.
  final start = (composition.lengthBeats - 1e-3).ceilToDouble();
  // Also turns the -0.0 that rounding an empty composition gives into 0.0.
  return start <= 0 ? 0.0 : start;
}

/// The notes that add [chord] to the end of [composition], lasting one bar.
List<Note> chordNotesFor(Composition composition, Chord chord) {
  final bar = composition.barBeats;
  return chord.notes(start: appendStart(composition), duration: bar > 0 ? bar : 4);
}

/// Whether a key is written with flats: E flat major is, so its notes are
/// named Eb, Ab and Bb rather than D#, G# and A#.
bool keyUsesFlats(int root, ScaleType scale) => keySignatureFifths(root % 12, scale.id) < 0;

/// "C sharp" for a pitch class, for screen readers; "D flat" with [flats].
String pitchClassSpoken(int pitchClass, {bool flats = false}) {
  final name = pitchClassName(pitchClass, flats: flats);
  if (name.length == 1) return name;
  return '${name[0]} ${name[1] == '#' ? 'sharp' : 'flat'}';
}

/// "C major", "A natural minor", "Eb major": the root is spelled the way
/// the key is written.
String keyName(int root, ScaleType scale) =>
    '${pitchClassName(root, flats: keyUsesFlats(root, scale))} ${scale.name.toLowerCase()}';

/// "C sharp natural minor", "E flat major", for screen readers.
String keySpoken(int root, ScaleType scale) =>
    '${pitchClassSpoken(root, flats: keyUsesFlats(root, scale))} ${scale.name.toLowerCase()}';

/// "C sharp minor 7th", for screen readers; "D flat minor 7th" with [flats].
String chordSpoken(Chord chord, {bool flats = false}) =>
    '${pitchClassSpoken(chord.root, flats: flats)} ${chord.type.name.toLowerCase()}';
