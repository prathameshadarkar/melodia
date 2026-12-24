import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/piano_roll/roll_edits.dart';

void main() {
  const a = Note(pitch: 60, start: 0, duration: 1);
  const b = Note(pitch: 64, start: 1, duration: 0.5);
  const c = Note(pitch: 67, start: 2.1, duration: 1);
  const all = [a, b, c];

  test('move shifts only the selection and reports the moved notes', () {
    final edit = moveNotes(all, {b}, dBeat: 0.5, dPitch: 2);
    expect(edit.notes, contains(a));
    expect(edit.notes, contains(c));
    expect(edit.changed.single, const Note(pitch: 66, start: 1.5, duration: 0.5));
    expect(edit.notes.length, 3);
  });

  test('move never goes before beat 0 or outside the sampled range', () {
    final edit = moveNotes(all, {a}, dBeat: -3, dPitch: -60);
    expect(edit.changed.single.start, 0);
    expect(edit.changed.single.pitch, 36);
  });

  test('resize changes length and respects the minimum', () {
    expect(resizeNotes(all, {a}, 0.75, minLength: 0.25).changed.single.duration, 1.75);
    expect(resizeNotes(all, {a}, -5, minLength: 0.25).changed.single.duration, 0.25);
  });

  test('transpose folds by octaves at the top of the range', () {
    const high = Note(pitch: 95, start: 0, duration: 1);
    final edit = transposeSelection([high, a], {high}, 2);
    expect(edit.changed.single.pitch, 85);
    expect(edit.notes, contains(a));
  });

  test('quantize touches only the targets', () {
    final edit = quantizeSelection(all, {c}, 0.5);
    expect(edit.changed.single.start, 2);
    expect(edit.notes.where((n) => n == a || n == b).length, 2);
  });

  test('paste offsets the clipboard to the cursor and selects the copies', () {
    final edit = pasteNotes(all, const [
      Note(pitch: 72, start: 0, duration: 1),
      Note(pitch: 76, start: 1, duration: 1),
    ], at: 8);
    expect(edit.notes.length, 5);
    expect(edit.changed.map((n) => n.start).toSet(), {8, 9});
  });

  test('duplicate places the copy right after the selection, on the grid', () {
    final edit = duplicateNotes(all, {a, b}, grid: 1);
    // The selection spans 0..1.5, which rounds up to 2 beats.
    expect(edit.changed.map((n) => n.start).toSet(), {2, 3});
    expect(edit.notes.length, 5);
    final free = duplicateNotes(all, {a, b}, grid: 0);
    expect(free.changed.map((n) => n.start).toSet(), {1.5, 2.5});
  });
}
