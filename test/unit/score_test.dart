import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/melody_notation.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/score.dart';
import 'package:melodia/features/explore/data/demo_feed.dart';
import 'package:melodia/features/practice/data/melodies.dart';

/// Checks everything that must hold for any score, and returns the notes it
/// says to play, so they can be compared with what went in.
List<Note> checkAndReadBack(Score score) {
  final out = <Note>[];
  for (final staff in score.staves) {
    expect(staff.bars, hasLength(score.barCount), reason: 'staves have the same bars');
    // Open ties by pitch: where the note began, in sixteenths.
    final open = <int, int>{};
    ScoreToken? previous;
    for (var b = 0; b < staff.bars.length; b++) {
      final tokens = staff.bars[b].tokens;
      expect(tokens, isNotEmpty, reason: 'bar ${b + 1} has something in it');
      var at = 0;
      for (final t in tokens) {
        expect(t.start, at, reason: 'bar ${b + 1}: no gap or overlap before ${t.start}');
        if (t.wholeBarRest) {
          expect(t.isRest, isTrue);
          expect(t.length, score.barLength);
          expect(tokens, hasLength(1));
        } else {
          expect(kWritableLengths, contains(t.length), reason: 'bar ${b + 1}: a writable value');
        }
        if (t.isRest) {
          expect(t.tieToNext || t.tiedFromPrevious, isFalse, reason: 'rests are never tied');
        }
        // Ties join identical notes in neighbouring tokens.
        expect(t.tiedFromPrevious, previous?.tieToNext ?? false, reason: 'bar ${b + 1}: tie ends');
        if (t.tiedFromPrevious) {
          expect(t.notes.map((n) => n.pitch), previous!.notes.map((n) => n.pitch));
          expect(
            t.notes.every((n) => n.accidental == null),
            isTrue,
            reason: 'a tie carries its sign',
          );
        }
        final absolute = b * score.barLength + t.start;
        for (final n in t.notes) {
          final began = t.tiedFromPrevious ? open.remove(n.pitch)! : absolute;
          if (t.tieToNext) {
            open[n.pitch] = began;
          } else {
            out.add(
              Note(pitch: n.pitch, start: began / 4, duration: (absolute + t.length - began) / 4),
            );
          }
        }
        // Chords are written low to high, on distinct pitches.
        for (var i = 1; i < t.notes.length; i++) {
          expect(t.notes[i].pitch, greaterThan(t.notes[i - 1].pitch));
          expect(t.notes[i].step, greaterThanOrEqualTo(t.notes[i - 1].step));
        }
        at = t.end;
        previous = t;
      }
      expect(at, score.barLength, reason: 'bar ${b + 1} adds up to a full bar');
    }
    expect(open, isEmpty, reason: 'no tie left hanging');
    expect(previous!.tieToNext, isFalse);
  }
  return sortedNotes(out);
}

List<(int, double, double)> shape(Iterable<Note> notes) => [
  for (final n in sortedNotes(notes)) (n.pitch, n.start, n.duration),
];

Score spell(String source, {int beats = 4, int unit = 4, int? keyRoot, String? scale}) {
  final result = spellScore(
    melody(source),
    beatsPerBar: beats,
    beatUnit: unit,
    keyRoot: keyRoot,
    scale: scale,
  );
  expect(result, isA<Score>());
  return result as Score;
}

/// "4 2. r8 4~" style summary of a bar: lengths in sixteenths, r for rests,
/// ~ for a tie onward.
String bar(Score score, int index, {int staff = 0}) => score.staves[staff].bars[index].tokens
    .map(
      (t) => '${t.isRest ? 'r' : ''}${t.wholeBarRest ? 'bar' : t.length}${t.tieToNext ? '~' : ''}',
    )
    .join(' ');

void main() {
  group('every built-in piece', () {
    for (final m in kBuiltInMelodies) {
      test('practice melody "${m.title}" is written exactly', () {
        final result = spellScore(m.notes, beatsPerBar: m.beatsPerBar, beatUnit: 4);
        expect(result, isA<Score>(), reason: result is Unscorable ? result.reason : '');
        final score = result as Score;
        expect(score.rounded, isFalse);
        expect(score.shortened, isFalse);
        expect(shape(checkAndReadBack(score)), shape(m.notes));
      });
    }

    for (final post in demoFeed(DateTime(2026, 12, 24))) {
      final c = post.composition;
      test('demo piece "${c.title}" is written exactly', () {
        final result = spellScore(
          c.notes,
          beatsPerBar: c.beatsPerBar,
          beatUnit: c.beatUnit,
          keyRoot: c.keyRoot,
          scale: c.scale,
        );
        expect(result, isA<Score>(), reason: result is Unscorable ? result.reason : '');
        final score = result as Score;
        expect(score.rounded, isFalse);
        expect(score.shortened, isFalse);
        expect(shape(checkAndReadBack(score)), shape(c.notes));
      });
    }
  });

  group('rhythm', () {
    test('plain values in 4/4', () {
      final s = spell(
        'C4:4 | C4:2 D4:2 | C4:1 D4:1 E4:1 F4:1 | C4:.5 D4:.5 E4:.25 F4:.25 G4:.5 r:2',
      );
      expect(bar(s, 0), '16');
      expect(bar(s, 1), '8 8');
      expect(bar(s, 2), '4 4 4 4');
      expect(bar(s, 3), '2 2 1 1 2 r8');
      checkAndReadBack(s);
    });

    test('dotted values on the beat', () {
      final s = spell('C4:3 D4:1 | C4:1.5 D4:.5 E4:.75 F4:.25 G4:1');
      expect(bar(s, 0), '12 4');
      expect(bar(s, 1), '6 2 3 1 4');
    });

    test('a note across a bar line is tied', () {
      final s = spell('C4:3 D4:2 E4:3');
      expect(bar(s, 0), '12 4~');
      expect(bar(s, 1), '4 12');
      expect(shape(checkAndReadBack(s)), [(60, 0.0, 3.0), (62, 3.0, 2.0), (64, 5.0, 3.0)]);
    });

    test('a length no single symbol has is tied: 1.25 beats is a quarter and a sixteenth', () {
      final s = spell('C4:1.25 D4:.75 E4:2');
      expect(bar(s, 0), '4~ 1 3 8');
      final t = spell('C4:2.5 D4:1.5');
      // Two and a half beats, then one and a half: beat four stays visible.
      expect(bar(t, 0), '8~ 2 2~ 4');
    });

    test('off the beat, the beat stays visible', () {
      // An eighth rest, then a dotted-quarter's worth starting on the "and":
      // an eighth tied to a quarter, so beat two can be seen.
      final s = spell('r:.5 C4:1.5 D4:2');
      expect(bar(s, 0), 'r2 2~ 4 8');
      // Plain syncopation is written the way everyone writes it.
      expect(bar(spell('C4:.5 D4:1 E4:.5 F4:2'), 0), '2 4 2 8');
      expect(bar(spell('C4:1 D4:2 E4:1'), 0), '4 8 4');
      expect(bar(spell('C4:1 D4:1.5 E4:.5 F4:1'), 0), '4 6 2 4');
      expect(bar(spell('C4:1 D4:3'), 0), '4 12');
      // But a syncopated note that carries on is broken at the beat.
      expect(bar(spell('C4:1 D4:2.5 E4:.5'), 0), '4 4~ 6 2');
      // Sixteenth, eighth, sixteenth inside one beat is ordinary syncopation.
      final t = spell('C4:.25 D4:.5 E4:.25 F4:3');
      expect(bar(t, 0), '1 2 1 12');
      // Starting on the last sixteenth of a beat, an eighth must be split.
      final u = spell('r:.75 C4:.5 D4:2.75');
      expect(bar(u, 0), 'r2 r1 1~ 1 1~ 2~ 8');
      checkAndReadBack(u);
    });

    test('rests are plain values on their own beats, and an empty bar is one rest', () {
      final s = spell('C4:.25 r:3.75 | r:4 | r:1.5 C4:2.5');
      expect(bar(s, 0), '1 r1 r2 r4 r8');
      expect(bar(s, 1), 'rbar');
      expect(bar(s, 2), 'r4 r2 2~ 8');
      final waltz = spell('C4:1 r:2 | r:3 | C4:3', beats: 3);
      expect(bar(waltz, 0), '4 r4 r4');
      expect(bar(waltz, 1), 'rbar');
      expect(waltz.staves.single.bars[1].tokens.single.length, 12);
    });

    test('the last bar is filled out with rests', () {
      final s = spell('C4:1');
      expect(s.barCount, 1);
      expect(bar(s, 0), '4 r4 r8');
    });

    test('3/4 and 2/2 bars', () {
      final s = spell('C4:3 | D4:2 E4:1 | F4:1 G4:2', beats: 3);
      expect(s.barLength, 12);
      expect([bar(s, 0), bar(s, 1), bar(s, 2)], ['12', '8 4', '4 8']);
      final cut = spell('C4:4 | D4:2 E4:2', beats: 2, unit: 2);
      expect(cut.barLength, 16);
      expect([bar(cut, 0), bar(cut, 1)], ['16', '8 8']);
    });

    test('6/8 groups in dotted quarters', () {
      // Times are in quarter-note beats: a bar of 6/8 is 3 of them.
      final s = spell(
        'C4:1.5 D4:1.5 | C4:3 | C4:1 D4:.5 E4:.5 F4:1 | C4:.5 D4:.5 E4:.5 r:1.5 | C4:2 D4:1',
        beats: 6,
        unit: 8,
      );
      expect(s.barLength, 12);
      expect(bar(s, 0), '6 6');
      expect(bar(s, 1), '12');
      expect(bar(s, 2), '4 2 2 4');
      expect(bar(s, 3), '2 2 2 r6');
      // Two beats' worth from the start of the bar: a dotted quarter tied to
      // an eighth, so the second beat can be seen.
      expect(bar(s, 4), '6~ 2 4');
      checkAndReadBack(s);
    });

    test('5/8 and 7/8 still add up', () {
      for (final beats in [5, 7]) {
        final s = spell('C4:${beats / 2} | D4:.5 E4:1 r:${beats / 2 - 1.5}', beats: beats, unit: 8);
        expect(s.barLength, beats * 2);
        checkAndReadBack(s);
      }
    });

    test('every length at every position in every common meter adds up', () {
      for (final (beats, unit) in [
        (4, 4),
        (3, 4),
        (2, 4),
        (6, 8),
        (9, 8),
        (12, 8),
        (5, 8),
        (2, 2),
        (3, 8),
        (6, 16),
      ]) {
        final barLength = beats * 16 ~/ unit;
        for (var start = 0; start < barLength; start++) {
          for (var length = 1; length <= barLength * 2; length++) {
            final notes = [Note(pitch: 60, start: start / 4, duration: length / 4)];
            final result = spellScore(notes, beatsPerBar: beats, beatUnit: unit);
            expect(result, isA<Score>());
            expect(
              shape(checkAndReadBack(result as Score)),
              shape(notes),
              reason: '$beats/$unit, start $start, length $length',
            );
          }
        }
      }
    });
  });

  group('timing that is not on the grid', () {
    test('is rounded to sixteenths, and says so', () {
      final result = spellScore(
        const [
          Note(pitch: 60, start: 0.03, duration: 0.9),
          Note(pitch: 62, start: 1.02, duration: 0.51),
          Note(pitch: 64, start: 1.49, duration: 0.5),
        ],
        beatsPerBar: 4,
        beatUnit: 4,
      );
      final score = result as Score;
      expect(score.rounded, isTrue);
      expect(shape(checkAndReadBack(score)), [(60, 0.0, 1.0), (62, 1.0, 0.5), (64, 1.5, 0.5)]);
    });

    test('legato overlap is trimmed, and says so', () {
      final score =
          spellScore(
                const [
                  Note(pitch: 60, start: 0, duration: 1.1),
                  Note(pitch: 62, start: 1, duration: 1.2),
                  Note(pitch: 64, start: 2, duration: 2),
                ],
                beatsPerBar: 4,
                beatUnit: 4,
              )
              as Score;
      expect(score.staves, hasLength(1));
      expect(shape(checkAndReadBack(score)), [(60, 0.0, 1.0), (62, 1.0, 1.0), (64, 2.0, 2.0)]);
    });

    test('a note too short to see still gets a sixteenth', () {
      final score =
          spellScore(const [Note(pitch: 60, start: 0, duration: 0.01)], beatsPerBar: 4, beatUnit: 4)
              as Score;
      expect(bar(score, 0), '1 r1 r2 r4 r8');
    });
  });

  group('staves', () {
    test('a tune from G3 up gets a treble staff; a low one gets a bass staff', () {
      expect(spell('G3:1 C4:1 E5:2').staves.single.clef, Clef.treble);
      expect(spell('C2:1 G2:1 F4:2').staves.single.clef, Clef.bass);
    });

    test('a single line too wide for one staff is split at middle C', () {
      final s = spell('C3:1 C4:1 C5:1 B3:1');
      expect(s.staves.map((st) => st.clef), [Clef.treble, Clef.bass]);
      expect(bar(s, 0, staff: 0), 'r4 4 4 r4');
      // Beats two and three are two quarter rests, not a half rest across them.
      expect(bar(s, 0, staff: 1), '4 r4 r4 4');
      expect(shape(checkAndReadBack(s)), [
        (48, 0.0, 1.0),
        (60, 1.0, 1.0),
        (72, 2.0, 1.0),
        (59, 3.0, 1.0),
      ]);
    });

    test('a line a little too wide for either clef stays on one staff', () {
      // E3 up to A4: three ledger lines at most in either clef. The clef
      // that needs fewer of them wins. This one lives around middle C and
      // below it...
      final low = spell('E3:1 Gs3:1 B3:1 E4:1 | A3:1 C4:1 E3:1 A4:1');
      expect(low.staves.single.clef, Clef.bass);
      // ...and this one up high, dipping down once.
      final high = spell('E3:1 G4:1 A4:1 G4:1 | E4:1 G4:1 A4:1 G4:1');
      expect(high.staves.single.clef, Clef.treble);
      // When only one clef can take it, that one does.
      expect(spell('E3:1 C5:1 E5:2').staves.single.clef, Clef.treble);
      expect(spell('C2:1 G3:1 A4:2').staves.single.clef, Clef.bass);
      // One step wider than that and it is two staves.
      expect(spell('Ds3:1 C5:1 E5:2').staves, hasLength(2));
    });

    test('melody over a held bass gets two staves', () {
      final notes = voices([melody('E4:1 F4:1 G4:2'), melody('C3:4')]);
      final s = spellScore(notes, beatsPerBar: 4, beatUnit: 4) as Score;
      expect(s.staves, hasLength(2));
      expect(bar(s, 0, staff: 0), '4 4 8');
      expect(bar(s, 0, staff: 1), '16');
      expect(shape(checkAndReadBack(s)), shape(notes));
    });

    test('chords are one token', () {
      final s = spell('C4+E4+G4:2 D4+F4:2');
      expect(bar(s, 0), '8 8');
      expect(s.staves.single.bars[0].tokens[0].notes.map((n) => n.pitch), [60, 64, 67]);
    });

    test('the staves divide where the parts do, not always at middle C', () {
      // The accompaniment reaches up to middle C; the tune stays above it.
      final high = voices([melody('E4:1 G4:1 C5:2'), melody('C3+G3+C4:4')]);
      final a = spellScore(high, beatsPerBar: 4, beatUnit: 4) as Score;
      expect(bar(a, 0, staff: 0), '4 4 8');
      expect(bar(a, 0, staff: 1), '16');
      expect(a.staves[1].bars[0].tokens.single.notes.map((n) => n.pitch), [48, 55, 60]);
      // The tune dips below middle C; the bass stays well under it.
      final low = voices([melody('G3:1 A3:1 C4:2'), melody('C3:2 A2:2')]);
      final b = spellScore(low, beatsPerBar: 4, beatUnit: 4) as Score;
      expect(bar(b, 0, staff: 0), '4 4 8');
      expect(bar(b, 0, staff: 1), '8 8');
      expect(shape(checkAndReadBack(b)), shape(low));
    });

    test('notes of different lengths together in one hand are refused, with a reason', () {
      // Three parts: no dividing line leaves one part on each staff.
      final result = spellScore(
        voices([melody('E5:1 F5:1 G5:2'), melody('C4:2 D4:2'), melody('C3:4')]),
        beatsPerBar: 4,
        beatUnit: 4,
      );
      expect(result, isA<Unscorable>());
      expect((result as Unscorable).reason, contains('different lengths'));
    });

    test('nothing to write', () {
      expect(spellScore(const [], beatsPerBar: 4, beatUnit: 4), isA<Unscorable>());
    });
  });

  group('a key signature for a piece with no key', () {
    int fit(String source) => fitKeySignature(melody(source));

    test('white keys need none', () {
      expect(fit('C4:1 D4:1 E4:1 F4:1 G4:1 A4:1 B4:1'), 0);
      expect(fitKeySignature(const []), 0);
    });

    test('the sharps or flats the tune uses become the signature', () {
      // D major: F sharp and C sharp throughout.
      expect(fit('D4:1 Fs4:1 A4:1 Fs4:1 | E4:1 G4:1 Cs5:1 E5:1 | D5:2'), 2);
      // F major: B flat.
      expect(fit('F4:1 A4:1 As4:1 C5:1 | As4:1 A4:1 F4:2'), -1);
      // E flat major: B flat, E flat, A flat.
      expect(fit('Ds4:1 G4:1 As4:1 Gs4:1 | G4:1 F4:1 Ds4:2'), -3);
    });

    test('a passing sharp does not change it', () {
      // A minor with a leading G sharp now and then: still no signature.
      expect(fit('A4:1 B4:1 C5:1 D5:1 | E5:1 D5:1 C5:1 B4:1 | A4:1 Gs4:1 A4:2'), 0);
    });

    test('among signatures that fit equally, the plainest wins, sharps before flats', () {
      // C, D, E, G, A fit C, G and F major alike.
      expect(fit('C4:1 D4:1 E4:1 G4:1 A4:1'), 0);
      // The black keys alone are all in five sharps (B major), which is
      // plainer than six, and sharps come before the five flats of D flat.
      expect(fit('Fs4:1 Gs4:1 As4:1 Cs5:1 Ds5:1'), 5);
      // One F sharp and one B flat: one sharp or one flat each leave a
      // single sign. The sharp wins.
      expect(fit('G4:1 Fs4:1 As4:1 C5:1'), 1);
    });

    test('the signature is used when there is no key, and a key overrides it', () {
      final tune = melody('D4:1 Fs4:1 A4:1 Cs5:1');
      final fitted =
          spellScore(tune, beatsPerBar: 4, beatUnit: 4, fifths: fitKeySignature(tune)) as Score;
      expect(fitted.fifths, 2);
      // The sharps are in the signature now, not on the notes.
      expect(
        fitted.staves.single.bars[0].tokens.every((t) => t.notes.single.accidental == null),
        isTrue,
      );
      expect(shape(checkAndReadBack(fitted)), shape(tune));

      final plain = spellScore(tune, beatsPerBar: 4, beatUnit: 4) as Score;
      expect(plain.fifths, 0);
      expect(plain.staves.single.bars[0].tokens[1].notes.single.accidental, Accidental.sharp);

      // The piece's own key wins over a fitted signature.
      final keyed =
          spellScore(tune, beatsPerBar: 4, beatUnit: 4, keyRoot: 0, scale: 'major', fifths: 2)
              as Score;
      expect(keyed.fifths, 0);
    });

    test('every built-in piece gets a signature it reads back exactly with', () {
      for (final m in kBuiltInMelodies) {
        final fifths = fitKeySignature(m.notes);
        final score =
            spellScore(m.notes, beatsPerBar: m.beatsPerBar, beatUnit: 4, fifths: fifths) as Score;
        expect(score.fifths, fifths, reason: m.title);
        expect(shape(checkAndReadBack(score)), shape(m.notes), reason: m.title);
      }
      final fitted = <String, int>{};
      for (final post in demoFeed(DateTime(2026, 12, 24))) {
        final c = post.composition;
        final fifths = fitKeySignature(c.notes);
        fitted[c.title] = fifths;
        final score =
            spellScore(c.notes, beatsPerBar: c.beatsPerBar, beatUnit: c.beatUnit, fifths: fifths)
                as Score;
        expect(score.fifths, fifths, reason: c.title);
        expect(shape(checkAndReadBack(score)), shape(c.notes), reason: c.title);
      }
      expect(fitted['Riverside Reel'], 2, reason: 'a reel in D');
      expect(fitted['Slow Rain Blues'], 1, reason: 'E blues: one sharp fits best');
      expect(fitted['Sunrise Sonata'], 0);
      final minuet = kBuiltInMelodies.firstWhere((m) => m.title == 'Minuet in G');
      expect(fitKeySignature(minuet.notes), 1);
    });
  });

  group('pitch spelling', () {
    test('key signatures', () {
      expect(keySignatureFifths(null, null), 0);
      expect(keySignatureFifths(0, 'major'), 0);
      expect(keySignatureFifths(7, 'major'), 1);
      expect(keySignatureFifths(2, 'major'), 2);
      expect(keySignatureFifths(5, 'major'), -1);
      expect(keySignatureFifths(10, 'major'), -2);
      expect(keySignatureFifths(3, 'major'), -3);
      expect(keySignatureFifths(9, 'minor'), 0);
      expect(keySignatureFifths(4, 'minor'), 1);
      expect(keySignatureFifths(2, 'minor'), -1);
      expect(keySignatureFifths(2, 'dorian'), 0);
      expect(keySignatureFifths(4, 'phrygian'), 0);
      expect(keySignatureFifths(5, 'lydian'), 0);
      expect(keySignatureFifths(7, 'mixolydian'), 0);
      expect(keySignatureFifths(9, 'minorPentatonic'), 0);
      expect(keySignatureFifths(0, 'wholeTone'), 0);
      for (var root = 0; root < 12; root++) {
        expect(keySignatureFifths(root, 'major'), inInclusiveRange(-5, 6));
      }
    });

    test('steps: middle C is 28 and each letter is one step', () {
      expect(spellPitch(60, 0), (step: 28, alteration: 0));
      expect(spellPitch(62, 0), (step: 29, alteration: 0));
      expect(spellPitch(71, 0), (step: 34, alteration: 0));
      expect(spellPitch(72, 0), (step: 35, alteration: 0));
      expect(spellPitch(48, 0), (step: 21, alteration: 0));
    });

    test('black keys are sharps in C and sharp keys, flats in flat keys', () {
      expect(spellPitch(61, 0), (step: 28, alteration: 1)); // C sharp
      expect(spellPitch(70, 0), (step: 33, alteration: 1)); // A sharp
      expect(spellPitch(70, -1), (step: 34, alteration: -1)); // B flat, in F
      expect(spellPitch(61, -3), (step: 29, alteration: -1)); // D flat, in E flat
      expect(spellPitch(66, 1), (step: 31, alteration: 1)); // F sharp, in G
    });

    test('a white key the key signature alters is written as a natural', () {
      // F natural in D major, which has F sharp.
      expect(spellPitch(65, 2), (step: 31, alteration: 0));
      // B natural in F major, which has B flat.
      expect(spellPitch(71, -1), (step: 34, alteration: 0));
    });

    test('E sharp and C flat keep the octave of their letter', () {
      // F sharp major has E sharp: the F key, written on E.
      expect(spellPitch(65, 6), (step: 30, alteration: 1));
      // B sharp below middle C would be the C key written on B3.
      expect(spellPitch(60, 7), (step: 27, alteration: 1));
      // C flat major: the B key written on C.
      expect(spellPitch(59, -7), (step: 28, alteration: -1));
    });

    List<Accidental?> signs(Score s, int barIndex) => [
      for (final t in s.staves.single.bars[barIndex].tokens)
        for (final n in t.notes) n.accidental,
    ];

    test('an accidental lasts the bar, and is cancelled by a natural', () {
      final s = spell('Fs4:1 Fs4:1 F4:1 Fs4:1 | Fs4:1 G4:3');
      expect(signs(s, 0), [Accidental.sharp, null, Accidental.natural, Accidental.sharp]);
      // New bar, so the sharp is stated again.
      expect(signs(s, 1), [Accidental.sharp, null]);
    });

    test('the key signature covers its own notes', () {
      // G major: F sharp needs no sign, F natural does, then F sharp again.
      final s = spell('Fs4:1 G4:1 F4:1 Fs4:1', keyRoot: 7, scale: 'major');
      expect(s.fifths, 1);
      expect(signs(s, 0), [null, null, Accidental.natural, Accidental.sharp]);
    });

    test('the same letter in another octave needs its own sign', () {
      final s = spell('Fs4:1 Fs5:1 Fs4:2');
      expect(signs(s, 0), [Accidental.sharp, Accidental.sharp, null]);
    });

    test('a note tied over the bar line does not repeat its sign, but the next one does', () {
      final s = spell('C4:3 Fs4:2 Fs4:3');
      expect(bar(s, 0), '12 4~');
      expect(bar(s, 1), '4 12');
      expect(signs(s, 0), [null, Accidental.sharp]);
      expect(signs(s, 1), [null, Accidental.sharp]);
    });
  });
}
