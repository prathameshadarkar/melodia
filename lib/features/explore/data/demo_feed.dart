import '../../../core/models/composition.dart';
import '../../../core/music/instrument.dart';
import '../../../core/music/melody_notation.dart';
import '../../../core/music/note.dart';

/// An invented person behind demo feed posts. None of these are real users:
/// Melodia has no server, and the Explore feed is seeded sample content.
class DemoAuthor {
  const DemoAuthor({
    required this.name,
    required this.handle,
    required this.bio,
    required this.emoji,
    required this.color,
  });

  final String name;
  final String handle;
  final String bio;
  final String emoji;
  final int color;
}

class DemoComment {
  const DemoComment(this.author, this.body, this.hoursAgo);

  final String author;
  final String body;
  final int hoursAgo;
}

/// One post in the Explore feed: a short piece written for the app.
class FeedPost {
  const FeedPost({
    required this.id,
    required this.author,
    required this.composition,
    required this.postedAt,
    required this.likes,
    this.comments = const [],
  });

  final String id;
  final DemoAuthor author;
  final Composition composition;
  final DateTime postedAt;

  /// Seeded like count (your own like is added on top).
  final int likes;

  /// Seeded demo comments, shown above anything you write.
  final List<DemoComment> comments;
}

const _sarah = DemoAuthor(
  name: 'Sarah Chen',
  handle: '@sarah.composes',
  bio: 'Late-night ambient sketches.',
  emoji: '🌙',
  color: 0xFF6C63FF,
);
const _marcus = DemoAuthor(
  name: 'Marcus Webb',
  handle: '@mwebb.keys',
  bio: 'Jazz and blues at the electric piano.',
  emoji: '☕',
  color: 0xFFE17055,
);
const _priya = DemoAuthor(
  name: 'Priya Nair',
  handle: '@priya.piano',
  bio: 'Small classical pieces before breakfast.',
  emoji: '🌅',
  color: 0xFF00B894,
);
const _liam = DemoAuthor(
  name: "Liam O'Brien",
  handle: '@liam.loops',
  bio: 'Arpeggios, pads and folk tunes.',
  emoji: '💜',
  color: 0xFFFF6584,
);

const List<DemoAuthor> kDemoAuthors = [_sarah, _marcus, _priya, _liam];

DemoAuthor? demoAuthorByHandle(String handle) {
  for (final a in kDemoAuthors) {
    if (a.handle == handle) return a;
  }
  return null;
}

/// The seeded feed, newest first. Times are relative to [now] so the feed
/// always looks recent.
List<FeedPost> demoFeed(DateTime now) {
  FeedPost post({
    required String id,
    required DemoAuthor author,
    required String title,
    required String description,
    required String genre,
    required int bpm,
    required Instrument instrument,
    required String emoji,
    required List<Note> notes,
    required int hoursAgo,
    required int likes,
    List<DemoComment> comments = const [],
    int beatsPerBar = 4,
  }) {
    final at = now.subtract(Duration(hours: hoursAgo));
    return FeedPost(
      id: id,
      author: author,
      postedAt: at,
      likes: likes,
      comments: comments,
      composition: Composition(
        id: id,
        title: title,
        description: description,
        genre: genre,
        bpm: bpm,
        beatsPerBar: beatsPerBar,
        instrument: instrument,
        coverEmoji: emoji,
        notes: notes,
        status: CompositionStatus.published,
        createdAt: at,
        updatedAt: at,
      ),
    );
  }

  return [
    post(
      id: 'demo-midnight-reverie',
      author: _sarah,
      title: 'Midnight Reverie',
      description: 'A late-night ambient piece I wrote during a power outage.',
      genre: 'Ambient',
      bpm: 72,
      instrument: Instrument.pad,
      emoji: '🌙',
      hoursAgo: 2,
      likes: 142,
      comments: const [
        DemoComment('Priya Nair', 'That last held chord is lovely.', 1),
        DemoComment('Liam O\'Brien', 'Pad sounds huge with reverb on.', 1),
      ],
      notes: voices([
        melody('A2+E3+A3:4 | F2+C3+F3:4 | C3+G3+C4:4 | G2+D3+G3:4', velocity: 78),
        melody('r:1 E4:1 A4:1 C5:1 | r:1 C5:1 A4:1 F4:1 | r:1 E4:1 G4:1 C5:1 | B4:2 G4:2'),
      ]),
    ),
    post(
      id: 'demo-coffee-shop-boogie',
      author: _marcus,
      title: 'Coffee Shop Boogie',
      description: 'Jazz vibes for your morning routine.',
      genre: 'Jazz',
      bpm: 132,
      instrument: Instrument.epiano,
      emoji: '☕',
      hoursAgo: 5,
      likes: 89,
      comments: const [DemoComment('Sarah Chen', 'Instant good mood.', 3)],
      notes: voices([
        melody(
          'G3:.5 A3:.5 C4:.5 D4:.5 E4:1 G4:.5 E4:.5 | D4:.5 C4:.5 A3:.5 C4:.5 D4:1 r:1 | '
          'G3:.5 A3:.5 C4:.5 E4:.5 G4:1 A4:.5 G4:.5 | E4:.5 D4:.5 C4:1 C4:2',
        ),
        melody('C3:2 A2:2 | D3:2 G2:2 | C3:2 A2:2 | F2:1 G2:1 C3:2', velocity: 84),
      ]),
    ),
    post(
      id: 'demo-sunrise-sonata',
      author: _priya,
      title: 'Sunrise Sonata',
      description: 'Inspired by the view from my balcony at 6am.',
      genre: 'Classical',
      bpm: 96,
      instrument: Instrument.piano,
      emoji: '🌅',
      hoursAgo: 26,
      likes: 231,
      comments: const [
        DemoComment('Marcus Webb', 'The rising line in bar three!', 20),
        DemoComment('Sarah Chen', 'Saved this one to practise.', 12),
      ],
      notes: voices([
        melody(
          'C4:.5 E4:.5 G4:.5 C5:.5 E5:1 D5:1 | C5:.5 B4:.5 A4:.5 G4:.5 A4:1 G4:1 | '
          'F4:.5 A4:.5 C5:.5 F5:.5 E5:1 D5:1 | C5:.5 D5:.5 E5:.5 D5:.5 C5:2',
        ),
        melody('C3+G3:4 | A2+E3:4 | F2+C3:4 | G2+D3:2 C3+G3:2', velocity: 76),
      ]),
    ),
    post(
      id: 'demo-neon-dreams',
      author: _liam,
      title: 'Neon Dreams',
      description: 'A synthwave arpeggio. Try it with the pad.',
      genre: 'Electronic',
      bpm: 124,
      instrument: Instrument.pad,
      emoji: '💜',
      hoursAgo: 50,
      likes: 57,
      notes: melody(
        'A3:.5 C4:.5 E4:.5 A4:.5 E4:.5 C4:.5 A3:.5 C4:.5 | '
        'F3:.5 A3:.5 C4:.5 F4:.5 C4:.5 A3:.5 F3:.5 A3:.5 | '
        'G3:.5 B3:.5 D4:.5 G4:.5 D4:.5 B3:.5 G3:.5 B3:.5 | '
        'E3:.5 Gs3:.5 B3:.5 E4:.5 B3:.5 Gs3:.5 E4:1',
      ),
    ),
    post(
      id: 'demo-riverside-reel',
      author: _liam,
      title: 'Riverside Reel',
      description: 'A quick folk reel in D. Faster than it looks.',
      genre: 'Folk',
      bpm: 150,
      instrument: Instrument.piano,
      emoji: '🎻',
      hoursAgo: 75,
      likes: 64,
      notes: melody(
        'D4:.5 Fs4:.5 A4:.5 Fs4:.5 D5:.5 A4:.5 Fs4:.5 A4:.5 | '
        'G4:.5 B4:.5 D5:.5 B4:.5 A4:.5 Fs4:.5 D4:1 | '
        'E4:.5 G4:.5 B4:.5 G4:.5 A4:.5 Cs5:.5 E5:.5 Cs5:.5 | D5:1 A4:1 D4:2',
      ),
    ),
    post(
      id: 'demo-slow-rain-blues',
      author: _marcus,
      title: 'Slow Rain Blues',
      description: 'Twelve bars would be too many. Here are four.',
      genre: 'Blues',
      bpm: 76,
      instrument: Instrument.epiano,
      emoji: '🌧️',
      hoursAgo: 120,
      likes: 118,
      comments: const [DemoComment('Liam O\'Brien', 'That flat fifth. Yes.', 90)],
      notes: voices([
        melody(
          'E4:1 G4:.5 A4:.5 As4:.5 B4:1.5 | D5:1 B4:.5 A4:.5 G4:2 | '
          'E4:1 G4:.5 A4:.5 B4:1 D5:1 | E5:3 r:1',
        ),
        melody('E2+B2:4 | A2+E3:4 | E2+B2:4 | B2+Fs3:2 E2+B2:2', velocity: 78),
      ]),
    ),
    post(
      id: 'demo-paper-boats',
      author: _priya,
      title: 'Paper Boats',
      description: 'A gentle pop tune in three. Hum along.',
      genre: 'Pop',
      bpm: 104,
      beatsPerBar: 3,
      instrument: Instrument.piano,
      emoji: '⛵',
      hoursAgo: 170,
      likes: 96,
      notes: voices([
        melody(
          'G4:1 A4:1 B4:1 | D5:2 B4:1 | A4:1 G4:1 E4:1 | G4:3 | '
          'E4:1 G4:1 A4:1 | B4:2 A4:1 | G4:1 E4:1 D4:1 | G4:3',
        ),
        melody(
          'G2+D3:3 | G2+D3:3 | C3+G3:3 | G2+D3:3 | C3+G3:3 | G2+D3:3 | D3+A3:3 | G2+D3:3',
          velocity: 74,
        ),
      ]),
    ),
  ];
}
