import 'package:flutter/foundation.dart';

import '../music/instrument.dart';

/// What the app needs from an audio backend.
///
/// The real implementation is [SoloudAudioEngine] (flutter_soloud). Tests use
/// [SilentAudioEngine], which records calls and needs no native code.
abstract class AudioEngine {
  /// Starts the audio device and loads the metronome clicks. Safe to call
  /// more than once.
  Future<void> init();

  bool get isReady;

  /// The instrument live and scheduled notes play with.
  Instrument get instrument;

  /// Notifies when [instrument] changes or a load starts or finishes.
  ValueListenable<InstrumentLoad> get loadState;

  /// Makes [instrument] current, loading its samples if needed.
  Future<void> useInstrument(Instrument instrument);

  /// Plays a note right away (live keyboard). Returns a voice id for
  /// [noteOff], or -1 if nothing could be played.
  int noteOn(int pitch, {int velocity = 100});

  /// Releases a voice started with [noteOn]: a short fade, like a damper.
  void noteOff(int voice);

  /// The engine's own clock. Scheduled events are placed against it, with
  /// sample accuracy, so playback timing doesn't depend on Dart timers.
  Duration get now;

  /// Plays a note at engine time [at] and releases it after [duration].
  void scheduleNote(
    int pitch, {
    required Duration at,
    required Duration duration,
    int velocity = 100,
  });

  /// Metronome click; immediately when [at] is null.
  void click({required bool accent, Duration? at});

  /// Silences everything, including notes scheduled but not yet started.
  void stopAll();

  /// Called when the app goes to the background. If it stays there, the
  /// engine closes the audio device, so Melodia doesn't hold an open audio
  /// stream (and the battery) while it isn't on screen. After that
  /// [isReady] is false until [init] is called again.
  void suspend();

  /// Called when the app comes back. Cancels a pending [suspend]; if the
  /// device was already closed, call [init] and [useInstrument] again.
  void resume();

  /// 0..1
  double get masterVolume;
  set masterVolume(double value);

  bool get reverb;
  set reverb(bool on);

  Future<void> dispose();
}

@immutable
class InstrumentLoad {
  const InstrumentLoad(this.instrument, {this.loading = false, this.error});

  final Instrument instrument;
  final bool loading;
  final String? error;
}

/// An engine that makes no sound. Used by widget and unit tests, and as a
/// fallback if the audio device cannot be opened, so the app still runs.
class SilentAudioEngine implements AudioEngine {
  SilentAudioEngine({this.clock});

  /// Supplies [now] in tests that need to control the engine clock.
  final Duration Function()? clock;
  final Stopwatch _stopwatch = Stopwatch();
  final ValueNotifier<InstrumentLoad> _load = ValueNotifier(const InstrumentLoad(Instrument.piano));

  /// Everything asked of the engine, for assertions in tests:
  /// "on 60", "off 60", "note 60 @1000000 +500000", "click accent", "stopAll".
  final List<String> log = [];

  int _voices = 0;
  final Map<int, int> _voicePitch = {};
  bool _ready = false;

  @override
  Future<void> init() async {
    _ready = true;
    _stopwatch.start();
  }

  @override
  bool get isReady => _ready;

  @override
  Instrument get instrument => _load.value.instrument;

  @override
  ValueListenable<InstrumentLoad> get loadState => _load;

  @override
  Future<void> useInstrument(Instrument instrument) async {
    _load.value = InstrumentLoad(instrument);
  }

  /// Puts the engine in a loading or failed state, for tests of what the
  /// screens show meanwhile.
  @visibleForTesting
  set loadForTest(InstrumentLoad load) => _load.value = load;

  @override
  int noteOn(int pitch, {int velocity = 100}) {
    log.add('on $pitch');
    _voicePitch[++_voices] = pitch;
    return _voices;
  }

  @override
  void noteOff(int voice) {
    final pitch = _voicePitch.remove(voice);
    if (pitch != null) log.add('off $pitch');
  }

  @override
  Duration get now => clock?.call() ?? _stopwatch.elapsed;

  @override
  void scheduleNote(
    int pitch, {
    required Duration at,
    required Duration duration,
    int velocity = 100,
  }) {
    log.add('note $pitch @${at.inMicroseconds} +${duration.inMicroseconds}');
  }

  @override
  void click({required bool accent, Duration? at}) {
    log.add(accent ? 'click accent' : 'click');
  }

  @override
  void stopAll() => log.add('stopAll');

  @override
  void suspend() => log.add('suspend');

  @override
  void resume() => log.add('resume');

  @override
  double masterVolume = 0.8;

  @override
  bool reverb = false;

  @override
  Future<void> dispose() async {
    _load.dispose();
  }
}
