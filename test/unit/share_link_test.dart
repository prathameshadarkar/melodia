import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/features/export/share_link.dart';

void main() {
  final at = DateTime(2026, 12, 24);
  Composition piece({int notes = 8, String title = 'Sunrise Étude'}) => Composition(
    id: 'x',
    title: title,
    description: 'A short test piece.',
    genre: 'Jazz',
    bpm: 84,
    beatsPerBar: 3,
    beatUnit: 4,
    instrument: Instrument.epiano,
    coverEmoji: '🌅',
    keyRoot: 7,
    scale: 'dorian',
    notes: [
      for (var i = 0; i < notes; i++)
        Note(pitch: 60 + i % 24, start: i * 0.25, duration: 0.5, velocity: 80 + i % 40),
    ],
    createdAt: at,
    updatedAt: at,
  );

  test('a link round-trips the piece', () {
    final link = ShareLink.encode(piece())!;
    final uri = Uri.parse(link);
    expect(uri.scheme, 'melodia');
    expect(uri.host, 'app');
    expect(uri.path, '/import');
    final back = ShareLink.decode(uri.queryParameters['d'], now: at)!;
    final original = piece();
    expect(back.title, original.title);
    expect(back.description, original.description);
    expect(back.genre, 'Jazz');
    expect(back.bpm, 84);
    expect(back.timeSignature, '3/4');
    expect(back.instrument, Instrument.epiano);
    expect(back.coverEmoji, '🌅');
    expect(back.keyRoot, 7);
    expect(back.scale, 'dorian');
    expect(back.notes, original.notes);
  });

  test('links only use URL-safe characters', () {
    final data = Uri.parse(ShareLink.encode(piece(notes: 200))!).queryParameters['d']!;
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(data), isTrue);
  });

  test('a piece too long for a link gives null rather than a broken link', () {
    expect(ShareLink.encode(piece(notes: 4000)), isNull);
    expect(ShareLink.encode(piece(notes: 300)), isNotNull);
  });

  test('garbage, truncated and foreign data all decode to null', () {
    final data = Uri.parse(ShareLink.encode(piece())!).queryParameters['d']!;
    expect(ShareLink.decode(null), isNull);
    expect(ShareLink.decode(''), isNull);
    expect(ShareLink.decode('not-a-link'), isNull);
    expect(ShareLink.decode(data.substring(0, data.length ~/ 2)), isNull);
    expect(ShareLink.decode('${data}AAAA'), isNull);
    expect(ShareLink.decode('A' * 20000), isNull);
  });

  test('file names are safe', () {
    expect(exportFileStem('My First Melody'), 'my-first-melody');
    expect(exportFileStem('  Été / "Nuit" #3  '), 't-nuit-3');
    expect(exportFileStem('🎹🎹'), 'melody');
    expect(exportFileStem('a' * 80).length, 40);
  });
}
