import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/sequencer.dart';

class _Sink implements SequencerSink {
  final notes = <({int pitch, int at, int duration})>[];
  final clicks = <({bool accent, int at})>[];

  @override
  void note(Note note, int atMicros, int durationMicros) =>
      notes.add((pitch: note.pitch, at: atMicros, duration: durationMicros));

  @override
  void click({required bool accent, required int atMicros}) =>
      clicks.add((accent: accent, at: atMicros));
}

/// 120 bpm: one beat is exactly 500 000 µs.
const _beat = 500000;

void main() {
  late _Sink sink;
  var now = 0;

  Sequencer make(
    List<Note> notes, {
    double bpm = 120,
    double startBeat = 0,
    double? endBeat,
    int countIn = 0,
    bool metronome = false,
    int beatsPerBar = 4,
    int lookahead = 120000,
    int leadIn = 0,
  }) => Sequencer(
    notes: notes,
    bpm: bpm,
    sink: sink,
    clockMicros: () => now,
    startBeat: startBeat,
    endBeat: endBeat,
    countInBeats: countIn,
    metronome: metronome,
    beatsPerBar: beatsPerBar,
    lookaheadMicros: lookahead,
    leadInMicros: leadIn,
  );

  setUp(() {
    sink = _Sink();
    now = 0;
  });

  final scale = [
    for (var i = 0; i < 8; i++) Note(pitch: 60 + i, start: i * 0.5, duration: 0.5),
  ];

  test('every note is emitted exactly once, at its exact time', () {
    final seq = make(scale)..start();
    // Regular 8 ms ticks, as in the app.
    while (seq.tick()) {
      now += 8000;
    }
    expect(sink.notes.map((n) => n.pitch), [60, 61, 62, 63, 64, 65, 66, 67]);
    expect(sink.notes.map((n) => n.at), [for (var i = 0; i < 8; i++) i * _beat ~/ 2]);
    expect(sink.notes.every((n) => n.duration == _beat ~/ 2), isTrue);
  });

  test('late and irregular ticks never skip or double a note', () {
    // The original timer-window approach lost notes whenever a tick was
    // late. Here ticks arrive at wildly uneven intervals, including one
    // long stall that covers several notes.
    final seq = make(scale)..start();
    const gaps = [3000, 70000, 1000, 900000, 5000, 5000, 450000, 2000, 1600000, 4000, 2500000];
    for (final gap in gaps) {
      now += gap;
      seq.tick();
    }
    expect(sink.notes.map((n) => n.pitch), [60, 61, 62, 63, 64, 65, 66, 67]);
    // Each note still carries its intended time, even when handed over late,
    // so the audio engine can place it (or play it at once if it is past).
    expect(sink.notes.map((n) => n.at), [for (var i = 0; i < 8; i++) i * _beat ~/ 2]);
  });

  test('ticking many times within one instant emits nothing twice', () {
    final seq = make(scale)..start();
    for (var i = 0; i < 50; i++) {
      seq.tick();
    }
    // Only the notes inside the 120 ms lookahead window: the first one.
    expect(sink.notes.map((n) => n.pitch), [60]);
  });

  test('notes are handed over ahead of time, within the lookahead', () {
    final seq = make(scale, lookahead: 100000)..start();
    now = 400000;
    seq.tick();
    // At 400 ms the window reaches 500 ms: notes at 0, 250 and 500 ms.
    expect(sink.notes.map((n) => n.at), [0, 250000, 500000]);
    now = 640000;
    seq.tick();
    expect(sink.notes.last.at, 500000, reason: '750 ms is still 110 ms away');
    now = 650000;
    seq.tick();
    expect(sink.notes.last.at, 750000);
  });

  test('unsorted input is played in time order', () {
    final seq = make([
      const Note(pitch: 72, start: 2, duration: 1),
      const Note(pitch: 60, start: 0, duration: 1),
      const Note(pitch: 67, start: 1, duration: 1),
      const Note(pitch: 64, start: 0, duration: 1),
    ])..start();
    while (seq.tick()) {
      now += 10000;
    }
    expect(sink.notes.map((n) => n.pitch), [60, 64, 67, 72]);
  });

  test('done completes with true at the end and position stops there', () async {
    final seq = make(scale)..start();
    expect(seq.isRunning, isTrue);
    now = 4 * _beat - 1;
    expect(seq.tick(), isTrue);
    now = 4 * _beat;
    expect(seq.tick(), isFalse);
    expect(seq.isRunning, isFalse);
    expect(await seq.done, isTrue);
    now = 99 * _beat;
    expect(seq.positionBeats, 4);
  });

  test('stop completes done with false and silences further ticks', () async {
    final seq = make(scale)..start();
    now = _beat;
    seq.tick();
    final emitted = sink.notes.length;
    seq.stop();
    expect(await seq.done, isFalse);
    now = 10 * _beat;
    expect(seq.tick(), isFalse);
    expect(sink.notes.length, emitted);
  });

  test('position follows the clock, not the number of ticks', () {
    final seq = make(scale)..start();
    now = 750000;
    expect(seq.positionBeats, closeTo(1.5, 1e-9));
    for (var i = 0; i < 20; i++) {
      seq.tick();
    }
    expect(seq.positionBeats, closeTo(1.5, 1e-9));
  });

  test('tempo scales note times and lengths', () {
    final seq = make(scale, bpm: 60)..start();
    while (seq.tick()) {
      now += 9000;
    }
    expect(sink.notes[1].at, 500000);
    expect(sink.notes[1].duration, 500000);
    expect(sink.notes.last.at, 3500000);
  });

  test('startBeat skips earlier notes and re-bases time', () {
    final seq = make(scale, startBeat: 2)..start();
    while (seq.tick()) {
      now += 9000;
    }
    expect(sink.notes.map((n) => n.pitch), [64, 65, 66, 67]);
    expect(sink.notes.first.at, 0);
  });

  test('lead-in delays timeline zero', () {
    final seq = make(scale, leadIn: 60000)..start();
    expect(seq.positionMicros, -60000);
    now = 60000;
    expect(seq.positionMicros, 0);
    expect(seq.positionBeats, 0);
  });

  test('count-in clicks one bar, accents beat 1, then notes start', () {
    final seq = make(scale, countIn: 4)..start();
    expect(seq.positionBeats, -4);
    while (seq.tick()) {
      now += 7000;
    }
    expect(sink.clicks.map((c) => c.at), [0, _beat, 2 * _beat, 3 * _beat]);
    expect(sink.clicks.map((c) => c.accent), [true, false, false, false]);
    // First note lands exactly one bar after the first click.
    expect(sink.notes.first.at, 4 * _beat);
    expect(sink.notes.last.at, 4 * _beat + 7 * _beat ~/ 2);
  });

  test('metronome clicks every beat with an accent on each bar line', () {
    final seq = make(const [], endBeat: 7, metronome: true, beatsPerBar: 3)..start();
    while (seq.tick()) {
      now += 11000;
    }
    expect(sink.clicks.length, 7);
    expect(sink.clicks.map((c) => c.accent), [true, false, false, true, false, false, true]);
    expect(sink.clicks.map((c) => c.at), [for (var i = 0; i < 7; i++) i * _beat]);
  });

  test('an open-ended run (recording) keeps going until stopped', () async {
    final seq = make(const [], endBeat: double.infinity, metronome: true)..start();
    for (var i = 0; i < 2000; i++) {
      now += 8000;
      expect(seq.tick(), isTrue);
    }
    // 16 s at 120 bpm: 32 beats, plus those inside the lookahead.
    expect(sink.clicks.length, 33);
    expect(seq.positionBeats, closeTo(32, 1e-9));
    seq.stop();
    expect(await seq.done, isFalse);
  });

  test('an empty composition finishes immediately', () async {
    final seq = make(const [])..start();
    expect(seq.isFinished, isTrue);
    expect(await seq.done, isTrue);
  });
}
