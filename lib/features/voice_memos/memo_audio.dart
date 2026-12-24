import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/providers.dart';

/// Records voice memos. Behind an interface so tests don't need a microphone.
abstract class MemoRecorder {
  /// Starts recording to [path] (a .wav file).
  Future<void> start(String path);

  /// Finishes the file.
  Future<void> stop();

  /// Stops and throws the recording away.
  Future<void> cancel();

  /// Input level from 0 to 1, a few times a second while recording.
  Stream<double> get level;

  Future<void> dispose();
}

/// [MemoRecorder] on the `record` plugin. WAV, mono, 44.1 kHz: the one
/// sample rate every phone supports, and a format the audio engine can play
/// back without another decoder.
class DeviceMemoRecorder implements MemoRecorder {
  final AudioRecorder _recorder = AudioRecorder();

  @override
  Future<void> start(String path) => _recorder.start(
    const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 44100, numChannels: 1),
    path: path,
  );

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> cancel() => _recorder.cancel();

  @override
  Stream<double> get level => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 100))
      // The plugin reports dBFS: 0 is full scale, about -50 is a quiet room.
      .map((a) => ((a.current + 50) / 50).clamp(0.0, 1.0));

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// What the memo player is doing.
@immutable
class MemoPlayback {
  const MemoPlayback(this.path, this.position, this.duration);

  final String path;
  final Duration position;
  final Duration duration;

  double get progress => duration.inMicroseconds == 0
      ? 0
      : (position.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
}

/// Plays one voice memo at a time.
abstract class MemoPlayer {
  /// Null when nothing is playing.
  ValueListenable<MemoPlayback?> get playback;

  Future<void> play(String path);

  void stop();

  void dispose();
}

/// [MemoPlayer] on the same SoLoud mixer as the instruments, streaming the
/// file from disk.
class SoloudMemoPlayer implements MemoPlayer {
  SoloudMemoPlayer(this._engine);

  final AudioEngine _engine;
  final ValueNotifier<MemoPlayback?> _playback = ValueNotifier(null);
  AudioSource? _source;
  Timer? _poll;

  @override
  ValueListenable<MemoPlayback?> get playback => _playback;

  @override
  Future<void> play(String path) async {
    stop();
    await _engine.init();
    final soloud = SoLoud.instance;
    final source = await soloud.loadFile(path, mode: LoadMode.disk);
    final duration = soloud.getLength(source);
    final handle = soloud.play(source);
    _source = source;
    _playback.value = MemoPlayback(path, Duration.zero, duration);
    _poll = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!soloud.getIsValidVoiceHandle(handle)) {
        stop();
        return;
      }
      _playback.value = MemoPlayback(path, soloud.getPosition(handle), duration);
    });
  }

  @override
  void stop() {
    _poll?.cancel();
    _poll = null;
    final source = _source;
    _source = null;
    // Disposing the source also stops its voice.
    if (source != null && _engine.isReady) {
      unawaited(SoLoud.instance.disposeSource(source).catchError((Object _) {}));
    }
    if (_playback.value != null) _playback.value = null;
  }

  @override
  void dispose() {
    stop();
    _playback.dispose();
  }
}

/// Creates a recorder for one memo screen. Overridden in tests.
final memoRecorderFactoryProvider = Provider<MemoRecorder Function()>(
  (ref) => DeviceMemoRecorder.new,
);

final memoPlayerProvider = Provider<MemoPlayer>((ref) {
  final player = SoloudMemoPlayer(ref.watch(audioEngineProvider));
  ref.onDispose(player.dispose);
  return player;
});
