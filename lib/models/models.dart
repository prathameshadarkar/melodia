// lib/models/models.dart

class NoteEvent {
  final String note;       // e.g. "C4"
  final int octave;
  final double startBeat;  // Beat position in composition
  final double duration;   // Duration in beats
  final int velocity;      // 0-127

  NoteEvent({
    required this.note,
    required this.octave,
    required this.startBeat,
    this.duration = 0.5,
    this.velocity = 100,
  });

  Map<String, dynamic> toJson() => {
    'note': note,
    'octave': octave,
    'startBeat': startBeat,
    'duration': duration,
    'velocity': velocity,
  };

  factory NoteEvent.fromJson(Map<String, dynamic> json) => NoteEvent(
    note: json['note'],
    octave: json['octave'],
    startBeat: json['startBeat'].toDouble(),
    duration: json['duration'].toDouble(),
    velocity: json['velocity'],
  );

  String get fullName => '$note$octave';
}

enum CompositionStatus { draft, published, archived }

class Composition {
  final String id;
  String title;
  String? description;
  String genre;
  int bpm;
  List<NoteEvent> notes;
  DateTime createdAt;
  DateTime updatedAt;
  CompositionStatus status;
  int playCount;
  int likeCount;
  String? coverEmoji;  // Fun visual identifier

  Composition({
    required this.id,
    required this.title,
    this.description,
    this.genre = 'Other',
    this.bpm = 120,
    List<NoteEvent>? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.status = CompositionStatus.draft,
    this.playCount = 0,
    this.likeCount = 0,
    this.coverEmoji,
  })  : notes = notes ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  double get totalBeats =>
      notes.isEmpty ? 0 : notes.map((n) => n.startBeat + n.duration).reduce((a, b) => a > b ? a : b);

  double get durationSeconds => totalBeats * (60.0 / bpm);

  String get formattedDuration {
    final secs = durationSeconds.round();
    return '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  Composition copyWith({
    String? title,
    String? description,
    String? genre,
    int? bpm,
    List<NoteEvent>? notes,
    CompositionStatus? status,
    int? playCount,
    int? likeCount,
    String? coverEmoji,
  }) =>
      Composition(
        id: id,
        title: title ?? this.title,
        description: description ?? this.description,
        genre: genre ?? this.genre,
        bpm: bpm ?? this.bpm,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        status: status ?? this.status,
        playCount: playCount ?? this.playCount,
        likeCount: likeCount ?? this.likeCount,
        coverEmoji: coverEmoji ?? this.coverEmoji,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'genre': genre,
    'bpm': bpm,
    'notes': notes.map((n) => n.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'status': status.name,
    'playCount': playCount,
    'likeCount': likeCount,
    'coverEmoji': coverEmoji,
  };

  factory Composition.fromJson(Map<String, dynamic> json) => Composition(
    id: json['id'],
    title: json['title'],
    description: json['description'],
    genre: json['genre'] ?? 'Other',
    bpm: json['bpm'] ?? 120,
    notes: (json['notes'] as List).map((n) => NoteEvent.fromJson(n)).toList(),
    createdAt: DateTime.parse(json['createdAt']),
    updatedAt: DateTime.parse(json['updatedAt']),
    status: CompositionStatus.values.byName(json['status'] ?? 'draft'),
    playCount: json['playCount'] ?? 0,
    likeCount: json['likeCount'] ?? 0,
    coverEmoji: json['coverEmoji'],
  );
}

// Shared feed post — wraps a composition for public discovery
class FeedPost {
  final String id;
  final String authorName;
  final String authorHandle;
  final Composition composition;
  final DateTime sharedAt;
  int likeCount;
  int commentCount;
  bool isLiked;

  FeedPost({
    required this.id,
    required this.authorName,
    required this.authorHandle,
    required this.composition,
    required this.sharedAt,
    this.likeCount = 0,
    this.commentCount = 0,
    this.isLiked = false,
  });
}

// Seeded sample data for the Explore feed
List<FeedPost> sampleFeedPosts() {
  final now = DateTime.now();
  return [
    FeedPost(
      id: 'feed1',
      authorName: 'Sarah Chen',
      authorHandle: '@sarah.composes',
      likeCount: 142,
      commentCount: 18,
      sharedAt: now.subtract(const Duration(hours: 2)),
      composition: Composition(
        id: 'c1',
        title: 'Midnight Reverie',
        description: 'A late-night ambient piece I wrote during a power outage.',
        genre: 'Ambient',
        bpm: 72,
        coverEmoji: '🌙',
        notes: _sampleNotes1(),
      ),
    ),
    FeedPost(
      id: 'feed2',
      authorName: 'Marcus Webb',
      authorHandle: '@mwebb.keys',
      likeCount: 89,
      commentCount: 7,
      sharedAt: now.subtract(const Duration(hours: 5)),
      composition: Composition(
        id: 'c2',
        title: 'Coffee Shop Boogie',
        description: 'Jazz vibes for your morning routine.',
        genre: 'Jazz',
        bpm: 140,
        coverEmoji: '☕',
        notes: _sampleNotes2(),
      ),
    ),
    FeedPost(
      id: 'feed3',
      authorName: 'Priya Nair',
      authorHandle: '@priya.piano',
      likeCount: 231,
      commentCount: 42,
      sharedAt: now.subtract(const Duration(days: 1)),
      composition: Composition(
        id: 'c3',
        title: 'Sunrise Sonata',
        description: 'Inspired by the view from my balcony at 6am.',
        genre: 'Classical',
        bpm: 90,
        coverEmoji: '🌅',
        notes: _sampleNotes3(),
      ),
    ),
    FeedPost(
      id: 'feed4',
      authorName: 'Liam O\'Brien',
      authorHandle: '@liam.loops',
      likeCount: 57,
      commentCount: 3,
      sharedAt: now.subtract(const Duration(days: 2)),
      composition: Composition(
        id: 'c4',
        title: 'Neon Dreams',
        description: 'Electronic synthwave melody, piano version.',
        genre: 'Electronic',
        bpm: 128,
        coverEmoji: '💜',
        notes: _sampleNotes1(),
      ),
    ),
  ];
}

List<NoteEvent> _sampleNotes1() => [
  NoteEvent(note: 'C', octave: 4, startBeat: 0, duration: 1.0),
  NoteEvent(note: 'E', octave: 4, startBeat: 1, duration: 0.5),
  NoteEvent(note: 'G', octave: 4, startBeat: 1.5, duration: 0.5),
  NoteEvent(note: 'A', octave: 4, startBeat: 2, duration: 1.0),
  NoteEvent(note: 'F', octave: 4, startBeat: 3, duration: 0.5),
  NoteEvent(note: 'G', octave: 4, startBeat: 3.5, duration: 0.5),
  NoteEvent(note: 'E', octave: 4, startBeat: 4, duration: 2.0),
];

List<NoteEvent> _sampleNotes2() => [
  NoteEvent(note: 'G', octave: 3, startBeat: 0, duration: 0.25),
  NoteEvent(note: 'A', octave: 3, startBeat: 0.5, duration: 0.25),
  NoteEvent(note: 'C', octave: 4, startBeat: 1, duration: 0.5),
  NoteEvent(note: 'E', octave: 4, startBeat: 1.5, duration: 0.25),
  NoteEvent(note: 'D', octave: 4, startBeat: 2, duration: 0.5),
  NoteEvent(note: 'B', octave: 3, startBeat: 2.5, duration: 0.5),
  NoteEvent(note: 'G', octave: 3, startBeat: 3, duration: 1.0),
];

List<NoteEvent> _sampleNotes3() => [
  NoteEvent(note: 'C', octave: 4, startBeat: 0, duration: 0.5),
  NoteEvent(note: 'D', octave: 4, startBeat: 0.5, duration: 0.5),
  NoteEvent(note: 'E', octave: 4, startBeat: 1, duration: 0.5),
  NoteEvent(note: 'F', octave: 4, startBeat: 1.5, duration: 0.5),
  NoteEvent(note: 'G', octave: 4, startBeat: 2, duration: 1.0),
  NoteEvent(note: 'E', octave: 4, startBeat: 3, duration: 0.5),
  NoteEvent(note: 'C', octave: 4, startBeat: 3.5, duration: 1.0),
];
