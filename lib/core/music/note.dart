import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'pitch.dart';

/// One note of a composition. Times are in beats (quarter notes).
@immutable
class Note {
  const Note({
    required this.pitch,
    required this.start,
    required this.duration,
    this.velocity = 100,
  });

  /// MIDI note number.
  final int pitch;

  /// Start, in beats from the beginning of the composition.
  final double start;

  /// Length in beats.
  final double duration;

  /// 1..127.
  final int velocity;

  double get end => start + duration;

  Note copyWith({int? pitch, double? start, double? duration, int? velocity}) =>
      Note(
        pitch: pitch ?? this.pitch,
        start: start ?? this.start,
        duration: duration ?? this.duration,
        velocity: velocity ?? this.velocity,
      );

  Map<String, Object> toJson() => {
    'p': pitch,
    's': _round(start),
    'd': _round(duration),
    'v': velocity,
  };

  static Note? fromJson(Object? json) {
    if (json is! Map) return null;
    final p = json['p'], s = json['s'], d = json['d'], v = json['v'];
    if (p is! num || s is! num || d is! num) return null;
    if (!s.isFinite || !d.isFinite || d <= 0 || s < 0) return null;
    return Note(
      pitch: p.toInt().clamp(0, 127),
      start: s.toDouble(),
      duration: d.toDouble(),
      velocity: v is num ? v.toInt().clamp(1, 127) : 100,
    );
  }

  /// Converts a note from the old app's SharedPreferences format:
  /// `{note: "C#", octave: 4, startBeat, duration, velocity}`.
  static Note? fromLegacyJson(Object? json) {
    if (json is! Map) return null;
    final pitch = pitchFromLegacy(json['note'], json['octave']);
    final s = json['startBeat'], d = json['duration'], v = json['velocity'];
    if (pitch == null || s is! num || !s.isFinite || s < 0) return null;
    final duration = d is num && d.isFinite && d > 0 ? d.toDouble() : 0.5;
    return Note(
      pitch: pitch,
      start: s.toDouble(),
      duration: duration,
      velocity: v is num ? v.toInt().clamp(1, 127) : 100,
    );
  }

  // Keep stored JSON short and free of float noise like 0.30000000000000004.
  static double _round(double v) => (v * 10000).roundToDouble() / 10000;

  @override
  bool operator ==(Object other) =>
      other is Note &&
      other.pitch == pitch &&
      other.start == start &&
      other.duration == duration &&
      other.velocity == velocity;

  @override
  int get hashCode => Object.hash(pitch, start, duration, velocity);

  @override
  String toString() => 'Note(${pitchName(pitch)} @$start +$duration v$velocity)';
}

/// Orders notes by start time, then pitch. Stable enough for display,
/// playback and MIDI export.
int compareNotes(Note a, Note b) {
  final c = a.start.compareTo(b.start);
  return c != 0 ? c : a.pitch.compareTo(b.pitch);
}

List<Note> sortedNotes(Iterable<Note> notes) => notes.toList()..sort(compareNotes);

/// Beat at which the last note ends (0 for an empty list).
double notesLength(Iterable<Note> notes) {
  var end = 0.0;
  for (final n in notes) {
    if (n.end > end) end = n.end;
  }
  return end;
}

String encodeNotes(List<Note> notes) =>
    jsonEncode([for (final n in notes) n.toJson()]);

List<Note> decodeNotes(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final list = jsonDecode(json);
    if (list is! List) return const [];
    return [for (final item in list) ?Note.fromJson(item)];
  } on FormatException {
    return const [];
  }
}
