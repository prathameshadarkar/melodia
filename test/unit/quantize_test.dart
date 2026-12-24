import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/quantize.dart';

void main() {
  group('quantizeValue', () {
    test('snaps to the nearest grid line', () {
      expect(quantizeValue(0.26, 0.25), 0.25);
      expect(quantizeValue(0.37, 0.25), 0.25);
      expect(quantizeValue(0.38, 0.25), 0.5);
      expect(quantizeValue(1.99, 1), 2);
      expect(quantizeValue(0.1, 0.5), 0);
    });

    test('grid 0 or strength 0 leaves the value alone', () {
      expect(quantizeValue(0.37, 0), 0.37);
      expect(quantizeValue(0.37, 0.25, strength: 0), 0.37);
    });

    test('partial strength moves part of the way', () {
      expect(quantizeValue(0.4, 0.5, strength: 0.5), closeTo(0.45, 1e-9));
    });

    test('triplet grid lands on thirds without float noise', () {
      final v = quantizeValue(0.34, 1 / 3);
      expect(v, closeTo(1 / 3, 1e-6));
      expect(quantizeValue(0.66, 1 / 3), closeTo(2 / 3, 1e-6));
    });
  });

  group('quantizeNotes', () {
    test('moves starts and keeps lengths by default', () {
      final out = quantizeNotes(const [
        Note(pitch: 60, start: 0.07, duration: 0.31),
        Note(pitch: 62, start: 0.46, duration: 0.2),
        Note(pitch: 64, start: 1.13, duration: 0.9),
      ], 0.5);
      expect(out.map((n) => n.start), [0, 0.5, 1]);
      expect(out.map((n) => n.duration), [0.31, 0.2, 0.9]);
    });

    test('lengths: true snaps durations and never drops below one step', () {
      final out = quantizeNotes(
        const [
          Note(pitch: 60, start: 0.07, duration: 0.31),
          Note(pitch: 62, start: 0.52, duration: 0.04),
          Note(pitch: 64, start: 1.0, duration: 0.8),
        ],
        0.25,
        lengths: true,
      );
      expect(out.map((n) => n.duration), [0.25, 0.25, 0.75]);
    });

    test('a note just before beat 0 is pulled to 0, never negative', () {
      final out = quantizeNotes(const [Note(pitch: 60, start: 0.01, duration: 1)], 1);
      expect(out.single.start, 0);
    });

    test('notes that collide on the same pitch and start are merged', () {
      final out = quantizeNotes(const [
        Note(pitch: 60, start: 0.98, duration: 0.25),
        Note(pitch: 60, start: 1.04, duration: 0.75),
        Note(pitch: 64, start: 1.01, duration: 0.5),
      ], 0.5);
      expect(out.length, 2);
      expect(out.firstWhere((n) => n.pitch == 60).duration, 0.75);
    });

    test('off grid returns the notes sorted and otherwise unchanged', () {
      const notes = [
        Note(pitch: 64, start: 1.13, duration: 0.9),
        Note(pitch: 60, start: 0.07, duration: 0.31),
      ];
      final out = quantizeNotes(notes, QuantizeGrid.off.beats);
      expect(out, [notes[1], notes[0]]);
    });

    test('is idempotent', () {
      const notes = [
        Note(pitch: 60, start: 0.07, duration: 0.31),
        Note(pitch: 62, start: 0.46, duration: 0.2),
      ];
      final once = quantizeNotes(notes, 0.25, lengths: true);
      expect(quantizeNotes(once, 0.25, lengths: true), once);
    });
  });

  group('transposeNotes', () {
    test('shifts pitches', () {
      final out = transposeNotes(
        const [Note(pitch: 60, start: 0, duration: 1)],
        7,
        low: 36,
        high: 96,
      );
      expect(out.single.pitch, 67);
    });

    test('folds by octaves to stay inside the playable range', () {
      final out = transposeNotes(
        const [Note(pitch: 95, start: 0, duration: 1), Note(pitch: 37, start: 1, duration: 1)],
        12,
        low: 36,
        high: 96,
      );
      expect(out[0].pitch, 95, reason: '107 folds down an octave');
      expect(out[1].pitch, 49);
      final down = transposeNotes(out, -24, low: 36, high: 96);
      expect(down.every((n) => n.pitch >= 36 && n.pitch <= 96), isTrue);
    });
  });
}
