import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/melody_notation.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/score.dart';
import 'package:melodia/features/explore/data/demo_feed.dart';
import 'package:melodia/features/practice/data/melodies.dart';
import 'package:melodia/features/score/score_layout.dart';

Score spell(List<Note> notes, {int beats = 4, int unit = 4, int? keyRoot, String? scale}) =>
    spellScore(notes, beatsPerBar: beats, beatUnit: unit, keyRoot: keyRoot, scale: scale) as Score;

const _tiny = 1e-6;

/// Checks everything that must hold for any laid-out score.
void checkLayout(ScoreLayout layout) {
  final score = layout.score;
  final width = layout.width;
  final groupSize =
      (score.beatUnit == 8 || score.beatUnit == 16) &&
          score.beatsPerBar % 3 == 0 &&
          score.beatsPerBar >= 6
      ? 3 * 16 ~/ score.beatUnit
      : 4;

  // Every bar once, in order.
  expect(
    [for (final s in layout.systems) ...s.bars.map((b) => b.index)],
    [for (var b = 0; b < score.barCount; b++) b],
  );

  for (var i = 0; i < layout.systems.length; i++) {
    final system = layout.systems[i];
    final last = i == layout.systems.length - 1;
    final where = 'line ${i + 1}';
    expect(system.showTime, i == 0, reason: 'the time signature is on the first line only');
    expect(system.prefixWidth, prefixWidth(score, showTime: i == 0));
    expect(system.width, lessThanOrEqualTo(width + _tiny), reason: '$where fits the page');
    if (!last) {
      expect(system.width, closeTo(width, 1e-6), reason: '$where runs to the right margin');
    }
    for (final bar in system.bars) {
      expect(layout.systemOfBar(bar.index), i);
    }

    // Bars follow each other with nothing between.
    var x = system.prefixWidth;
    for (final bar in system.bars) {
      expect(bar.x, closeTo(x, 1e-6), reason: '$where bar ${bar.index + 1} starts where it should');
      expect(bar.width, greaterThanOrEqualTo(bar.naturalWidth - _tiny));
      x += bar.width;
    }

    // Staves top to bottom, far enough apart, all inside the line's height.
    expect(system.staffTop, hasLength(score.staves.length));
    for (var s = 1; s < system.staffTop.length; s++) {
      expect(system.staffTop[s] - system.staffTop[s - 1], greaterThanOrEqualTo(9));
    }
    expect(system.staffTop.first, greaterThan(0));
    expect(system.height, greaterThan(system.staffTop.last + 4));

    for (final bar in system.bars) {
      final columns = <int, double>{};
      for (var s = 0; s < bar.staves.length; s++) {
        final clef = score.staves[s].clef;
        final tokens = bar.staves[s];
        TokenLayout? before;
        for (final t in tokens) {
          final what = '$where bar ${bar.index + 1} staff ${s + 1} at ${t.token.start}';
          expect(t.system, i);
          expect(t.bar, bar.index);
          expect(t.x - t.leftExtent, greaterThan(bar.x), reason: '$what clears the bar line');
          expect(
            t.x + t.rightExtent,
            lessThan(bar.x + bar.width + _tiny),
            reason: '$what ends inside its bar',
          );
          if (before != null) {
            expect(
              t.x - t.leftExtent,
              greaterThan(before.x + before.rightExtent),
              reason: '$what does not touch the symbol before it',
            );
          }
          before = t;
          if (!t.token.wholeBarRest) {
            // Things that start together are written one above the other.
            final column = columns.putIfAbsent(t.token.start, () => t.x);
            expect(t.x, closeTo(column, 1e-6), reason: '$what lines up across the staves');
          }
          if (t.token.isRest) {
            expect(t.beam, isNull);
            continue;
          }

          expect(t.flipped, hasLength(t.token.notes.length));
          expect(t.accidentalColumn, hasLength(t.token.notes.length));
          for (var n = 0; n < t.token.notes.length; n++) {
            expect(
              t.accidentalColumn[n] >= 0,
              t.token.notes[n].accidental != null,
              reason: '$what: a column for each sign and only for those',
            );
          }

          // Everything drawn for this token is inside the line.
          final top = system.staffTop[s] + stepOffset(clef, t.token.notes.last.step) - 0.5;
          final bottom = system.staffTop[s] + stepOffset(clef, t.token.notes.first.step) + 0.5;
          expect(top, greaterThanOrEqualTo(0), reason: '$what: the top note is on the page');
          expect(bottom, lessThanOrEqualTo(system.height), reason: '$what: so is the bottom one');
          if (t.token.length < 16) {
            final tip =
                system.staffTop[s] +
                (t.beam != null ? beamOffset(t.beam!, clef) : stemTip(t, clef));
            expect(tip, inInclusiveRange(0, system.height), reason: '$what: so is the stem');
          }

          final beam = t.beam;
          if (beam == null) {
            // A note on its own: above the middle line the stem goes down.
            final middle = middleLineStep(clef);
            var far = 0;
            for (final n in t.token.notes) {
              final d = n.step - middle;
              if (d.abs() > far.abs() || (d.abs() == far.abs() && d > 0)) far = d;
            }
            expect(t.stemUp, far < 0, reason: '$what: stem direction');
          } else {
            expect(beam.tokens.length, greaterThan(1));
            expect(beam.tokens, contains(t));
            for (final g in beam.tokens) {
              expect(g.token.length, lessThanOrEqualTo(3), reason: '$what: only short notes beam');
              expect(g.stemUp, t.stemUp, reason: '$what: a beam has one stem direction');
              expect(
                g.token.start ~/ groupSize,
                t.token.start ~/ groupSize,
                reason: '$what: a beam stays inside its beat',
              );
            }
          }
        }
      }
    }
  }

  // Each staff's tokens are chained in order, for ties.
  for (var s = 0; s < score.staves.length; s++) {
    final inOrder = [
      for (final system in layout.systems)
        for (final bar in system.bars) ...bar.staves[s],
    ];
    for (var k = 0; k < inOrder.length; k++) {
      expect(inOrder[k].next, k + 1 < inOrder.length ? same(inOrder[k + 1]) : isNull);
    }
  }
}

void main() {
  final pieces = <String, Score>{
    for (final m in kBuiltInMelodies) m.title: spell(m.notes, beats: m.beatsPerBar),
    for (final p in demoFeed(DateTime(2026, 12, 24)))
      p.composition.title: spell(
        p.composition.notes,
        beats: p.composition.beatsPerBar,
        unit: p.composition.beatUnit,
        keyRoot: p.composition.keyRoot,
        scale: p.composition.scale,
      ),
    'sharps, clusters and far ledger lines': spell(
      melody(
        'A4:.75 B4:.25 Cs5:.25 D5:.25 E5:.25 Fs5:.25 Gs5:1 A5:1 | '
        'C4+D4+E4:2 Fs4+Gs4:1 r:1 | A5:6 r:2 | Cs4+Ds4+Fs4+As4:2 C6:.5 r:.5 A3:.25 r:.75',
      ),
      keyRoot: 9,
      scale: 'major',
    ),
    'six eight in flats': spell(
      melody(
        'Ds4:.5 G4:.5 As4:.5 Ds5:1 D5:.5 | C5:.25 As4:.25 Gs4:.25 G4:.25 F4:.25 Ds4:.25 D4:1.5 | '
        'r:3 | Ds4+G4+As4:3',
      ),
      beats: 6,
      unit: 8,
      keyRoot: 3,
      scale: 'major',
    ),
    'twelve eight': spell(
      melody('C4:1.5 E4:.5 G4:.5 C5:.5 E5:1 D5:.5 C5:1.5 | G4:4.5 r:1.5'),
      beats: 12,
      unit: 8,
    ),
    'long ties on two staves': spell(
      voices([
        melody('C5:3.5 D5:5 E5:.5 F5:3 | G5:4 | r:4 | C5:8'),
        melody('C3:16 | C3+E3:4 | C3:8'),
      ]),
    ),
  };

  group('every piece, at phone, tablet and very narrow widths', () {
    pieces.forEach((title, score) {
      test(title, () {
        final least = widestBar(score);
        // In staff spaces: a small phone, a phone, a tablet; never narrower
        // than the widest bar, which the screen guarantees by drawing smaller.
        for (final width in [least, 34.0, 44.0, 75.0, 87.0]) {
          checkLayout(layoutScore(score, width: math.max(width, least)));
        }
      });
    });
  });

  test('the widest bar is what the narrowest layout needs', () {
    for (final score in pieces.values) {
      final least = widestBar(score);
      final layout = layoutScore(score, width: least);
      for (final system in layout.systems) {
        expect(system.width, lessThanOrEqualTo(least + _tiny));
      }
    }
  });

  test('a wider page takes more bars on a line', () {
    final score = pieces['Twinkle, Twinkle, Little Star']!;
    final narrow = layoutScore(score, width: 34);
    final wide = layoutScore(score, width: 87);
    expect(wide.systems.length, lessThan(narrow.systems.length));
    expect(wide.systems.first.bars.length, greaterThan(narrow.systems.first.bars.length));
  });

  test('a short last line keeps its natural width; a full one is spread out', () {
    // One bar on a wide page: left as it is.
    final short = layoutScore(spell(melody('C4:1 D4:1 E4:1 F4:1')), width: 80);
    final only = short.systems.single;
    expect(only.bars.single.width, closeTo(only.bars.single.naturalWidth, 1e-6));
    expect(only.width, lessThan(40));
    // The closing double bar line ends exactly at the right margin when the
    // last line is full.
    final score = pieces['Mary Had a Little Lamb']!;
    for (var width = 30.0; width < 90; width += 0.7) {
      final layout = layoutScore(score, width: math.max(width, widestBar(score)));
      final last = layout.systems.last;
      final natural = last.bars.fold(0.0, (w, b) => w + b.naturalWidth);
      final stretched = last.bars.fold(0.0, (w, b) => w + b.width) > natural + 1e-6;
      if (stretched) expect(last.width, closeTo(layout.width, 1e-6));
      expect(last.width, lessThanOrEqualTo(layout.width + _tiny));
    }
  });

  test('longer notes get more room, but not in proportion', () {
    final layout = layoutScore(spell(melody('C5:.5 C5:.5 C5:1 C5:2')), width: 200);
    final xs = layout.systems.single.bars.single.staves.single.map((t) => t.x).toList();
    final eighth = xs[1] - xs[0], quarter = xs[3] - xs[2];
    expect(xs[2] - xs[1], closeTo(eighth, 1e-6));
    expect(quarter, greaterThan(eighth));
    expect(quarter, lessThan(eighth * 2));
  });

  test('eighths beam by the beat; in six eight, in threes', () {
    List<List<int>> beams(Score score) {
      final seen = <BeamGroup>{};
      return [
        for (final system in layoutScore(score, width: 200).systems)
          for (final bar in system.bars)
            for (final t in bar.staves.first)
              if (t.beam != null && seen.add(t.beam!))
                [for (final g in t.beam!.tokens) g.token.start],
      ];
    }

    expect(beams(spell(melody('C5:.5 D5:.5 E5:.5 F5:.5 G5:.5 A5:.5 B5:1'))), [
      [0, 2],
      [4, 6],
      [8, 10],
    ]);
    expect(beams(spell(melody('C5:.5 D5:.5 E5:.5 F5:.5 G5:.5 A5:.5'), beats: 6, unit: 8)), [
      [0, 2, 4],
      [6, 8, 10],
    ]);
    // A rest in the beat leaves a lone eighth with a flag.
    expect(beams(spell(melody('r:.5 D5:.5 E5:.5 F5:.5'))), [
      [4, 6],
    ]);
    // Sixteenths and a dotted eighth share their beat's beam.
    expect(beams(spell(melody('C5:.75 D5:.25 E5:.25 F5:.25 G5:.25 A5:.25'))), [
      [0, 3],
      [4, 5, 6, 7],
    ]);
  });

  test('stems: down from the middle line up, and one direction for a beam', () {
    TokenLayout first(String source) => layoutScore(
      spell(melody(source)),
      width: 200,
    ).systems.single.bars.first.staves.single.first;
    expect(first('A4:1').stemUp, isTrue);
    expect(first('B4:1').stemUp, isFalse);
    expect(first('C5:1').stemUp, isFalse);
    // The note farthest from the middle line decides for a chord...
    expect(first('E4+C5:1').stemUp, isTrue);
    expect(first('A4+G5:1').stemUp, isFalse);
    // ...and for a beamed pair.
    expect(first('E4:.5 C5:.5').stemUp, isTrue);
    expect(first('A4:.5 G5:.5').stemUp, isFalse);
  });

  test('a stem is an octave long, and longer to reach the middle line', () {
    TokenLayout token(String source) => layoutScore(
      spell(melody(source)),
      width: 200,
    ).systems.single.bars.first.staves.single.first;
    // G4 sits on the second line up: 3 spaces below the top line.
    expect(stemTip(token('G4:1'), Clef.treble), closeTo(3 - kStemLength, 1e-9));
    // E5, stem down from the top space.
    expect(stemTip(token('E5:1'), Clef.treble), closeTo(0.5 + kStemLength, 1e-9));
    // G3, far below the staff: the stem comes up to the middle line.
    expect(stemTip(token('G3:1 G4:1'), Clef.treble), closeTo(2, 1e-9));
    // A beam is level, at the tip that reaches farthest.
    final pair = token('E4:.5 C5:.5');
    expect(beamOffset(pair.beam!, Clef.treble), closeTo(1.5 - kStemLength, 1e-9));
  });

  test('notes a step apart sit on opposite sides of the stem', () {
    TokenLayout chord(String source) => layoutScore(
      spell(melody(source)),
      width: 200,
    ).systems.single.bars.first.staves.single.first;
    final up = chord('C4+D4+E4:2');
    expect(up.stemUp, isTrue);
    expect(up.flipped, [false, true, false]);
    expect(up.headX(1), closeTo(up.x + kHeadWidth, 1e-9));
    final down = chord('C5+D5:2');
    expect(down.stemUp, isFalse);
    expect(down.flipped, [true, false]);
    expect(down.headX(0), closeTo(down.x - kHeadWidth, 1e-9));
    // Thirds stack straight.
    expect(chord('C4+E4+G4:2').flipped, [false, false, false]);
  });

  test('signs on notes close together get their own columns', () {
    TokenLayout chord(String source) => layoutScore(
      spell(melody(source)),
      width: 200,
    ).systems.single.bars.first.staves.single.first;
    // An octave apart: one above the other.
    expect(chord('Cs4+Cs5:2').accidentalColumn, [0, 0]);
    // A third apart: side by side, the top one nearest the notes.
    expect(chord('Cs4+Ds4+Fs4:2').accidentalColumn, [2, 1, 0]);
    expect(chord('C4+Fs4:2').accidentalColumn, [-1, 0]);
    // More columns need more room on the left.
    expect(chord('Cs4+Ds4+Fs4:2').leftExtent, greaterThan(chord('Cs4+Cs5:2').leftExtent));
  });

  test('a key signature and the time signature take room at the start of the line', () {
    final plain = spell(melody('C4:4'));
    final sharps = spell(melody('C4:4'), keyRoot: 9, scale: 'major');
    expect(prefixWidth(plain, showTime: true), greaterThan(prefixWidth(plain, showTime: false)));
    expect(
      prefixWidth(sharps, showTime: false),
      closeTo(prefixWidth(plain, showTime: false) + 0.4 + 3, 1e-9),
    );
    // Two digits over one: as wide as the wider.
    final twelve = spell(melody('C4:6'), beats: 12, unit: 8);
    expect(
      prefixWidth(twelve, showTime: true),
      closeTo(prefixWidth(plain, showTime: true) + 1.8, 1e-9),
    );
  });

  test('a bar of nothing but rests still has width, and its rest is centred', () {
    final score = spell(melody('C4:4 | r:4 | C4:4'));
    final bar = layoutScore(score, width: 200).systems.single.bars[1];
    final rest = bar.staves.single.single;
    expect(rest.token.wholeBarRest, isTrue);
    expect(bar.width, greaterThan(4));
    expect(rest.x - bar.x, closeTo(bar.x + bar.width - (rest.x + 1.13), 1e-6));
  });
}
