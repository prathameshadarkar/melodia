import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/music/pitch.dart';
import 'package:melodia/core/music/synth.dart';
import 'package:melodia/core/music/theory.dart';
import 'package:melodia/core/music/wav_renderer.dart';

void main() {
  group('pitch', () {
    test('names and octaves', () {
      expect(pitchName(60), 'C4');
      expect(pitchName(61), 'C#4');
      expect(pitchName(36), 'C2');
      expect(pitchName(96), 'C7');
      expect(pitchSpoken(61), 'C sharp 4');
      expect(pitchSpoken(69), 'A 4');
    });

    test('sample file stems never contain #', () {
      for (var p = kLowestPitch; p <= kHighestPitch; p++) {
        expect(sampleStem(p), isNot(contains('#')));
      }
      expect(sampleStem(61), 'Cs4');
      expect(sampleStem(70), 'As4');
      expect(sampleStem(60), 'C4');
    });

    test('legacy spelling converts to MIDI numbers', () {
      expect(pitchFromLegacy('C', 4), 60);
      expect(pitchFromLegacy('C#', 4), 61);
      expect(pitchFromLegacy('A#', 3), 58);
      expect(pitchFromLegacy('B', 5), 83);
      expect(pitchFromLegacy('Db', 4), 61);
      expect(pitchFromLegacy('c', 4), 60);
      expect(pitchFromLegacy('H', 4), isNull);
      expect(pitchFromLegacy('C', null), isNull);
      expect(pitchFromLegacy(7, 4), isNull);
    });

    test('frequency', () {
      expect(pitchFrequency(69), closeTo(440, 1e-9));
      expect(pitchFrequency(60), closeTo(261.6256, 1e-3));
      expect(pitchFrequency(81), closeTo(880, 1e-9));
    });
  });

  group('note json', () {
    test('round-trips and drops malformed entries', () {
      const notes = [
        Note(pitch: 60, start: 0, duration: 0.5),
        Note(pitch: 73, start: 1.25, duration: 2, velocity: 64),
      ];
      expect(decodeNotes(encodeNotes(notes)), notes);
      expect(decodeNotes('[{"p":60,"s":0,"d":1},{"p":"x"},{"p":61,"s":-1,"d":1},7]').length, 1);
      expect(decodeNotes('not json'), isEmpty);
      expect(decodeNotes(null), isEmpty);
    });
  });

  group('theory', () {
    test('C major scale and its chords', () {
      expect(ScaleType.major.pitchClasses(0), {0, 2, 4, 5, 7, 9, 11});
      final chords = diatonicChords(0, ScaleType.major);
      expect(chords.map((c) => c.symbol), ['C', 'Dm', 'Em', 'F', 'G', 'Am', 'Bdim']);
      expect(chords.map((c) => c.roman), ['I', 'ii', 'iii', 'IV', 'V', 'vi', 'vii°']);
    });

    test('A minor chords and sevenths in G major', () {
      expect(diatonicChords(9, ScaleType.minor).map((c) => c.symbol), [
        'Am',
        'Bdim',
        'C',
        'Dm',
        'Em',
        'F',
        'G',
      ]);
      expect(diatonicChords(7, ScaleType.major, sevenths: true).map((c) => c.symbol), [
        'Gmaj7',
        'Am7',
        'Bm7',
        'Cmaj7',
        'D7',
        'Em7',
        'F#m7♭5',
      ]);
    });

    test('pentatonic scales have no diatonic chords', () {
      expect(diatonicChords(0, ScaleType.minorPentatonic), isEmpty);
    });

    test('chord notes stay inside the sampled range', () {
      const chord = Chord(11, ChordType.major7);
      final notes = chord.notes(start: 4, duration: 4, octave: 6);
      expect(notes.length, 4);
      expect(notes.every((n) => n.pitch <= kHighestPitch && n.start == 4), isTrue);
    });
  });

  group('synth and wav', () {
    test('every instrument renders a non-silent, unclipped sample', () {
      for (final instrument in Instrument.values) {
        final s = renderInstrumentSample(instrument, 69);
        var peak = 0.0;
        for (final v in s.samples) {
          if (v.abs() > peak) peak = v.abs();
        }
        expect(peak, greaterThan(0.3), reason: instrument.id);
        expect(peak, lessThanOrEqualTo(1.0), reason: instrument.id);
        expect(s.samples.last.abs(), lessThan(0.01), reason: 'fades to silence');
      }
    });

    test('piano sample has its energy at the fundamental', () {
      // Goertzel: compare energy at 440 Hz with energy a semitone away.
      final s = renderInstrumentSample(Instrument.piano, 69);
      double power(double hz) {
        final n = s.sampleRate ~/ 2;
        final w = 2 * math.pi * hz / s.sampleRate;
        var re = 0.0, im = 0.0;
        for (var i = 0; i < n; i++) {
          final v = s.samples[4410 + i];
          re += v * math.cos(w * i);
          im += v * math.sin(w * i);
        }
        return re * re + im * im;
      }

      expect(power(440), greaterThan(power(466.16) * 50));
      expect(power(440), greaterThan(power(415.30) * 50));
    });

    SynthSample ramp(Instrument i, int pitch) =>
        SynthSample(Float32List.fromList(List.filled(44100, 0.5)), 44100);

    test('mix places each note at its time and fades it on release', () {
      final out = mixNotes(
        notes: const [Note(pitch: 60, start: 1, duration: 1, velocity: 127)],
        bpm: 60,
        instrument: Instrument.piano,
        sampleFor: ramp,
        tailSeconds: 0,
      );
      expect(out[44099], 0, reason: 'silent before the note starts');
      // The test sample is a constant 0.5, scaled by the note's gain.
      expect(out[44100 + 100], closeTo(0.5 * noteGain(Instrument.piano, 127), 1e-6));
      // The 1 s test sample has run out by the time the note is released.
      expect(out.length, greaterThanOrEqualTo(2 * 44100));
    });

    test('a short note is cut off with a release fade, not a click', () {
      final out = mixNotes(
        notes: const [Note(pitch: 60, start: 0, duration: 0.25, velocity: 127)],
        bpm: 60,
        instrument: Instrument.piano,
        sampleFor: ramp,
        tailSeconds: 0,
      );
      final held = (0.25 * 44100).round();
      final release = (Instrument.piano.releaseMs / 1000 * 44100).round();
      final level = 0.5 * noteGain(Instrument.piano, 127);
      expect(out[held - 1], closeTo(level, 1e-6));
      expect(out[held + release ~/ 2], closeTo(level / 2, 0.01), reason: 'half-way down the fade');
      expect(out.length, held + release, reason: 'ends when the fade does');
      expect(out.last.abs(), lessThan(0.001));
    });

    test('loud chords are scaled down instead of clipping', () {
      final out = mixNotes(
        notes: [
          for (var i = 0; i < 6; i++) Note(pitch: 60 + i, start: 0, duration: 1, velocity: 127),
        ],
        bpm: 60,
        instrument: Instrument.piano,
        sampleFor: ramp,
      );
      var peak = 0.0;
      for (final v in out) {
        if (v.abs() > peak) peak = v.abs();
      }
      expect(peak, closeTo(0.98, 1e-3));
    });

    test('wav header describes 16-bit mono PCM of the right length', () {
      final wav = encodeWav(Float32List.fromList([0, 0.5, -0.5, 1, -1]), sampleRate: 22050);
      final b = ByteData.sublistView(wav);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(b.getUint32(4, Endian.little), wav.length - 8);
      expect(b.getUint16(20, Endian.little), 1);
      expect(b.getUint16(22, Endian.little), 1);
      expect(b.getUint32(24, Endian.little), 22050);
      expect(b.getUint16(34, Endian.little), 16);
      expect(b.getUint32(40, Endian.little), 10);
      expect(b.getInt16(44 + 2, Endian.little), 16384);
      expect(b.getInt16(44 + 6, Endian.little), 32767);
      expect(b.getInt16(44 + 8, Endian.little), -32767);
    });
  });
}
