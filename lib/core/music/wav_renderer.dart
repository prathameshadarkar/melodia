import 'dart:math' as math;
import 'dart:typed_data';

import 'instrument.dart';
import 'note.dart';
import 'synth.dart';

/// Renders [notes] to mono floating-point audio by mixing one synthesized
/// sample per note, the same way the live engine does: each note plays its
/// instrument sample from the start, and is faded out over the instrument's
/// release time when the note ends.
///
/// [sampleFor] lets tests supply a cheap sample instead of the real synth.
Float32List mixNotes({
  required Iterable<Note> notes,
  required double bpm,
  required Instrument instrument,
  int sampleRate = 44100,
  double tailSeconds = 0.3,
  SynthSample Function(Instrument instrument, int pitch)? sampleFor,
}) {
  assert(bpm > 0);
  final render = sampleFor ?? renderInstrumentSample;
  final secondsPerBeat = 60.0 / bpm;
  final release = instrument.releaseMs / 1000.0;
  final list = sortedNotes(notes);
  final lengthSeconds = notesLength(list) * secondsPerBeat + release + tailSeconds;
  final out = Float32List((lengthSeconds * sampleRate).ceil());
  final cache = <int, SynthSample>{};

  for (final note in list) {
    final sample = cache.putIfAbsent(note.pitch, () => render(instrument, note.pitch));
    final src = sample.samples;
    final step = sample.sampleRate / sampleRate; // source frames per output frame
    final gain = velocityGain(note.velocity) * instrument.gain;
    final startFrame = (note.start * secondsPerBeat * sampleRate).round();
    final heldFrames = (note.duration * secondsPerBeat * sampleRate).round();
    final releaseFrames = math.max(1, (release * sampleRate).round());
    final total = heldFrames + releaseFrames;
    for (var i = 0; i < total; i++) {
      final o = startFrame + i;
      if (o >= out.length) break;
      final pos = i * step;
      final j = pos.floor();
      if (j + 1 >= src.length) break; // sample has rung out
      final frac = pos - j;
      var v = src[j] + (src[j + 1] - src[j]) * frac;
      if (i >= heldFrames) v *= 1 - (i - heldFrames) / releaseFrames;
      out[o] += v * gain;
    }
  }

  // Chords can sum past full scale; bring the whole mix down rather than clip.
  var peak = 0.0;
  for (final v in out) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  if (peak > 0.98) {
    final scale = 0.98 / peak;
    for (var i = 0; i < out.length; i++) {
      out[i] *= scale;
    }
  }
  return out;
}

/// Wraps mono float samples in a 16-bit PCM WAV file.
Uint8List encodeWav(Float32List samples, {int sampleRate = 44100}) {
  final dataBytes = samples.length * 2;
  final bytes = ByteData(44 + dataBytes);
  void tag(int offset, String s) {
    for (var i = 0; i < 4; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // fmt chunk size
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  bytes.setUint16(32, 2, Endian.little); // block align
  bytes.setUint16(34, 16, Endian.little); // bits per sample
  tag(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes.buffer.asUint8List();
}

/// Arguments for [renderWavFile], bundled so it can run in an isolate.
class WavRenderJob {
  const WavRenderJob({
    required this.notes,
    required this.bpm,
    required this.instrument,
    this.sampleRate = 44100,
  });

  final List<Note> notes;
  final double bpm;
  final Instrument instrument;
  final int sampleRate;
}

/// Top-level so it can be handed to `compute`.
Uint8List renderWavFile(WavRenderJob job) => encodeWav(
  mixNotes(
    notes: job.notes,
    bpm: job.bpm,
    instrument: job.instrument,
    sampleRate: job.sampleRate,
  ),
  sampleRate: job.sampleRate,
);
