import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/midi_reader.dart';
import 'package:melodia/core/music/midi_writer.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/pitch.dart';

/// Builds Standard MIDI Files by hand, so the reader is checked against the
/// format itself and not only against Melodia's own writer.
List<int> _u16(int v) => [v >> 8 & 0xFF, v & 0xFF];
List<int> _u32(int v) => [v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF];

List<int> _chunk(String tag, List<int> body) => [...tag.codeUnits, ..._u32(body.length), ...body];

Uint8List _file({int format = 1, int division = 480, required List<List<int>> tracks}) =>
    Uint8List.fromList([
      ..._chunk('MThd', [..._u16(format), ..._u16(tracks.length), ..._u16(division)]),
      for (final t in tracks) ..._chunk('MTrk', t),
    ]);

/// Variable-length quantity.
List<int> _vlq(int v) {
  final out = [v & 0x7F];
  while ((v >>= 7) > 0) {
    out.insert(0, v & 0x7F | 0x80);
  }
  return out;
}

const _end = [0x00, 0xFF, 0x2F, 0x00];

List<int> _tempo(int bpm) {
  final micros = (60e6 / bpm).round();
  return [0x00, 0xFF, 0x51, 0x03, micros >> 16 & 0xFF, micros >> 8 & 0xFF, micros & 0xFF];
}

void main() {
  test('reads back what the writer wrote', () {
    const notes = [
      Note(pitch: 60, start: 0, duration: 1, velocity: 100),
      Note(pitch: 64, start: 1, duration: 0.5, velocity: 80),
      Note(pitch: 67, start: 1.5, duration: 2.25, velocity: 127),
      // A chord, and a note repeated with no gap.
      Note(pitch: 48, start: 4, duration: 1, velocity: 64),
      Note(pitch: 55, start: 4, duration: 1, velocity: 64),
      Note(pitch: 55, start: 5, duration: 1, velocity: 70),
    ];
    final file = writeMidiFile(
      notes: notes,
      bpm: 96,
      beatsPerBar: 3,
      beatUnit: 4,
      program: 4,
      title: 'Round trip',
    );
    final read = readMidiFile(file);

    expect(read.title, 'Round trip');
    expect(read.bpm, 96);
    expect(read.beatsPerBar, 3);
    expect(read.beatUnit, 4);
    expect(read.instrument, Instrument.epiano);
    expect(read.hasTempoChanges, isFalse);
    expect(read.drumNotesSkipped, 0);
    expect(read.notesMovedByOctaves, 0);
    expect(read.notes, hasLength(notes.length));
    final expected = sortedNotes(notes);
    for (var i = 0; i < expected.length; i++) {
      expect(read.notes[i].pitch, expected[i].pitch);
      expect(read.notes[i].velocity, expected[i].velocity);
      expect(read.notes[i].start, closeTo(expected[i].start, 1 / 480));
      expect(read.notes[i].duration, closeTo(expected[i].duration, 1 / 480));
    }
  });

  test('merges the tracks of a format 1 file, with tempo in its own track', () {
    final file = _file(
      tracks: [
        [..._tempo(72), 0x00, 0xFF, 0x58, 0x04, 6, 3, 24, 8, ..._end],
        [0x00, 0x90, 60, 90, ..._vlq(480), 0x80, 60, 0, ..._end],
        [..._vlq(240), 0x91, 72, 50, ..._vlq(240), 0x81, 72, 0, ..._end],
      ],
    );
    final read = readMidiFile(file);
    expect(read.bpm, 72);
    expect((read.beatsPerBar, read.beatUnit), (6, 8));
    expect(read.notes.map((n) => (n.pitch, n.start, n.duration, n.velocity)), [
      (60, 0.0, 1.0, 90),
      (72, 0.5, 0.5, 50),
    ]);
  });

  test('follows running status, and treats note-on with velocity 0 as note-off', () {
    // One status byte, then data pairs only: on 60, on 64, "off" 60, "off" 64.
    final track = [
      0x00, 0x90, 60, 100, //
      ..._vlq(120), 64, 100, //
      ..._vlq(120), 60, 0, //
      ..._vlq(240), 64, 0, //
      ..._end,
    ];
    final read = readMidiFile(_file(format: 0, division: 240, tracks: [track]));
    expect(read.notes.map((n) => (n.pitch, n.start, n.duration)), [(60, 0.0, 1.0), (64, 0.5, 1.5)]);
  });

  test('leaves out the percussion channel and says how many notes that was', () {
    final track = [
      0x00, 0x99, 36, 110, // kick, channel 10
      0x00, 0x90, 60, 100,
      ..._vlq(480), 0x89, 36, 0,
      0x00, 0x80, 60, 0,
      0x00, 0x99, 38, 110,
      ..._vlq(480), 0x89, 38, 0,
      ..._end,
    ];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.notes.map((n) => n.pitch), [60]);
    expect(read.drumNotesSkipped, 2);
  });

  test('moves notes outside C2 to C7 by whole octaves and counts them', () {
    final track = [
      0x00, 0x90, 21, 100, // A0, the lowest piano key
      0x00, 0x90, 108, 100, // C8, the highest
      0x00, 0x90, 60, 100,
      ..._vlq(480), 0x80, 21, 0,
      0x00, 0x80, 108, 0,
      0x00, 0x80, 60, 0,
      ..._end,
    ];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.notesMovedByOctaves, 2);
    // A0 becomes A2 (45), C8 becomes C7 (96); the note names are unchanged.
    expect(read.notes.map((n) => n.pitch).toSet(), {45, 60, 96});
    for (final n in read.notes) {
      expect(n.pitch, inInclusiveRange(kLowestPitch, kHighestPitch));
    }
  });

  test('keeps the first tempo and reports that there were others', () {
    final track = [
      ..._tempo(100),
      0x00,
      0x90,
      60,
      100,
      ..._vlq(480),
      0x80,
      60,
      0,
      ..._tempo(140),
      ..._end,
    ];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.bpm, 100);
    expect(read.hasTempoChanges, isTrue);
  });

  test('skips sysex, controllers, pitch bend, pressure and unknown chunks', () {
    final track = [
      0x00, 0xF0, 0x03, 0x7E, 0x7F, 0xF7, // sysex
      0x00, 0xB0, 7, 100, // volume controller
      0x00, 0xE0, 0, 64, // pitch bend
      0x00, 0xD0, 40, // channel pressure: one data byte
      0x00, 0xA0, 60, 30, // key pressure
      0x00, 0xC0, 89, // program: a synth pad
      0x00, 0x90, 62, 77,
      ..._vlq(960), 0x80, 62, 0,
      ..._end,
    ];
    final bytes = Uint8List.fromList([
      ..._chunk('MThd', [..._u16(1), ..._u16(1), ..._u16(480)]),
      ..._chunk('XFIH', [1, 2, 3, 4, 5]), // a chunk type the standard doesn't define
      ..._chunk('MTrk', track),
    ]);
    final read = readMidiFile(bytes);
    expect(read.notes.single.pitch, 62);
    expect(read.notes.single.velocity, 77);
    expect(read.notes.single.duration, 2.0);
    expect(read.instrument, Instrument.pad);
  });

  test('a note that is never released lasts to the end of its track', () {
    final track = [0x00, 0x90, 65, 100, ..._vlq(960), 0xFF, 0x2F, 0x00];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.notes.single.duration, 2.0);
  });

  test('the same pitch struck twice before a release pairs oldest first', () {
    final track = [
      0x00,
      0x90,
      60,
      100,
      ..._vlq(240),
      0x90,
      60,
      50,
      ..._vlq(240),
      0x80,
      60,
      0,
      ..._vlq(480),
      0x80,
      60,
      0,
      ..._end,
    ];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.notes.map((n) => (n.start, n.duration, n.velocity)), [
      (0.0, 1.0, 100),
      (0.5, 1.5, 50),
    ]);
  });

  test('defaults: 120 BPM, 4/4, piano, no title', () {
    final track = [0x00, 0x90, 60, 100, ..._vlq(480), 0x80, 60, 0, ..._end];
    final read = readMidiFile(_file(format: 0, tracks: [track]));
    expect(read.bpm, 120);
    expect((read.beatsPerBar, read.beatUnit), (4, 4));
    expect(read.instrument, Instrument.piano);
    expect(read.title, isNull);
  });

  test('a tempo outside what Melodia plays is brought into range', () {
    final track = [..._tempo(500), ..._end];
    expect(readMidiFile(_file(format: 0, tracks: [track])).bpm, 300);
  });

  group('refuses, with a message fit to show', () {
    void refuses(String name, Uint8List bytes, String part) {
      test(name, () {
        expect(
          () => readMidiFile(bytes),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(part))),
        );
      });
    }

    refuses('something that is not MIDI', Uint8List.fromList('RIFF....WAVEfmt '.codeUnits), 'not');
    refuses('an empty file', Uint8List(0), 'not a MIDI file');
    refuses('film-frame timing', _file(division: 0xE728, tracks: [_end]), 'film frames');
    refuses(
      'a file with no tracks',
      Uint8List.fromList(_chunk('MThd', [..._u16(0), ..._u16(0), ..._u16(480)])),
      'no tracks',
    );
    final whole = _file(
      format: 0,
      tracks: [
        [0x00, 0x90, 60, 100, ..._vlq(480), 0x80, 60, 0, ..._end],
      ],
    );
    refuses('a file cut off mid-track', Uint8List.sublistView(whole, 0, whole.length - 5), 'short');
    refuses(
      'data bytes with no status before them',
      _file(
        format: 0,
        tracks: [
          [0x00, 60, 100, ..._end],
        ],
      ),
      'damaged',
    );
  });

  test('refuses a file with more notes than the limit', () {
    final track = <int>[
      for (var i = 0; i < 6; i++) ...[0x00, 0x90, 60 + i, 100, ..._vlq(10), 0x80, 60 + i, 0],
      ..._end,
    ];
    expect(
      () => readMidiFile(_file(format: 0, tracks: [track]), maxNotes: 5),
      throwsFormatException,
    );
    expect(readMidiFile(_file(format: 0, tracks: [track]), maxNotes: 6).notes, hasLength(6));
  });

  test('never throws anything but FormatException on random bytes after a valid header', () {
    // A cheap fuzz: the reader is fed files chosen by the user.
    var seed = 12345;
    int next() => seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
    for (var round = 0; round < 400; round++) {
      final body = [for (var i = 0; i < 40 + next() % 80; i++) next() >> 8 & 0xFF];
      final bytes = _file(format: 0, tracks: [body]);
      try {
        final read = readMidiFile(bytes);
        for (final n in read.notes) {
          expect(n.pitch, inInclusiveRange(kLowestPitch, kHighestPitch));
          expect(n.duration, greaterThan(0));
          expect(n.start, greaterThanOrEqualTo(0));
          expect(n.velocity, inInclusiveRange(1, 127));
        }
      } on FormatException {
        // Fine: refused politely.
      }
    }
  });
}
