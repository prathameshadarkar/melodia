import '../../core/models/composition.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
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

/// "C sharp" for a pitch class, for screen readers.
String pitchClassSpoken(int pitchClass) {
  final name = pitchClassName(pitchClass);
  return name.length == 2 ? '${name[0]} sharp' : name;
}

/// "C major", "A natural minor", "D dorian".
String keyName(int root, ScaleType scale) => '${pitchClassName(root)} ${scale.name.toLowerCase()}';

/// "C sharp natural minor", for screen readers.
String keySpoken(int root, ScaleType scale) =>
    '${pitchClassSpoken(root)} ${scale.name.toLowerCase()}';

/// "C sharp minor 7th", for screen readers.
String chordSpoken(Chord chord) =>
    '${pitchClassSpoken(chord.root)} ${chord.type.name.toLowerCase()}';
