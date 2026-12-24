import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/midi_writer.dart';
import 'package:melodia/core/music/note.dart';

/// A minimal Standard MIDI File reader, enough to check what the writer
/// produced by reading it back.
class _Midi {
  _Midi(Uint8List bytes) : _b = ByteData.sublistView(bytes) {
    expect(ascii.decode(bytes.sublist(0, 4)), 'MThd');
    expect(_b.getUint32(4), 6);
    format = _b.getUint16(8);
    tracks = _b.getUint16(10);
    division = _b.getUint16(12);
    expect(ascii.decode(bytes.sublist(14, 18)), 'MTrk');
    final length = _b.getUint32(18);
    expect(22 + length, bytes.length, reason: 'track length covers the rest of the file');
    var i = 22, tick = 0;
    while (i < bytes.length) {
      var delta = 0;
      while (true) {
        final byte = bytes[i++];
        delta = (delta << 7) | (byte & 0x7F);
        if (byte & 0x80 == 0) break;
      }
      tick += delta;
      final status = bytes[i++];
      if (status == 0xFF) {
        final type = bytes[i++];
        final len = bytes[i++];
        events.add((tick: tick, kind: 'meta', a: type, b: 0, data: bytes.sublist(i, i + len)));
        i += len;
      } else if (status & 0xF0 == 0xC0) {
        events.add((tick: tick, kind: 'program', a: bytes[i++], b: 0, data: Uint8List(0)));
      } else {
        final kind = status & 0xF0 == 0x90 ? 'on' : 'off';
        events.add((tick: tick, kind: kind, a: bytes[i], b: bytes[i + 1], data: Uint8List(0)));
        i += 2;
      }
    }
  }

  final ByteData _b;
  late final int format, tracks, division;
  final events = <({int tick, String kind, int a, int b, Uint8List data})>[];

  Uint8List meta(int type) => events.firstWhere((e) => e.kind == 'meta' && e.a == type).data;
}

void main() {
  const notes = [
    Note(pitch: 60, start: 0, duration: 1, velocity: 100),
    Note(pitch: 64, start: 1, duration: 0.5, velocity: 90),
    Note(pitch: 67, start: 1.5, duration: 2.5, velocity: 80),
  ];

  test('writes a valid format-0 header', () {
    final midi = _Midi(writeMidiFile(notes: notes, bpm: 120));
    expect(midi.format, 0);
    expect(midi.tracks, 1);
    expect(midi.division, 480);
  });

  test('tempo, time signature, title and program are written', () {
    final midi = _Midi(
      writeMidiFile(
        notes: notes,
        bpm: 90,
        beatsPerBar: 6,
        beatUnit: 8,
        program: 4,
        title: 'Sunrise Étude',
      ),
    );
    final tempo = midi.meta(0x51);
    final micros = (tempo[0] << 16) | (tempo[1] << 8) | tempo[2];
    expect(micros, 666667, reason: '60 000 000 / 90 bpm');
    expect(midi.meta(0x58), [6, 3, 24, 8], reason: '6/8: denominator stored as log2');
    expect(utf8.decode(midi.meta(0x03)), 'Sunrise Étude');
    expect(midi.events.firstWhere((e) => e.kind == 'program').a, 4);
  });

  test('note on and off land on the right ticks with the right data', () {
    final midi = _Midi(writeMidiFile(notes: notes, bpm: 120));
    final ons = midi.events.where((e) => e.kind == 'on').toList();
    final offs = midi.events.where((e) => e.kind == 'off').toList();
    expect(ons.map((e) => (e.tick, e.a, e.b)), [(0, 60, 100), (480, 64, 90), (720, 67, 80)]);
    expect(offs.map((e) => (e.tick, e.a)), [(480, 60), (720, 64), (1920, 67)]);
  });

  test('a repeated note is released before it is struck again', () {
    final midi = _Midi(
      writeMidiFile(
        notes: const [
          Note(pitch: 60, start: 0, duration: 1),
          Note(pitch: 60, start: 1, duration: 1),
        ],
        bpm: 120,
      ),
    );
    final at480 = midi.events.where((e) => e.tick == 480).map((e) => e.kind).toList();
    expect(at480, ['off', 'on']);
  });

  test('ends with end-of-track and events are in time order', () {
    final midi = _Midi(writeMidiFile(notes: notes.reversed, bpm: 120));
    expect(midi.events.last.kind, 'meta');
    expect(midi.events.last.a, 0x2F);
    final ticks = midi.events.map((e) => e.tick).toList();
    expect(ticks, [...ticks]..sort());
  });

  test('long gaps use multi-byte delta times', () {
    final midi = _Midi(
      writeMidiFile(
        notes: const [
          Note(pitch: 60, start: 0, duration: 0.25),
          Note(pitch: 72, start: 100, duration: 1),
        ],
        bpm: 120,
      ),
    );
    expect(midi.events.where((e) => e.kind == 'on').last.tick, 48000);
  });

  test('an empty composition still produces a readable file', () {
    final midi = _Midi(writeMidiFile(notes: const [], bpm: 120));
    expect(midi.events.where((e) => e.kind == 'on'), isEmpty);
    expect(midi.events.last.a, 0x2F);
  });

  test('pitch and velocity are clamped into MIDI range', () {
    final midi = _Midi(
      writeMidiFile(
        notes: const [Note(pitch: 200, start: 0, duration: 1, velocity: 300)],
        bpm: 120,
      ),
    );
    final on = midi.events.firstWhere((e) => e.kind == 'on');
    expect(on.a, 127);
    expect(on.b, 127);
  });
}
