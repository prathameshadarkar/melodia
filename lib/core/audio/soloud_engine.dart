import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../music/instrument.dart';
import '../music/pitch.dart';
import 'audio_engine.dart';

/// The real audio backend, on top of flutter_soloud (the SoLoud C++ mixer).
///
/// What this replaces from the original app, which created a new
/// `AudioPlayer` on every key tap, leaked it, and never used its pool:
///
///  * every sample of the current instrument is decoded into memory up
///    front, so a key press is a single synchronous call into the mixer;
///  * the mixer owns a fixed pool of voices ([_maxVoices]) and reuses them,
///    so nothing is allocated per note and nothing can leak;
///  * the device is opened in its low-latency profile with a small buffer.
class SoloudAudioEngine implements AudioEngine {
  SoloudAudioEngine();

  static const int _maxVoices = 48;
  static const int _sampleRate = 48000;

  /// Frames per output buffer: about 11 ms at 48 kHz.
  static const int _bufferSize = 512;

  /// How many instruments stay decoded at once (about 30 MB each).
  static const int _keepLoaded = 2;

  final SoLoud _soloud = SoLoud.instance;
  final ValueNotifier<InstrumentLoad> _load = ValueNotifier(
    const InstrumentLoad(Instrument.piano, loading: true),
  );

  /// Loaded samples per instrument, indexed by `pitch - kLowestPitch`.
  /// A LinkedHashMap, so the first key is the least recently used.
  final LinkedHashMap<Instrument, List<AudioSource?>> _banks = LinkedHashMap();
  final Map<Instrument, Future<void>> _loading = {};

  AudioSource? _clickHi, _clickLo;
  Future<void>? _init;
  bool _ready = false;

  int _voiceIds = 0;
  final Map<int, SoundHandle> _live = {};

  /// Scheduled voices and the engine time by which each has ended.
  final List<({SoundHandle handle, Duration start, Duration end})> _scheduled = [];

  double _volume = 0.8;
  bool _reverb = false;

  @override
  bool get isReady => _ready;

  @override
  Instrument get instrument => _load.value.instrument;

  @override
  ValueListenable<InstrumentLoad> get loadState => _load;

  @override
  Future<void> init() => _init ??= _doInit().catchError((Object error) {
    // Forget the failed attempt so a later call can try again.
    _init = null;
    // Nothing is loading any more: without this the instrument would show
    // as loading for ever.
    _load.value = InstrumentLoad(instrument, error: '$error');
    throw error;
  });

  Future<void> _doInit() async {
    await _soloud.init(sampleRate: _sampleRate, bufferSize: _bufferSize, channels: Channels.stereo);
    _soloud.setMaxActiveVoiceCount(_maxVoices);
    _soloud.setGlobalVolume(_volume);
    _clickHi = await _soloud.loadAsset('assets/sounds/ui/click_hi.wav');
    _clickLo = await _soloud.loadAsset('assets/sounds/ui/click_lo.wav');
    _ready = true;
    _applyReverb();
  }

  @override
  Future<void> useInstrument(Instrument instrument) async {
    await init();
    final hadBank = _banks.containsKey(instrument);
    if (!hadBank) _load.value = InstrumentLoad(instrument, loading: true);
    try {
      await (_loading[instrument] ??= _loadBank(instrument));
    } catch (e) {
      _loading.remove(instrument);
      _load.value = InstrumentLoad(this.instrument, error: '$e');
      rethrow;
    }
    // Mark as most recently used.
    final bank = _banks.remove(instrument);
    if (bank != null) _banks[instrument] = bank;
    _load.value = InstrumentLoad(instrument);
    unawaited(_evict());
  }

  Future<void> _loadBank(Instrument instrument) async {
    final count = kHighestPitch - kLowestPitch + 1;
    final bank = List<AudioSource?>.filled(count, null);
    // A few at a time: fast, without flooding the loader.
    const batch = 6;
    for (var i = 0; i < count; i += batch) {
      await Future.wait([
        for (var j = i; j < count && j < i + batch; j++)
          _soloud
              .loadAsset('assets/sounds/${instrument.id}/${sampleStem(kLowestPitch + j)}.mp3')
              .then((source) => bank[j] = source),
      ]);
    }
    _banks[instrument] = bank;
    _loading.remove(instrument);
  }

  Future<void> _evict() async {
    while (_banks.length > _keepLoaded) {
      final oldest = _banks.keys.first;
      if (oldest == instrument) break;
      final bank = _banks.remove(oldest)!;
      for (final source in bank) {
        if (source != null) await _soloud.disposeSource(source);
      }
    }
  }

  AudioSource? _source(int pitch) {
    if (pitch < kLowestPitch || pitch > kHighestPitch) return null;
    return _banks[instrument]?[pitch - kLowestPitch];
  }

  double _gain(int velocity) => noteGain(instrument, velocity);

  Duration get _release => Duration(milliseconds: instrument.releaseMs);

  @override
  int noteOn(int pitch, {int velocity = 100}) {
    final source = _source(pitch);
    if (!_ready || source == null) return -1;
    try {
      // Round-robin: when the pool is nearly full, the oldest held note
      // gives up its voice so the new one always sounds.
      if (_live.length >= _maxVoices - 8) {
        final oldest = _live.keys.first;
        _fadeOut(_live.remove(oldest)!, const Duration(milliseconds: 30));
      }
      final handle = _soloud.play(source, volume: _gain(velocity));
      if (handle.isError) return -1;
      final id = ++_voiceIds;
      _live[id] = handle;
      return id;
    } on SoLoudException catch (e) {
      debugPrint('Melodia audio: noteOn failed: $e');
      return -1;
    }
  }

  @override
  void noteOff(int voice) {
    final handle = _live.remove(voice);
    if (handle != null) _fadeOut(handle, _release);
  }

  void _fadeOut(SoundHandle handle, Duration time) {
    if (!_ready) return;
    try {
      // A voice that has already rung out is simply gone; that's fine.
      if (!_soloud.getIsValidVoiceHandle(handle)) return;
      _soloud.fadeVolume(handle, 0, time);
      _soloud.scheduleStop(handle, time);
    } on SoLoudException {
      // Ended between the check and the call.
    }
  }

  @override
  Duration get now => _ready ? _soloud.getEngineTime() : Duration.zero;

  @override
  void scheduleNote(
    int pitch, {
    required Duration at,
    required Duration duration,
    int velocity = 100,
  }) {
    final source = _source(pitch);
    if (!_ready || source == null) return;
    try {
      final handle = _soloud.playScheduled(source, at, volume: _gain(velocity));
      if (handle.isError) return;
      final off = at + duration;
      _soloud.fadeScheduled(handle, off, 0, _release, thenStop: true);
      _scheduled.add((handle: handle, start: at, end: off + _release));
      if (_scheduled.length > 256) _pruneScheduled();
    } on SoLoudException catch (e) {
      debugPrint('Melodia audio: scheduleNote failed: $e');
    }
  }

  void _pruneScheduled() {
    final t = now;
    _scheduled.removeWhere((v) => v.end < t);
  }

  @override
  void click({required bool accent, Duration? at}) {
    final source = accent ? _clickHi : _clickLo;
    if (!_ready || source == null) return;
    try {
      if (at == null) {
        _soloud.play(source, volume: 0.9);
      } else {
        final handle = _soloud.playScheduled(source, at, volume: 0.9);
        if (!handle.isError) {
          _scheduled.add((handle: handle, start: at, end: at + const Duration(milliseconds: 80)));
        }
      }
    } on SoLoudException catch (e) {
      debugPrint('Melodia audio: click failed: $e');
    }
  }

  @override
  void stopAll() {
    if (!_ready) return;
    const quick = Duration(milliseconds: 25);
    for (final handle in _live.values) {
      _fadeOut(handle, quick);
    }
    _live.clear();
    final t = now;
    for (final voice in _scheduled) {
      if (voice.end < t) continue;
      if (voice.start > t) {
        // Not started yet: cancel it outright.
        unawaited(_soloud.stop(voice.handle).catchError((Object _) {}));
      } else {
        _fadeOut(voice.handle, quick);
      }
    }
    _scheduled.clear();
  }

  /// How long the app may sit in the background before the device is
  /// closed. Long enough that a trip to the share sheet or a glance at
  /// another app doesn't cost a reload.
  static const Duration _backgroundGrace = Duration(seconds: 12);

  Timer? _suspendTimer;

  @override
  void suspend() {
    if (!_ready) return;
    stopAll();
    // On Android the mixer never pauses its device on its own, so an idle
    // app would keep an audio stream open for as long as it lives. Closing
    // the engine is the only way to release it; it reopens on return.
    _suspendTimer?.cancel();
    _suspendTimer = Timer(_backgroundGrace, _shutdown);
  }

  @override
  void resume() {
    _suspendTimer?.cancel();
    _suspendTimer = null;
  }

  void _shutdown() {
    _suspendTimer = null;
    if (!_ready) return;
    _ready = false;
    _init = null;
    _live.clear();
    _scheduled.clear();
    _banks.clear();
    _loading.clear();
    _clickHi = null;
    _clickLo = null;
    try {
      _soloud.deinit();
    } on SoLoudException catch (e) {
      debugPrint('Melodia audio: closing the device failed: $e');
    }
    // Whatever was current needs loading again when the engine reopens.
    _load.value = InstrumentLoad(instrument, loading: true);
  }

  @override
  double get masterVolume => _volume;

  @override
  set masterVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    if (_ready) _soloud.setGlobalVolume(_volume);
  }

  @override
  bool get reverb => _reverb;

  @override
  set reverb(bool on) {
    _reverb = on;
    _applyReverb();
  }

  void _applyReverb() {
    if (!_ready) return;
    try {
      final filter = _soloud.filters.freeverbFilter;
      if (_reverb) {
        if (!filter.isActive) filter.activate();
        filter.wet.value = 0.3;
        filter.roomSize.value = 0.65;
        filter.damp.value = 0.5;
        filter.width.value = 1;
      } else if (filter.isActive) {
        filter.deactivate();
      }
    } on SoLoudException catch (e) {
      debugPrint('Melodia audio: reverb failed: $e');
    }
  }

  @override
  Future<void> dispose() async {
    _suspendTimer?.cancel();
    if (_ready) {
      _ready = false;
      _soloud.deinit();
    }
    _banks.clear();
    _live.clear();
    _scheduled.clear();
    _load.dispose();
  }
}
