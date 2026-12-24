import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../music/instrument.dart';
import '../music/note.dart';
import '../music/sequencer.dart';
import 'audio_engine.dart';

/// Plays note lists through the [AudioEngine] and reports where playback is.
///
/// One transport serves the whole app, so starting playback anywhere stops
/// whatever was playing before. Listeners are told when playback starts and
/// stops; read [positionBeats] from a `Ticker` for a smooth playhead.
class Transport extends ChangeNotifier implements SequencerSink {
  Transport(
    this.engine, {
    int Function()? clockMicros,
    this.tickInterval = const Duration(milliseconds: 8),
  }) {
    if (clockMicros == null) {
      final stopwatch = Stopwatch()..start();
      _clock = () => stopwatch.elapsedMicroseconds;
    } else {
      _clock = clockMicros;
    }
  }

  final AudioEngine engine;
  final Duration tickInterval;
  late final int Function() _clock;

  Sequencer? _sequencer;
  Timer? _timer;
  Duration _engineZero = Duration.zero;
  String? _playingId;
  List<Note> _notes = const [];
  int _generation = 0;

  /// Id passed to [play] for what is currently playing, or null.
  String? get playingId => _playingId;

  bool get isPlaying => _sequencer != null;

  bool isPlayingId(String id) => _playingId == id;

  /// Notes of the current playback, sorted.
  List<Note> get notes => _notes;

  /// Current position in beats; negative during a count-in.
  double get positionBeats => _sequencer?.positionBeats ?? 0;

  /// Starts playback, replacing anything already playing.
  ///
  /// The returned future completes when playback ends: `true` if it reached
  /// the end, `false` if it was stopped (by [stop] or by another [play]).
  /// The original app's `playComposition` returned immediately, so its Play
  /// button flipped back to idle the moment it was pressed.
  Future<bool> play({
    required String id,
    required Iterable<Note> notes,
    required double bpm,
    Instrument? instrument,
    double startBeat = 0,
    double? endBeat,
    int countInBeats = 0,
    bool metronome = false,
    int beatsPerBar = 4,
  }) async {
    stop();
    final generation = ++_generation;
    if (instrument != null && instrument != engine.instrument) {
      try {
        await engine.useInstrument(instrument);
      } catch (_) {
        return false;
      }
      // Stopped, or another play started, while the samples were loading.
      if (generation != _generation) return false;
    }

    final sequencer = Sequencer(
      notes: notes,
      bpm: bpm,
      sink: this,
      clockMicros: _clock,
      startBeat: startBeat,
      endBeat: endBeat,
      countInBeats: countInBeats,
      metronome: metronome,
      beatsPerBar: beatsPerBar,
    );
    _sequencer = sequencer;
    _playingId = id;
    _notes = sortedNotes(notes);
    // Timeline zero on the engine clock; the sequencer's lead-in keeps the
    // first events in the future.
    _engineZero = engine.now + Duration(microseconds: sequencer.leadInMicros);
    sequencer.start();
    _timer = Timer.periodic(tickInterval, (_) {
      if (!sequencer.tick()) _clear(sequencer);
    });
    notifyListeners();
    return sequencer.done;
  }

  /// Stops playback and silences the engine.
  void stop() {
    _generation++;
    final sequencer = _sequencer;
    if (sequencer == null) return;
    sequencer.stop();
    engine.stopAll();
    _clear(sequencer);
  }

  void _clear(Sequencer sequencer) {
    if (!identical(_sequencer, sequencer)) return;
    _timer?.cancel();
    _timer = null;
    _sequencer = null;
    _playingId = null;
    notifyListeners();
  }

  @override
  void note(Note note, int atMicros, int durationMicros) {
    engine.scheduleNote(
      note.pitch,
      at: _engineZero + Duration(microseconds: atMicros),
      duration: Duration(microseconds: durationMicros),
      velocity: note.velocity,
    );
  }

  @override
  void click({required bool accent, required int atMicros}) {
    engine.click(
      accent: accent,
      at: _engineZero + Duration(microseconds: atMicros),
    );
  }

  bool _disposed = false;
  bool _notifyQueued = false;

  /// Screens stop playback from their `dispose`, which runs while Flutter is
  /// tearing the tree down; telling listeners right then would make widgets
  /// underneath rebuild mid-teardown. In that phase the notification waits
  /// for the end of the frame.
  @override
  void notifyListeners() {
    if (_disposed) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      super.notifyListeners();
      return;
    }
    if (_notifyQueued) return;
    _notifyQueued = true;
    binding.addPostFrameCallback((_) {
      _notifyQueued = false;
      if (!_disposed) super.notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _sequencer?.stop();
    super.dispose();
  }
}
