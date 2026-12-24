import 'package:flutter/foundation.dart';

import '../music/instrument.dart';
import '../music/note.dart';

enum CompositionStatus {
  draft,
  published,
  archived;

  static CompositionStatus byName(Object? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => CompositionStatus.draft);
}

const List<String> kGenres = [
  'Classical', 'Jazz', 'Pop', 'Ambient', 'Electronic', 'Folk', 'Blues', 'Other', //
];

const List<String> kCoverEmojis = [
  '🎵', '🎶', '🎼', '🎹', '🎸', '🎺', '🎻', '🥁', '🌟', '💫', '✨', '🌙', '🌅', '☕', '💜', '🔥', //
];

@immutable
class Composition {
  const Composition({
    required this.id,
    required this.title,
    this.description = '',
    this.genre = 'Other',
    this.bpm = 120,
    this.beatsPerBar = 4,
    this.beatUnit = 4,
    this.instrument = Instrument.piano,
    this.keyRoot,
    this.scale,
    this.notes = const [],
    this.status = CompositionStatus.draft,
    this.collectionId,
    this.coverEmoji = '🎵',
    this.playCount = 0,
    this.likeCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String description;
  final String genre;
  final int bpm;

  /// Time signature: [beatsPerBar] / [beatUnit].
  final int beatsPerBar;
  final int beatUnit;
  final Instrument instrument;

  /// Key chosen in the chords and scales helper: root pitch class 0..11 and
  /// a scale id. Both null when no key is set.
  final int? keyRoot;
  final String? scale;
  final List<Note> notes;
  final CompositionStatus status;
  final String? collectionId;
  final String coverEmoji;
  final int playCount;
  final int likeCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  double get lengthBeats => notesLength(notes);

  Duration get duration => Duration(microseconds: (lengthBeats * 60e6 / bpm).round());

  /// "1:23"
  String get formattedDuration => formatDuration(duration);

  String get timeSignature => '$beatsPerBar/$beatUnit';

  /// Beats per bar in quarter notes, which is what the note grid uses
  /// (6/8 is three quarter-note beats long).
  double get barBeats => beatsPerBar * 4 / beatUnit;

  Composition copyWith({
    String? id,
    String? title,
    String? description,
    String? genre,
    int? bpm,
    int? beatsPerBar,
    int? beatUnit,
    Instrument? instrument,
    int? keyRoot,
    String? scale,
    bool clearKey = false,
    List<Note>? notes,
    CompositionStatus? status,
    String? collectionId,
    bool clearCollection = false,
    String? coverEmoji,
    int? playCount,
    int? likeCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Composition(
    id: id ?? this.id,
    title: title ?? this.title,
    description: description ?? this.description,
    genre: genre ?? this.genre,
    bpm: bpm ?? this.bpm,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    beatUnit: beatUnit ?? this.beatUnit,
    instrument: instrument ?? this.instrument,
    keyRoot: clearKey ? null : keyRoot ?? this.keyRoot,
    scale: clearKey ? null : scale ?? this.scale,
    notes: notes ?? this.notes,
    status: status ?? this.status,
    collectionId: clearCollection ? null : collectionId ?? this.collectionId,
    coverEmoji: coverEmoji ?? this.coverEmoji,
    playCount: playCount ?? this.playCount,
    likeCount: likeCount ?? this.likeCount,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// Used by JSON backups and share links.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'genre': genre,
    'bpm': bpm,
    'beatsPerBar': beatsPerBar,
    'beatUnit': beatUnit,
    'instrument': instrument.id,
    'keyRoot': keyRoot,
    'scale': scale,
    'notes': [for (final n in notes) n.toJson()],
    'status': status.name,
    'collectionId': collectionId,
    'coverEmoji': coverEmoji,
    'playCount': playCount,
    'likeCount': likeCount,
    // UTC, so a backup restored in another time zone keeps the same moment.
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Reads [toJson] output. Returns null if the essentials are missing;
  /// tolerates everything else, since backups and links come from outside.
  static Composition? fromJson(Object? json, {DateTime? now}) {
    if (json is! Map) return null;
    final id = json['id'], title = json['title'];
    if (id is! String || id.isEmpty || title is! String) return null;
    final fallback = now ?? DateTime.now();
    final rawNotes = json['notes'];
    return Composition(
      id: id,
      title: title,
      description: _string(json['description']) ?? '',
      genre: _string(json['genre']) ?? 'Other',
      bpm: _int(json['bpm'], 120).clamp(30, 300),
      beatsPerBar: _int(json['beatsPerBar'], 4).clamp(1, 16),
      beatUnit: _beatUnit(json['beatUnit']),
      instrument: Instrument.byId(_string(json['instrument'])),
      keyRoot: json['keyRoot'] is num ? (json['keyRoot'] as num).toInt() % 12 : null,
      scale: _string(json['scale']),
      notes: sortedNotes([
        if (rawNotes is List)
          for (final n in rawNotes) ?Note.fromJson(n),
      ]),
      status: CompositionStatus.byName(json['status']),
      collectionId: _string(json['collectionId']),
      coverEmoji: _string(json['coverEmoji']) ?? '🎵',
      playCount: _int(json['playCount'], 0),
      likeCount: _int(json['likeCount'], 0),
      createdAt: _date(json['createdAt']) ?? fallback,
      updatedAt: _date(json['updatedAt']) ?? fallback,
    );
  }

  /// Converts a composition saved by the original app (SharedPreferences
  /// JSON, notes spelled as name + octave). Unreadable notes are skipped;
  /// returns null only when there is no usable id.
  static Composition? fromLegacyJson(Object? json, {DateTime? now}) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final fallback = now ?? DateTime.now();
    final rawNotes = json['notes'];
    final title = _string(json['title']);
    return Composition(
      id: id,
      title: title == null || title.trim().isEmpty ? 'Untitled melody' : title,
      description: _string(json['description']) ?? '',
      genre: _string(json['genre']) ?? 'Other',
      bpm: _int(json['bpm'], 120).clamp(30, 300),
      notes: sortedNotes([
        if (rawNotes is List)
          for (final n in rawNotes) ?Note.fromLegacyJson(n),
      ]),
      status: CompositionStatus.byName(json['status']),
      coverEmoji: _string(json['coverEmoji']) ?? '🎵',
      playCount: _int(json['playCount'], 0),
      likeCount: _int(json['likeCount'], 0),
      createdAt: _date(json['createdAt']) ?? fallback,
      updatedAt: _date(json['updatedAt']) ?? fallback,
    );
  }

  static String? _string(Object? v) => v is String ? v : null;

  static int _int(Object? v, int fallback) => v is num && v.isFinite ? v.toInt() : fallback;

  static int _beatUnit(Object? v) {
    final n = _int(v, 4);
    return const [1, 2, 4, 8, 16].contains(n) ? n : 4;
  }

  /// Reads an ISO date. Older backups wrote local time with no offset, which
  /// parses as local; newer ones write UTC. Either way the result is local.
  static DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
}

/// "0:03", "12:40"
String formatDuration(Duration d) {
  final seconds = d.inSeconds;
  final ss = (seconds % 60).toString().padLeft(2, '0');
  return '${seconds ~/ 60}:$ss';
}
