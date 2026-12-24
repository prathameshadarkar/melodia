// lib/providers/composition_provider.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';

class CompositionProvider extends ChangeNotifier {
  static const _storageKey = 'melodia_compositions';
  final _uuid = const Uuid();

  List<Composition> _compositions = [];
  Composition? _activeComposition;
  bool _isLoading = false;
  String? _error;

  List<Composition> get compositions => List.unmodifiable(_compositions);
  List<Composition> get drafts =>
      _compositions.where((c) => c.status == CompositionStatus.draft).toList();
  List<Composition> get published =>
      _compositions.where((c) => c.status == CompositionStatus.published).toList();
  Composition? get activeComposition => _activeComposition;
  bool get isLoading => _isLoading;
  String? get error => _error;

  CompositionProvider() {
    _loadFromStorage();
  }

  Future<void> _loadFromStorage() async {
    _isLoading = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final List decoded = jsonDecode(raw);
        _compositions = decoded.map((j) => Composition.fromJson(j)).toList();
      } else {
        // Seed with one demo composition on first launch
        _compositions = [_seedComposition()];
        await _saveToStorage();
      }
    } catch (e) {
      _error = 'Failed to load compositions';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _saveToStorage() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_compositions.map((c) => c.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  Composition _seedComposition() => Composition(
    id: _uuid.v4(),
    title: 'My First Melody',
    description: 'A simple scale to get started.',
    genre: 'Other',
    bpm: 120,
    coverEmoji: '🎹',
    notes: [
      NoteEvent(note: 'C', octave: 4, startBeat: 0, duration: 0.5),
      NoteEvent(note: 'D', octave: 4, startBeat: 0.5, duration: 0.5),
      NoteEvent(note: 'E', octave: 4, startBeat: 1, duration: 0.5),
      NoteEvent(note: 'F', octave: 4, startBeat: 1.5, duration: 0.5),
      NoteEvent(note: 'G', octave: 4, startBeat: 2, duration: 0.5),
      NoteEvent(note: 'A', octave: 4, startBeat: 2.5, duration: 0.5),
      NoteEvent(note: 'B', octave: 4, startBeat: 3, duration: 0.5),
      NoteEvent(note: 'C', octave: 5, startBeat: 3.5, duration: 1.0),
    ],
  );

  // CRUD

  Composition createNew({String title = 'Untitled Melody'}) {
    final comp = Composition(
      id: _uuid.v4(),
      title: title,
      coverEmoji: _randomEmoji(),
      bpm: 120,
    );
    _compositions.insert(0, comp);
    _activeComposition = comp;
    _saveToStorage();
    notifyListeners();
    return comp;
  }

  void setActive(Composition composition) {
    _activeComposition = composition;
    notifyListeners();
  }

  void updateActiveTitle(String title) {
    if (_activeComposition == null) return;
    _activeComposition = _activeComposition!.copyWith(title: title);
    _syncActive();
  }

  void updateActiveDetails({String? description, String? genre, int? bpm, String? coverEmoji}) {
    if (_activeComposition == null) return;
    _activeComposition = _activeComposition!.copyWith(
      description: description,
      genre: genre,
      bpm: bpm,
      coverEmoji: coverEmoji,
    );
    _syncActive();
  }

  void addNote(NoteEvent note) {
    if (_activeComposition == null) return;
    final updated = List<NoteEvent>.from(_activeComposition!.notes)..add(note);
    _activeComposition = _activeComposition!.copyWith(notes: updated);
    _syncActive();
  }

  void removeLastNote() {
    if (_activeComposition == null || _activeComposition!.notes.isEmpty) return;
    final updated = List<NoteEvent>.from(_activeComposition!.notes)..removeLast();
    _activeComposition = _activeComposition!.copyWith(notes: updated);
    _syncActive();
  }

  void clearNotes() {
    if (_activeComposition == null) return;
    _activeComposition = _activeComposition!.copyWith(notes: []);
    _syncActive();
  }

  void publishActive() {
    if (_activeComposition == null) return;
    _activeComposition = _activeComposition!.copyWith(
      status: CompositionStatus.published,
    );
    _syncActive();
  }

  void deleteComposition(String id) {
    _compositions.removeWhere((c) => c.id == id);
    if (_activeComposition?.id == id) _activeComposition = null;
    _saveToStorage();
    notifyListeners();
  }

  void _syncActive() {
    final idx = _compositions.indexWhere((c) => c.id == _activeComposition!.id);
    if (idx != -1) {
      _compositions[idx] = _activeComposition!;
    }
    _saveToStorage();
    notifyListeners();
  }

  String _randomEmoji() {
    const emojis = ['🎵', '🎶', '🎼', '🎹', '🎸', '🎺', '🎻', '🥁', '🌟', '💫', '✨', '🎉'];
    emojis.shuffle();
    return emojis.first;
  }
}

// Playback state provider — tracks current play position
class PlaybackProvider extends ChangeNotifier {
  bool _isPlaying = false;
  double _currentBeat = 0;
  Composition? _playingComposition;
  Set<String> _activeNotes = {};

  bool get isPlaying => _isPlaying;
  double get currentBeat => _currentBeat;
  Composition? get playingComposition => _playingComposition;
  Set<String> get activeNotes => _activeNotes;

  void startPlayback(Composition composition) {
    _playingComposition = composition;
    _isPlaying = true;
    _currentBeat = 0;
    notifyListeners();
  }

  void stopPlayback() {
    _isPlaying = false;
    _currentBeat = 0;
    _activeNotes = {};
    notifyListeners();
  }

  void updateBeat(double beat) {
    _currentBeat = beat;
    // Compute which notes are active at this beat
    if (_playingComposition != null) {
      _activeNotes = _playingComposition!.notes
          .where((n) => beat >= n.startBeat && beat < n.startBeat + n.duration)
          .map((n) => n.fullName)
          .toSet();
    }
    notifyListeners();
  }

  void activateNote(String noteFullName) {
    _activeNotes = {..._activeNotes, noteFullName};
    notifyListeners();
  }

  void deactivateNote(String noteFullName) {
    _activeNotes = _activeNotes.where((n) => n != noteFullName).toSet();
    notifyListeners();
  }
}
