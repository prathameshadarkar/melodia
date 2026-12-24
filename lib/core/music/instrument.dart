/// The three built-in instruments. All are synthesized: the samples under
/// assets/sounds/ come from tool/gen_samples.py, and lib/core/music/synth.dart
/// renders the same recipes offline for WAV export.
enum Instrument {
  piano(
    id: 'piano',
    label: 'Piano',
    description: 'Bright additive piano with a natural decay',
    gmProgram: 0,
    releaseMs: 180,
    gain: 1.0,
  ),
  epiano(
    id: 'epiano',
    label: 'Electric piano',
    description: 'Warm FM tines with a gentle tremolo',
    gmProgram: 4,
    releaseMs: 220,
    gain: 0.9,
  ),
  pad(
    id: 'pad',
    label: 'Synth pad',
    description: 'Slow, wide detuned pad for held chords',
    gmProgram: 89,
    releaseMs: 450,
    gain: 1.25,
  );

  const Instrument({
    required this.id,
    required this.label,
    required this.description,
    required this.gmProgram,
    required this.releaseMs,
    required this.gain,
  });

  /// Folder name under assets/sounds/ and the value stored in the database.
  final String id;
  final String label;
  final String description;

  /// General MIDI program used for MIDI export (0-based).
  final int gmProgram;

  /// Fade-out applied when a key is released.
  final int releaseMs;

  /// Level trim so the instruments sit at a similar loudness.
  final double gain;

  static Instrument byId(String? id) =>
      values.firstWhere((i) => i.id == id, orElse: () => Instrument.piano);
}

/// Headroom applied to every note, so a chord of several notes still fits
/// under full scale instead of leaning on the mixer's clipper.
const double kVoiceHeadroom = 0.7;

/// Maps MIDI velocity (1..127) to a linear gain. Shared by the live engine
/// and the offline renderer so exports match what you hear.
double velocityGain(int velocity) {
  final v = velocity.clamp(1, 127) / 127.0;
  return 0.25 + 0.75 * v * v;
}

/// The gain of one note of [instrument] struck at [velocity].
double noteGain(Instrument instrument, int velocity) =>
    velocityGain(velocity) * instrument.gain * kVoiceHeadroom;
