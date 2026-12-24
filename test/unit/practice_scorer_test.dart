import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/practice/practice_scorer.dart';

void main() {
  // 60 bpm: one beat is one second, so windows are 0.09 and 0.22 beats.
  PracticeScorer scorer(List<Note> notes) => PracticeScorer(notes, bpm: 60);

  const tune = [
    Note(pitch: 60, start: 0, duration: 1),
    Note(pitch: 62, start: 1, duration: 1),
    Note(pitch: 64, start: 2, duration: 1),
    Note(pitch: 60, start: 3, duration: 1),
  ];

  test('on-time presses are perfect, slightly off are good', () {
    final s = scorer(tune);
    expect(s.press(60, 0.05), Judgement.perfect);
    expect(s.press(62, 1.15), Judgement.good);
    expect(s.press(64, 1.85), Judgement.good, reason: 'early counts too');
    expect(s.press(60, 3.0), Judgement.perfect);
    expect(s.isComplete, isTrue);
    expect(s.accuracy, 1);
    expect(s.perfect, 2);
    expect(s.good, 2);
  });

  test('a wrong key or a press far from any note is an extra note', () {
    final s = scorer(tune);
    expect(s.press(61, 0), Judgement.extra);
    expect(s.press(62, 0.4), Judgement.extra, reason: 'right key, far too early');
    expect(s.extra, 2);
    expect(s.resultAt(0), isNull, reason: 'the real note is still waiting');
  });

  test('notes that go by unplayed are missed', () {
    final s = scorer(tune);
    expect(s.advance(0.2), 0, reason: 'still inside the window');
    expect(s.advance(0.3), 1);
    expect(s.resultAt(0), Judgement.miss);
    s.advance(10);
    expect(s.missed, 4);
    expect(s.isComplete, isTrue);
    expect(s.accuracy, 0);
  });

  test('a repeated pitch matches the nearer note, each only once', () {
    final s = scorer(const [
      Note(pitch: 60, start: 0, duration: 0.2),
      Note(pitch: 60, start: 0.3, duration: 0.2),
    ]);
    expect(s.press(60, 0.28), Judgement.perfect);
    expect(s.resultAt(1), Judgement.perfect);
    expect(s.resultAt(0), isNull);
    expect(s.press(60, 0.1), Judgement.good);
    expect(s.press(60, 0.3), Judgement.extra, reason: 'both already played');
  });

  test('chords: each pitch is scored separately', () {
    final s = scorer(const [
      Note(pitch: 60, start: 1, duration: 1),
      Note(pitch: 64, start: 1, duration: 1),
      Note(pitch: 67, start: 1, duration: 1),
    ]);
    expect(s.press(64, 1.0), Judgement.perfect);
    expect(s.press(60, 1.02), Judgement.perfect);
    s.advance(5);
    expect(s.missed, 1);
    expect(s.accuracy, closeTo(2 / 3, 1e-9));
  });

  test('mashing keys lowers accuracy', () {
    final s = scorer(tune);
    for (final n in tune) {
      s.press(n.pitch, n.start);
      s.press(n.pitch + 1, n.start);
    }
    expect(s.perfect, 4);
    expect(s.extra, 4);
    expect(s.accuracy, 0.5);
    expect(s.presses, 8);
  });

  group('choosePracticeRange', () {
    test('a tune that fits is centred on white keys', () {
      final r = choosePracticeRange(tune, 10);
      expect(r.contains(60) && r.contains(64), isTrue);
      expect(r.low % 12, isIn([0, 2, 4, 5, 7, 9, 11]));
      expect(r.high % 12, isIn([0, 2, 4, 5, 7, 9, 11]));
    });

    test('a two-hand piece keeps the hand with more notes', () {
      final notes = [
        const Note(pitch: 36, start: 0, duration: 4),
        const Note(pitch: 43, start: 0, duration: 4),
        for (var i = 0; i < 8; i++) Note(pitch: 72 + i % 5, start: i * 0.5, duration: 0.5),
      ];
      final r = choosePracticeRange(notes, 8);
      expect(r.contains(72) && r.contains(76), isTrue);
      expect(r.contains(36), isFalse);
    });

    test('an empty piece starts at middle C', () {
      final r = choosePracticeRange(const [], 10);
      expect(r.low, 60);
    });
  });

  test('presses during the count-in are not mistakes', () {
    final s = scorer(const [
      Note(pitch: 60, start: 0, duration: 1),
      Note(pitch: 62, start: 1, duration: 1),
    ]);
    // Finding the first note while the count-in runs.
    expect(s.press(64, -3.2), isNull);
    expect(s.press(60, -2.0), isNull, reason: 'right key, but far too early to be the note');
    expect(s.extra, 0);
    expect(s.presses, 0);
    // Slightly early on the first note still counts as playing it.
    expect(s.press(60, -0.1), isNotNull);
    expect(s.presses, 1);
    // Once the music has started, a wrong key is a wrong key.
    expect(s.press(70, 0.5), Judgement.extra);
    expect(s.extra, 1);
  });
}
