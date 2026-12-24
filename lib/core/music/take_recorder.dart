import 'note.dart';

/// Turns key presses and releases into notes.
///
/// The old app stamped every note with an accumulated timer count and a fixed
/// length of half a beat. Here the caller passes the beat read from a
/// `Stopwatch`-driven clock at both press and release, so starts don't drift
/// and each note is as long as the key was held.
class TakeRecorder {
  TakeRecorder({this.minDuration = 0.05});

  /// Shortest note kept, in beats. A quick tap still makes a sound.
  final double minDuration;

  final Map<int, ({double start, int velocity})> _held = {};
  final List<Note> _notes = [];

  bool get isEmpty => _notes.isEmpty && _held.isEmpty;

  int get noteCount => _notes.length + _held.length;

  /// Pitches currently held down.
  Iterable<int> get heldPitches => _held.keys;

  void press(int pitch, double beat, {int velocity = 100}) {
    // A second press of a key that never got its release closes the first.
    if (_held.containsKey(pitch)) release(pitch, beat);
    _held[pitch] = (start: beat, velocity: velocity);
  }

  void release(int pitch, double beat) {
    final held = _held.remove(pitch);
    if (held == null) return;
    _add(pitch, held.start, beat, held.velocity);
  }

  /// Notes captured so far, including keys still held (closed at [beat]).
  /// Does not change the recorder, so it can be used for a live preview.
  List<Note> snapshot(double beat) {
    final out = List<Note>.of(_notes);
    _held.forEach((pitch, held) {
      final note = _make(pitch, held.start, beat, held.velocity);
      if (note != null) out.add(note);
    });
    return sortedNotes(out);
  }

  /// Ends the take: releases anything still held and returns the notes.
  List<Note> finish(double beat) {
    for (final pitch in _held.keys.toList()) {
      release(pitch, beat);
    }
    final out = sortedNotes(_notes);
    _notes.clear();
    return out;
  }

  void _add(int pitch, double start, double end, int velocity) {
    final note = _make(pitch, start, end, velocity);
    if (note != null) _notes.add(note);
  }

  Note? _make(int pitch, double start, double end, int velocity) {
    // Presses during the count-in: keep the part that reaches past beat 0
    // (an early downbeat), drop the rest.
    if (end <= 0) return null;
    if (start < 0) start = 0;
    var duration = end - start;
    if (duration < minDuration) duration = minDuration;
    return Note(
      pitch: pitch,
      start: start,
      duration: duration,
      velocity: velocity.clamp(1, 127),
    );
  }
}
