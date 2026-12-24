import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/melody_notation.dart';
import 'package:melodia/core/music/score.dart';
import 'package:melodia/core/music/score_words.dart';

Score spell(String source, {int beats = 4, int unit = 4, int? keyRoot, String? scale}) =>
    spellScore(melody(source), beatsPerBar: beats, beatUnit: unit, keyRoot: keyRoot, scale: scale)
        as Score;

void main() {
  test('notes are named as they are written', () {
    expect(noteWords(const ScoreNote(pitch: 60, step: 28)), 'C 4');
    expect(noteWords(const ScoreNote(pitch: 66, step: 31)), 'F sharp 4');
    expect(noteWords(const ScoreNote(pitch: 58, step: 27)), 'B flat 3');
    // The octave is the letter's: C flat 4 sounds like the B below it.
    expect(noteWords(const ScoreNote(pitch: 59, step: 28)), 'C flat 4');
    expect(noteWords(const ScoreNote(pitch: 36, step: 14)), 'C 2');
  });

  test('a sharp from the key signature is still said', () {
    // G major: the F sharp has no sign on the page, but it is an F sharp.
    final score = spell('G4:1 Fs4:1 G4:2', keyRoot: 7, scale: 'major');
    final note = score.staves.single.bars[0].tokens[1].notes.single;
    expect(note.accidental, isNull);
    expect(noteWords(note), 'F sharp 4');
  });

  test('every note value has a name', () {
    expect(kWritableLengths.map(valueWords), [
      'whole',
      'dotted half',
      'half',
      'dotted quarter',
      'quarter',
      'dotted eighth',
      'eighth',
      'sixteenth',
    ]);
  });

  test('notes, chords, rests and ties', () {
    final score = spell('C4:1 r:.5 E4:.5 C4+E4+G4:2 | G4:6 r:2 | r:4 | C4:4');
    final tokens = score.staves.single.bars[0].tokens;
    expect(tokens.map(tokenWords), [
      'C 4, quarter note',
      'eighth rest',
      'E 4, eighth note',
      'C 4, E 4 and G 4, half notes',
    ]);
    expect(barWords(score, 1), 'Bar 2. G 4, whole note, tied on.');
    expect(barWords(score, 2), 'Bar 3. G 4, half note; half rest.');
    expect(barWords(score, 3), 'Bar 4. a bar of rest.');
  });

  test('two staves are read one after the other', () {
    final notes = voices([melody('E4:2 G4:2'), melody('C3:4')]);
    final score = spellScore(notes, beatsPerBar: 4, beatUnit: 4) as Score;
    expect(
      barWords(score, 0),
      'Bar 1. Upper staff: E 4, half note; G 4, half note. Lower staff: C 3, whole note.',
    );
  });

  test('what stands at the start of the score', () {
    expect(headingWords(spell('C4:4')), 'Treble clef, 4 4 time, no sharps or flats');
    expect(
      headingWords(spell('G2:3', beats: 3, keyRoot: 7, scale: 'major')),
      'Bass clef, 3 4 time, 1 sharp',
    );
    expect(
      headingWords(spell('Ds4:3', beats: 6, unit: 8, keyRoot: 3, scale: 'major')),
      'Treble clef, 6 8 time, 3 flats',
    );
    expect(
      headingWords(spell('F4:4', keyRoot: 5, scale: 'major')),
      'Treble clef, 4 4 time, 1 flat',
    );
    final two = spellScore(
      voices([melody('E4:2 Fs4:2'), melody('D3:4')]),
      beatsPerBar: 4,
      beatUnit: 4,
      keyRoot: 2,
      scale: 'major',
    );
    expect(headingWords(two as Score), 'Treble and bass staves, 4 4 time, 2 sharps');
  });
}
