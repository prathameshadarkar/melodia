import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/take_recorder.dart';

void main() {
  test('a note lasts as long as the key was held', () {
    final r = TakeRecorder()
      ..press(60, 0)
      ..release(60, 1.75)
      ..press(64, 2, velocity: 80)
      ..release(64, 2.1);
    final notes = r.finish(4);
    expect(notes.length, 2);
    expect(notes[0].duration, 1.75);
    expect(notes[1].duration, closeTo(0.1, 1e-9));
    expect(notes[1].velocity, 80);
  });

  test('overlapping keys are tracked independently (chords)', () {
    final r = TakeRecorder()
      ..press(60, 0)
      ..press(64, 0.02)
      ..press(67, 0.04)
      ..release(64, 1)
      ..release(60, 2)
      ..release(67, 3);
    final notes = r.finish(3);
    expect(notes.map((n) => n.pitch), [60, 64, 67]);
    expect(notes.map((n) => n.end), [2, 1, 3]);
  });

  test('keys still held when the take ends are closed at the end', () {
    final r = TakeRecorder()..press(60, 1);
    expect(r.finish(2.5).single.duration, 1.5);
  });

  test('a very quick tap still gets the minimum length', () {
    final r = TakeRecorder(minDuration: 0.05)
      ..press(60, 1)
      ..release(60, 1.001);
    expect(r.finish(2).single.duration, 0.05);
  });

  test('presses during the count-in are dropped unless they reach beat 0', () {
    final r = TakeRecorder()
      ..press(60, -1.5)
      ..release(60, -1.2)
      ..press(62, -0.1)
      ..release(62, 0.4);
    final notes = r.finish(1);
    expect(notes.single.pitch, 62);
    expect(notes.single.start, 0);
    expect(notes.single.duration, 0.4);
  });

  test('re-pressing a key that never released closes the first note', () {
    final r = TakeRecorder()
      ..press(60, 0)
      ..press(60, 1);
    final notes = r.finish(2);
    expect(notes.length, 2);
    expect(notes[0].end, 1);
    expect(notes[1].start, 1);
  });

  test('snapshot previews held notes without ending the take', () {
    final r = TakeRecorder()
      ..press(60, 0)
      ..release(60, 1)
      ..press(64, 1);
    expect(r.snapshot(1.5).length, 2);
    expect(r.noteCount, 2);
    r.release(64, 3);
    expect(r.finish(3).last.duration, 2);
  });
}
