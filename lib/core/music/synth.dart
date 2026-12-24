import 'dart:math' as math;
import 'dart:typed_data';

import 'instrument.dart';
import 'pitch.dart';

/// Offline renderings of the three instruments, used for WAV export.
///
/// These mirror tool/gen_samples.py, which produces the bundled MP3 samples
/// from the same recipes. MP3 can't be decoded in pure Dart, so export
/// re-renders each note instead of mixing the asset files. Change the two
/// together.
class SynthSample {
  const SynthSample(this.samples, this.sampleRate);

  final Float32List samples;
  final int sampleRate;
}

SynthSample renderInstrumentSample(Instrument instrument, int pitch) =>
    switch (instrument) {
      Instrument.piano => _piano(pitch),
      Instrument.epiano => _epiano(pitch),
      Instrument.pad => _pad(pitch),
    };

const double _twoPi = 2 * math.pi;

/// Piecewise-linear interpolation, clamped at the ends (numpy.interp).
double _lerp(num x, List<double> xs, List<double> ys) {
  if (x <= xs.first) return ys.first;
  if (x >= xs.last) return ys.last;
  for (var i = 1; i < xs.length; i++) {
    if (x <= xs[i]) {
      final t = (x - xs[i - 1]) / (xs[i] - xs[i - 1]);
      return ys[i - 1] + (ys[i] - ys[i - 1]) * t;
    }
  }
  return ys.last;
}

/// Adds `amp · e^(−t/tau) · sin(2π f t + phase)` to [out] with a two-term
/// recurrence, which is far cheaper than calling sin() per sample.
/// Pass `tau = infinity` for an undamped partial.
void _addPartial(
  Float64List out,
  int sampleRate,
  double amp,
  double freq,
  double tau, {
  double phase = 0,
}) {
  final w = _twoPi * freq / sampleRate;
  final r = tau.isInfinite ? 1.0 : math.exp(-1.0 / (tau * sampleRate));
  final k1 = 2 * r * math.cos(w);
  final k2 = r * r;
  // y[n] = k1·y[n−1] − k2·y[n−2], seeded from the closed form.
  var y2 = amp * math.sin(phase - 2 * w) / (r * r);
  var y1 = amp * math.sin(phase - w) / r;
  for (var n = 0; n < out.length; n++) {
    final y = k1 * y1 - k2 * y2;
    out[n] += y;
    y2 = y1;
    y1 = y;
  }
}

Float32List _finish(Float64List y, int sampleRate, double level, double fadeSeconds) {
  var peak = 0.0;
  for (final v in y) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  final scale = peak > 0 ? level / peak : 0.0;
  final fade = math.min(y.length, (fadeSeconds * sampleRate).round());
  final out = Float32List(y.length);
  for (var n = 0; n < y.length; n++) {
    var v = y[n] * scale;
    final fromEnd = y.length - 1 - n;
    if (fromEnd < fade) v *= fromEnd / fade;
    out[n] = v;
  }
  return out;
}

SynthSample _piano(int m) {
  const sr = 44100;
  final f0 = pitchFrequency(m);
  final dur = _lerp(m, [36, 60, 84, 96], [4.0, 3.2, 2.0, 1.5]);
  final inharm = 0.0004 * math.pow(2.0, (m - 60) / 12.0 * 1.3);
  final tau0 = _lerp(m, [36, 60, 84, 96], [2.6, 1.5, 0.7, 0.45]);
  final rolloff = _lerp(m, [36, 60, 96], [1.05, 1.25, 1.6]);
  final cutoff = _lerp(m, [36, 60, 96], [3200, 5200, 9000]);
  final detune = _lerp(m, [36, 60, 96], [0.25, 0.7, 1.2]);
  final y = Float64List((dur * sr).floor());

  for (var n = 1; n < 49; n++) {
    final fn = n * f0 * math.sqrt((1 + inharm * n * n) / (1 + inharm));
    if (fn > 0.42 * sr) break;
    var amp = math.sin(math.pi * n * 0.117).abs() / math.pow(n, rolloff);
    amp /= 1 + math.pow(fn / cutoff, 2);
    final tau = tau0 / (1 + 0.18 * (n - 1));
    for (final cents in [-detune, detune]) {
      final f = fn * math.pow(2.0, cents / 1200.0);
      _addPartial(y, sr, 0.5 * amp * 0.75, f, tau);
      _addPartial(y, sr, 0.5 * amp * 0.25, f, 4 * tau);
    }
  }

  var peak = 0.0;
  for (var n = 0; n < y.length; n++) {
    y[n] *= 1 - math.exp(-(n / sr) / 0.0015);
    final a = y[n].abs();
    if (a > peak) peak = a;
  }

  // Hammer thump: a short low-passed noise burst.
  final rng = math.Random(m);
  final a = math.exp(-_twoPi * 2500.0 / sr);
  var acc = 0.0;
  final burst = math.min(y.length, (0.08 * sr).round());
  for (var n = 0; n < burst; n++) {
    // Sum of uniforms approximates the generator's Gaussian noise.
    final noise = (rng.nextDouble() + rng.nextDouble() + rng.nextDouble() - 1.5) * 2;
    acc = (1 - a) * noise + a * acc;
    y[n] += 0.03 * peak * acc * math.exp(-(n / sr) / 0.012);
  }

  final gain = _lerp(m, [36, 60, 96], [1.0, 0.9, 0.7]);
  return SynthSample(_finish(y, sr, 0.85 * gain, 0.05), sr);
}

int _tineRatio(double f0) {
  for (final r in const [14, 7, 4, 3, 2]) {
    if (r * f0 < 8000) return r;
  }
  return 2;
}

SynthSample _epiano(int m) {
  const sr = 44100;
  final f0 = pitchFrequency(m);
  final dur = _lerp(m, [36, 60, 96], [3.2, 2.8, 1.8]);
  final tau = _lerp(m, [36, 60, 96], [1.9, 1.4, 0.7]);
  final index0 = _lerp(m, [36, 60, 96], [2.2, 1.6, 0.8]);
  final ratio = _tineRatio(f0);
  final y = Float64List((dur * sr).floor());
  for (var n = 0; n < y.length; n++) {
    final t = n / sr;
    final phase = _twoPi * f0 * t;
    final index = index0 * math.exp(-t / 0.35) + 0.25;
    final body = math.sin(phase + index * math.sin(phase));
    final tine = 0.18 * math.exp(-t / 0.12) * math.sin(ratio * phase);
    var v = body * math.exp(-t / tau) + tine;
    v *= 1 - math.exp(-t / 0.002);
    v *= 1 + 0.08 * math.sin(_twoPi * 4.8 * t);
    y[n] = v;
  }
  final gain = _lerp(m, [36, 60, 96], [1.0, 0.9, 0.7]);
  return SynthSample(_finish(y, sr, 0.85 * gain, 0.05), sr);
}

const _golden = 0.6180339887498949;
const _padVoices = [(-9.0, 0.8), (0.0, 1.0), (9.0, 0.8)]; // (cents, gain)

SynthSample _pad(int m) {
  const sr = 22050;
  final f0 = pitchFrequency(m);
  const dur = 5.0;
  final cutoff = _lerp(m, [36, 60, 96], [900, 1600, 3200]);
  final y = Float64List((dur * sr).floor());
  for (var v = 0; v < _padVoices.length; v++) {
    final (cents, vgain) = _padVoices[v];
    final fv = f0 * math.pow(2.0, cents / 1200.0);
    for (var n = 1; n < 41; n++) {
      final fn = n * fv;
      if (fn > 0.42 * sr || fn > 3 * cutoff) break;
      final amp = vgain / n / math.sqrt(1 + math.pow(fn / cutoff, 4));
      final phase = _twoPi * ((_golden * (n * 7 + v * 13 + m * 3)) % 1.0);
      _addPartial(y, sr, amp, fn, double.infinity, phase: phase);
    }
  }
  for (var n = 0; n < y.length; n++) {
    final t = n / sr;
    y[n] *= (1 - math.exp(-t / 0.06)) *
        math.exp(-t / 7.0) *
        (1 + 0.05 * math.sin(_twoPi * 0.4 * t));
  }
  final gain = _lerp(m, [36, 60, 96], [0.9, 0.8, 0.6]);
  return SynthSample(_finish(y, sr, 0.85 * gain, 0.6), sr);
}
