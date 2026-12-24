import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/transport.dart';
import '../../core/data/activity_repositories.dart';
import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/music/quantize.dart';
import '../../core/music/take_recorder.dart';
import '../../core/providers.dart';

enum ComposerMode { idle, playing, recording }

@immutable
class ComposerState {
  const ComposerState({
    this.composition,
    this.missing = false,
    this.mode = ComposerMode.idle,
    this.canUndo = false,
    this.canRedo = false,
  });

  /// Null while loading.
  final Composition? composition;

  /// True when the composition no longer exists (deleted elsewhere).
  final bool missing;
  final ComposerMode mode;
  final bool canUndo;
  final bool canRedo;

  bool get isLoading => composition == null && !missing;

  ComposerState copyWith({
    Composition? composition,
    bool? missing,
    ComposerMode? mode,
    bool? canUndo,
    bool? canRedo,
  }) => ComposerState(
    composition: composition ?? this.composition,
    missing: missing ?? this.missing,
    mode: mode ?? this.mode,
    canUndo: canUndo ?? this.canUndo,
    canRedo: canRedo ?? this.canRedo,
  );
}

/// Notes copied in the piano-roll editor, shared across compositions.
/// Stored with the earliest note at beat 0.
final noteClipboardProvider = NotifierProvider<NoteClipboard, List<Note>>(NoteClipboard.new);

class NoteClipboard extends Notifier<List<Note>> {
  @override
  List<Note> build() => const [];

  void copy(Iterable<Note> notes) {
    final list = sortedNotes(notes);
    if (list.isEmpty) return;
    final origin = list.first.start;
    state = [for (final n in list) n.copyWith(start: n.start - origin)];
  }
}

final composerProvider = NotifierProvider.autoDispose
    .family<ComposerController, ComposerState, String>(ComposerController.new);

/// Everything the composer studio and the piano-roll editor do to one
/// composition: editing notes with undo and redo, playing, recording a take,
/// and saving.
class ComposerController extends Notifier<ComposerState> {
  ComposerController(this.id);

  final String id;

  static const _historyLimit = 100;

  final List<List<Note>> _undo = [];
  final List<List<Note>> _redo = [];
  Timer? _saveTimer;
  Timer? _liveTimer;
  TakeRecorder? _recorder;
  final Map<int, int> _voices = {};
  bool _disposed = false;

  late CompositionRepository _repository;
  late SessionRepository _sessions;
  late Transport _transport;
  late AudioEngine _engine;

  final DateTime _openedAt = DateTime.now();

  /// Keys played and edits made, for the session log.
  int _keysPlayed = 0;

  /// Mirror of `state.composition`, readable while the provider is being
  /// disposed (Riverpod forbids touching `state` there).
  Composition? _latest;

  /// Notes of the take being recorded, for the live preview.
  final ValueNotifier<List<Note>> liveNotes = ValueNotifier(const []);

  String get playId => 'composer:$id';

  @override
  ComposerState build() {
    _repository = ref.watch(compositionRepositoryProvider);
    _sessions = ref.watch(sessionRepositoryProvider);
    _transport = ref.watch(transportProvider);
    _engine = ref.watch(audioEngineProvider);
    _transport.addListener(_onTransport);
    ref.onDispose(_dispose);
    unawaited(_load());
    return const ComposerState();
  }

  Future<void> _load() async {
    final composition = await _repository.get(id);
    if (_disposed) return;
    if (composition == null) {
      state = state.copyWith(missing: true);
      return;
    }
    _latest = composition;
    state = state.copyWith(composition: composition);
    // Have the right samples ready before the first key press.
    unawaited(_engine.useInstrument(composition.instrument).catchError((Object _) {}));
  }

  void _dispose() {
    _disposed = true;
    _transport.removeListener(_onTransport);
    if (_transport.isPlayingId(playId)) _transport.stop();
    _liveTimer?.cancel();
    for (final voice in _voices.values) {
      _engine.noteOff(voice);
    }
    final pending = _saveTimer?.isActive ?? false;
    _saveTimer?.cancel();
    final composition = _latest;
    if (pending && composition != null) unawaited(_repository.save(composition));
    // Only a visit in which something was played or edited counts.
    if (_keysPlayed > 0) {
      unawaited(
        _sessions.log(
          kind: SessionKind.compose,
          startedAt: _openedAt,
          durationSeconds: DateTime.now().difference(_openedAt).inSeconds,
          notesPlayed: _keysPlayed,
          label: composition?.title ?? '',
        ),
      );
    }
    liveNotes.dispose();
  }

  void _onTransport() {
    if (_disposed) return;
    // Playback ended on its own, or something else took over the transport.
    if (state.mode == ComposerMode.playing && !_transport.isPlayingId(playId)) {
      state = state.copyWith(mode: ComposerMode.idle);
    }
  }

  // ---- editing ----------------------------------------------------------

  /// Replaces the notes as one undoable step.
  void setNotes(List<Note> notes) {
    final current = state.composition;
    if (current == null) return;
    final next = sortedNotes(notes);
    if (listEquals(next, current.notes)) return;
    _undo.add(current.notes);
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
    _keysPlayed++;
    _apply(current.copyWith(notes: next));
  }

  void undo() {
    final current = state.composition;
    if (current == null || _undo.isEmpty) return;
    _redo.add(current.notes);
    _apply(current.copyWith(notes: _undo.removeLast()));
  }

  void redo() {
    final current = state.composition;
    if (current == null || _redo.isEmpty) return;
    _undo.add(current.notes);
    _apply(current.copyWith(notes: _redo.removeLast()));
  }

  void clearNotes() => setNotes(const []);

  /// Changes title, tempo, instrument and the like. Not part of undo.
  void updateDetails(Composition Function(Composition c) change) {
    final current = state.composition;
    if (current == null) return;
    final next = change(current);
    if (next.instrument != current.instrument) {
      unawaited(_engine.useInstrument(next.instrument).catchError((Object _) {}));
    }
    _apply(next);
  }

  /// Picks up changes made by other screens (metronome, chords helper) that
  /// write to the database directly. Their note edits become one undo step.
  Future<void> reload() async {
    final fresh = await _repository.get(id);
    final current = state.composition;
    if (_disposed || fresh == null || current == null) return;
    if (!listEquals(fresh.notes, current.notes)) {
      _undo.add(current.notes);
      _redo.clear();
    }
    if (fresh.instrument != current.instrument) {
      unawaited(_engine.useInstrument(fresh.instrument).catchError((Object _) {}));
    }
    _latest = fresh;
    state = state.copyWith(
      composition: fresh,
      canUndo: _undo.isNotEmpty,
      canRedo: _redo.isNotEmpty,
    );
  }

  void _apply(Composition composition) {
    _latest = composition;
    state = state.copyWith(
      composition: composition,
      canUndo: _undo.isNotEmpty,
      canRedo: _redo.isNotEmpty,
    );
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      final latest = _latest;
      if (latest != null) unawaited(_repository.save(latest));
    });
  }

  /// Writes any pending edit now (before leaving for another screen that
  /// reads the composition from the database).
  Future<void> flush() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      final composition = state.composition;
      if (composition != null) await _repository.save(composition);
    }
  }

  // ---- keyboard ---------------------------------------------------------

  double get _latencyBeats {
    final c = state.composition;
    if (c == null) return 0;
    return ref.read(settingsProvider).latencyMs / 1000.0 * c.bpm / 60.0;
  }

  void keyDown(int pitch, int velocity) {
    _keysPlayed++;
    final old = _voices.remove(pitch);
    if (old != null) _engine.noteOff(old);
    _voices[pitch] = _engine.noteOn(pitch, velocity: velocity);
    final recorder = _recorder;
    if (recorder != null) {
      recorder.press(pitch, _transport.positionBeats - _latencyBeats, velocity: velocity);
      _refreshLive();
    }
  }

  void keyUp(int pitch) {
    final voice = _voices.remove(pitch);
    if (voice != null) _engine.noteOff(voice);
    final recorder = _recorder;
    if (recorder != null) {
      recorder.release(pitch, _transport.positionBeats - _latencyBeats);
      _refreshLive();
    }
  }

  void _refreshLive() {
    final recorder = _recorder;
    if (recorder == null || _disposed) return;
    liveNotes.value = recorder.snapshot(_transport.positionBeats - _latencyBeats);
  }

  // ---- transport --------------------------------------------------------

  /// Plays from [fromBeat]. Completes when playback ends or is stopped.
  Future<void> play({double fromBeat = 0}) async {
    final c = state.composition;
    if (c == null || c.notes.isEmpty) return;
    if (state.mode == ComposerMode.recording) stopRecording();
    final start = fromBeat >= c.lengthBeats ? 0.0 : fromBeat;
    state = state.copyWith(mode: ComposerMode.playing);
    await _transport.play(
      id: playId,
      notes: c.notes,
      bpm: c.bpm.toDouble(),
      instrument: c.instrument,
      startBeat: start,
      beatsPerBar: c.beatsPerBar,
    );
    if (!_disposed && state.mode == ComposerMode.playing) {
      state = state.copyWith(mode: ComposerMode.idle);
    }
  }

  void stop() {
    if (state.mode == ComposerMode.recording) {
      stopRecording();
    } else if (_transport.isPlayingId(playId)) {
      _transport.stop();
    }
  }

  /// Starts a take. Existing notes play along (overdub), after a one-bar
  /// count-in if that setting is on.
  void startRecording() {
    final c = state.composition;
    if (c == null || state.mode == ComposerMode.recording) return;
    final settings = ref.read(settingsProvider);
    _recorder = TakeRecorder();
    liveNotes.value = const [];
    state = state.copyWith(mode: ComposerMode.recording);
    unawaited(
      _transport.play(
        id: playId,
        notes: c.notes,
        bpm: c.bpm.toDouble(),
        instrument: c.instrument,
        endBeat: double.infinity,
        countInBeats: settings.countIn ? c.beatsPerBar : 0,
        metronome: settings.recordMetronome,
        beatsPerBar: c.beatsPerBar,
      ),
    );
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(const Duration(milliseconds: 80), (_) => _refreshLive());
  }

  /// Ends the take and merges it into the composition as one undo step.
  /// Returns how many notes were recorded.
  int stopRecording() {
    final recorder = _recorder;
    if (recorder == null) return 0;
    final beat = _transport.positionBeats - _latencyBeats;
    _recorder = null;
    _liveTimer?.cancel();
    _liveTimer = null;
    if (_transport.isPlayingId(playId)) _transport.stop();
    var take = recorder.finish(beat);
    final grid = ref.read(settingsProvider).recordQuantize;
    if (grid != QuantizeGrid.off) take = quantizeNotes(take, grid.beats);
    liveNotes.value = const [];
    state = state.copyWith(mode: ComposerMode.idle);
    final current = state.composition;
    if (take.isNotEmpty && current != null) setNotes([...current.notes, ...take]);
    return take.length;
  }

  void setInstrument(Instrument instrument) =>
      updateDetails((c) => c.copyWith(instrument: instrument));
}
