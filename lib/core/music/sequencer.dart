import 'dart:async';

import 'note.dart';

/// Receives what the [Sequencer] decides should sound.
///
/// Times are microseconds on the sequencer timeline, where 0 is the moment
/// playback (or the count-in, if there is one) begins. Events are handed over
/// a little ahead of time so an audio engine can place them exactly.
abstract interface class SequencerSink {
  void note(Note note, int atMicros, int durationMicros);

  void click({required bool accent, required int atMicros});
}

/// Plays a list of notes against a clock.
///
/// The old app compared every note's start with the current beat on a 50 ms
/// timer (`|start − now| < 0.05`), which skipped notes when a tick was late
/// and doubled them when two ticks landed in the window. This keeps the notes
/// sorted and walks them with a next-index pointer, so every note is emitted
/// exactly once however irregular the ticks are, and reads time from a
/// monotonic clock (a `Stopwatch` in the app) instead of counting ticks, so
/// it cannot drift.
///
/// It has no timer of its own: call [tick] regularly (the app does so every
/// few milliseconds; tests call it by hand with a fake clock).
class Sequencer {
  Sequencer({
    required Iterable<Note> notes,
    required double bpm,
    required this.sink,
    required int Function() clockMicros,
    this.startBeat = 0,
    double? endBeat,
    this.countInBeats = 0,
    this.metronome = false,
    this.beatsPerBar = 4,
    this.lookaheadMicros = 120000,
    this.leadInMicros = 60000,
  }) : assert(bpm > 0),
       assert(beatsPerBar > 0),
       _clock = clockMicros,
       _microsPerBeat = 60e6 / bpm,
       _notes = [
         for (final n in sortedNotes(notes))
           if (n.start >= startBeat && (endBeat == null || n.start < endBeat)) n,
       ],
       endBeat = endBeat ?? _defaultEnd(notes, startBeat) {
    _nextClickBeat = metronome || countInBeats > 0
        ? (startBeat - countInBeats).ceilToDouble()
        : double.infinity;
  }

  static double _defaultEnd(Iterable<Note> notes, double startBeat) {
    final length = notesLength(notes);
    return length > startBeat ? length : startBeat;
  }

  final SequencerSink sink;
  final int Function() _clock;
  final double _microsPerBeat;
  final List<Note> _notes;

  /// Beat playback starts from (after any count-in).
  final double startBeat;

  /// Beat at which playback finishes on its own. `double.infinity` keeps it
  /// running until [stop], which is what recording uses.
  final double endBeat;

  /// Metronome beats played before [startBeat].
  final int countInBeats;

  /// Whether to click on every beat after the count-in as well.
  final bool metronome;

  /// Beats per bar, for the accent on beat 1.
  final int beatsPerBar;

  /// How far ahead of the clock events are handed to the sink.
  final int lookaheadMicros;

  /// Gap between [start] and timeline zero, so the very first events are
  /// still in the future when they reach the audio engine.
  final int leadInMicros;

  int _next = 0;
  double _nextClickBeat = double.infinity;
  int? _startClock;
  bool _finished = false;
  final Completer<bool> _done = Completer<bool>();

  /// Completes with `true` when playback reaches [endBeat], or `false` when
  /// it is stopped early.
  Future<bool> get done => _done.future;

  bool get isRunning => _startClock != null && !_finished;

  bool get isFinished => _finished;

  /// Number of notes handed to the sink so far.
  int get notesEmitted => _next;

  double get _firstBeat => startBeat - countInBeats;

  /// Microseconds since timeline zero. Negative during the lead-in.
  int get positionMicros {
    final start = _startClock;
    if (start == null) return 0;
    return _clock() - start - leadInMicros;
  }

  /// Current position in beats. Negative during a count-in from beat 0.
  double get positionBeats {
    if (_startClock == null) return _firstBeat;
    final beat = _firstBeat + positionMicros / _microsPerBeat;
    return beat > endBeat ? endBeat : beat;
  }

  int _microsAtBeat(double beat) => ((beat - _firstBeat) * _microsPerBeat).round();

  void start() {
    if (_startClock != null) return;
    _startClock = _clock();
    tick();
  }

  /// Hands over everything due within the lookahead window. Returns `true`
  /// while playback is still running.
  bool tick() {
    if (_startClock == null || _finished) return false;
    final now = positionMicros;
    final horizon = now + lookaheadMicros;

    while (_nextClickBeat < endBeat) {
      final at = _microsAtBeat(_nextClickBeat);
      if (at > horizon) break;
      final inCountIn = _nextClickBeat < startBeat;
      if (inCountIn || metronome) {
        final index = (_nextClickBeat - _firstBeat).round();
        final accent = inCountIn
            ? index % beatsPerBar == 0
            : _nextClickBeat.round() % beatsPerBar == 0;
        sink.click(accent: accent, atMicros: at);
      }
      _nextClickBeat += 1;
      if (!metronome && _nextClickBeat >= startBeat) {
        _nextClickBeat = double.infinity;
      }
    }

    while (_next < _notes.length) {
      final note = _notes[_next];
      final at = _microsAtBeat(note.start);
      if (at > horizon) break;
      sink.note(note, at, (note.duration * _microsPerBeat).round());
      _next++;
    }

    if (endBeat.isFinite && now >= _microsAtBeat(endBeat)) {
      _finish(true);
      return false;
    }
    return true;
  }

  /// Stops early. [done] completes with `false`.
  void stop() => _finish(false);

  void _finish(bool completed) {
    if (_finished) return;
    _finished = true;
    if (!_done.isCompleted) _done.complete(completed);
  }
}
