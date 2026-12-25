import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/pitch.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/features/theory/chord_insert.dart';

void main() {
  test('black keys have a sharp name and a flat name', () {
    expect(
      [for (var pc = 0; pc < 12; pc++) pitchClassName(pc)].join(' '),
      'C C# D D# E F F# G G# A A# B',
    );
    expect(
      [for (var pc = 0; pc < 12; pc++) pitchClassName(pc, flats: true)].join(' '),
      'C Db D Eb E F Gb G Ab A Bb B',
    );
    expect(pitchClassName(13, flats: true), 'Db', reason: 'any octave');
    expect(pitchClassSpoken(1), 'C sharp');
    expect(pitchClassSpoken(1, flats: true), 'D flat');
    expect(pitchClassSpoken(5, flats: true), 'F');
  });

  test('a key is named the way it is written', () {
    // Flat keys.
    expect(keyName(3, ScaleType.major), 'Eb major');
    expect(keyName(10, ScaleType.major), 'Bb major');
    expect(keyName(8, ScaleType.major), 'Ab major');
    expect(keyName(1, ScaleType.major), 'Db major');
    expect(keyName(5, ScaleType.major), 'F major');
    expect(keyName(0, ScaleType.minor), 'C natural minor');
    expect(keyName(10, ScaleType.minor), 'Bb natural minor');
    expect(keyName(7, ScaleType.dorian), 'G dorian', reason: 'one flat, no black-key root');
    // Sharp keys keep their sharps.
    expect(keyName(6, ScaleType.major), 'F# major');
    expect(keyName(1, ScaleType.minor), 'C# natural minor');
    expect(keyName(8, ScaleType.minor), 'G# natural minor');
    expect(keyName(0, ScaleType.major), 'C major');
    // A scale with no key signature of its own: sharps, as before.
    expect(keyName(3, ScaleType.wholeTone), 'D# whole tone');

    expect(keySpoken(3, ScaleType.major), 'E flat major');
    expect(keySpoken(1, ScaleType.minor), 'C sharp natural minor');
    expect(keyUsesFlats(3, ScaleType.major), isTrue);
    expect(keyUsesFlats(2, ScaleType.major), isFalse);
    expect(keyUsesFlats(2, ScaleType.minor), isTrue, reason: 'D minor has one flat');
  });

  test('chords in a flat key are named with flats', () {
    final chords = diatonicChords(3, ScaleType.major);
    expect(
      [for (final c in chords) c.symbolIn(flats: true)],
      ['Eb', 'Fm', 'Gm', 'Ab', 'Bb', 'Cm', 'Ddim'],
    );
    // The default spelling is unchanged.
    expect(chords.first.symbol, 'D#');
    expect(chordSpoken(chords[3], flats: true), 'A flat major');
    expect(chordSpoken(chords[3]), 'G sharp major');
  });
}
