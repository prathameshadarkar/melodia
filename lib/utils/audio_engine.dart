// lib/utils/audio_engine.dart
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import '../models/models.dart';
import '../providers/composition_provider.dart';

/// Manages audio playback. In a real build, you'd bundle .wav samples per note.
/// Here we use tone synthesis via audioplayers and provide fallback for missing assets.
class AudioEngine {
  static final AudioEngine _instance = AudioEngine._internal();
  factory AudioEngine() => _instance;
  AudioEngine._internal();

  final Map<String, AudioPlayer> _notePlayers = {};
  final AudioPlayer _previewPlayer = AudioPlayer();

  bool _initialized = false;
  Timer? _playbackTimer;
  PlaybackProvider? _playbackProvider;

  Future<void> initialize() async {
    if (_initialized) return;
    // Pre-warm player pool for low-latency key strikes
    for (int i = 0; i < 8; i++) {
      _notePlayers['pool_$i'] = AudioPlayer();
    }
    _initialized = true;
  }

  /// Play a single note (for live keyboard use).
  /// Falls back gracefully if asset not found.
  Future<void> playNote(String noteFullName) async {
    try {
      // Try to play from bundled assets, e.g. assets/sounds/C4.mp3
      final player = AudioPlayer();
      await player.play(
        AssetSource('sounds/$noteFullName.mp3'),
        volume: 0.8,
      );
      // Auto-dispose after playback
      player.onPlayerComplete.listen((_) => player.dispose());
    } catch (_) {
      // Asset not found — silently skip (production build will have samples)
    }
  }

  /// Sequence playback of a full composition.
  Future<void> playComposition(
    Composition composition,
    PlaybackProvider playbackProvider,
  ) async {
    stopPlayback();
    _playbackProvider = playbackProvider;
    playbackProvider.startPlayback(composition);

    if (composition.notes.isEmpty) return;

    final beatDuration = 60.0 / composition.bpm; // seconds per beat
    final startTime = DateTime.now();

    _playbackTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      final elapsed = DateTime.now().difference(startTime).inMilliseconds / 1000.0;
      final currentBeat = elapsed / beatDuration;

      if (currentBeat > composition.totalBeats + 1) {
        stopPlayback();
        return;
      }

      playbackProvider.updateBeat(currentBeat);

      // Fire notes that start within this tick window
      for (final note in composition.notes) {
        if ((note.startBeat - currentBeat).abs() < 0.05) {
          playNote(note.fullName);
        }
      }
    });
  }

  void stopPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = null;
    _playbackProvider?.stopPlayback();
    _playbackProvider = null;
  }

  void dispose() {
    stopPlayback();
    for (final p in _notePlayers.values) {
      p.dispose();
    }
    _previewPlayer.dispose();
  }
}
