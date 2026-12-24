import 'score.dart';

// A score in words, for screen readers: the same bars, notes and rests,
// read out rather than drawn.

const List<String> _letters = ['C', 'D', 'E', 'F', 'G', 'A', 'B'];
const List<int> _letterPitch = [0, 2, 4, 5, 7, 9, 11];

/// "C 4", "F sharp 5", "B flat 3": the name the note is written with.
String noteWords(ScoreNote note) {
  final letter = note.step % 7;
  final octave = note.step ~/ 7;
  final natural = (octave + 1) * 12 + _letterPitch[letter];
  final sign = switch (note.pitch - natural) {
    1 => ' sharp',
    -1 => ' flat',
    _ => '',
  };
  return '${_letters[letter]}$sign $octave';
}

/// "quarter", "dotted half": the name of a note value in sixteenths.
String valueWords(int length) => switch (length) {
  16 => 'whole',
  12 => 'dotted half',
  8 => 'half',
  6 => 'dotted quarter',
  4 => 'quarter',
  3 => 'dotted eighth',
  2 => 'eighth',
  _ => 'sixteenth',
};

String _join(List<String> parts) => parts.length < 2
    ? parts.join()
    : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';

/// One token: "C 4, quarter note", "C 4, E 4 and G 4, half notes, tied on",
/// "eighth rest".
String tokenWords(ScoreToken token) {
  if (token.wholeBarRest) return 'a bar of rest';
  final value = valueWords(token.length);
  if (token.isRest) return '$value rest';
  final names = _join([for (final n in token.notes) noteWords(n)]);
  final tie = token.tieToNext ? ', tied on' : '';
  return '$names, $value ${token.notes.length == 1 ? 'note' : 'notes'}$tie';
}

/// One bar, all staves: "Bar 3. Upper staff: … Lower staff: …".
String barWords(Score score, int bar) {
  final buffer = StringBuffer('Bar ${bar + 1}. ');
  for (var s = 0; s < score.staves.length; s++) {
    if (score.staves.length > 1) buffer.write(s == 0 ? 'Upper staff: ' : 'Lower staff: ');
    buffer.write(score.staves[s].bars[bar].tokens.map(tokenWords).join('; '));
    buffer.write('. ');
  }
  return buffer.toString().trimRight();
}

/// "Treble clef, 3 4 time, 2 sharps": what stands at the start of a score.
String headingWords(Score score) {
  final clefs = score.staves.length > 1
      ? 'Treble and bass staves'
      : score.staves.single.clef == Clef.treble
      ? 'Treble clef'
      : 'Bass clef';
  final key = switch (score.fifths) {
    0 => 'no sharps or flats',
    1 => '1 sharp',
    -1 => '1 flat',
    > 0 => '${score.fifths} sharps',
    _ => '${-score.fifths} flats',
  };
  return '$clefs, ${score.beatsPerBar} ${score.beatUnit} time, $key';
}
