/// Pitches are MIDI note numbers throughout the app (60 = middle C, C4).
library;

import 'dart:math' as math;

/// Lowest and highest pitch the bundled samples cover (C2..C7).
const int kLowestPitch = 36;
const int kHighestPitch = 96;

const List<String> kNoteNames = [
  'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B', //
];

const List<bool> _black = [
  false, true, false, true, false, false, true, false, true, false, true, false, //
];

bool isBlackKey(int pitch) => _black[pitch % 12];

int octaveOf(int pitch) => pitch ~/ 12 - 1;

/// "C#4"
String pitchName(int pitch) => '${kNoteNames[pitch % 12]}${octaveOf(pitch)}';

/// The black keys by their flat names, for keys written with flats. Plain
/// letters: the text fonts have no flat sign.
const List<String> kFlatNoteNames = [
  'C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B', //
];

/// "C#" (no octave), or "Db" with [flats].
String pitchClassName(int pitchClass, {bool flats = false}) =>
    (flats ? kFlatNoteNames : kNoteNames)[pitchClass % 12];

/// "C sharp 4", for screen readers.
String pitchSpoken(int pitch) {
  final name = kNoteNames[pitch % 12];
  final spoken = name.length == 2 ? '${name[0]} sharp' : name;
  return '$spoken ${octaveOf(pitch)}';
}

/// File stem of the sample for [pitch]: "Cs4". Sharps are spelled with an
/// "s" because "#" is a URI fragment and breaks asset lookups.
String sampleStem(int pitch) => '${kNoteNames[pitch % 12].replaceAll('#', 's')}${octaveOf(pitch)}';

int clampPitch(int pitch) => pitch.clamp(kLowestPitch, kHighestPitch);

/// Moves [pitch] by whole octaves into the range the samples cover, so a
/// note from outside (a MIDI file, a shared link) keeps its note name and
/// stays audible and editable.
int foldPitch(int pitch) {
  while (pitch > kHighestPitch) {
    pitch -= 12;
  }
  while (pitch < kLowestPitch) {
    pitch += 12;
  }
  return pitch;
}

/// Converts the old app's note spelling ("C#" + octave 4) to a MIDI number.
/// Accepts flats and lower case too. Returns null for anything unreadable.
int? pitchFromLegacy(Object? note, Object? octave) {
  if (note is! String || octave is! num) return null;
  final text = note.trim();
  if (text.isEmpty) return null;
  const base = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
  final letter = base[text[0].toUpperCase()];
  if (letter == null) return null;
  var semitone = letter;
  for (final c in text.substring(1).split('')) {
    if (c == '#' || c == 's' || c == '♯') {
      semitone++;
    } else if (c == 'b' || c == '♭') {
      semitone--;
    } else {
      return null;
    }
  }
  final pitch = (octave.toInt() + 1) * 12 + semitone;
  return pitch < 0 || pitch > 127 ? null : pitch;
}

/// Frequency in Hz, equal temperament, A4 = 440.
double pitchFrequency(int pitch) => 440.0 * math.pow(2.0, (pitch - 69) / 12.0).toDouble();
