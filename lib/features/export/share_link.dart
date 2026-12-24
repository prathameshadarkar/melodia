import 'dart:convert';
import 'dart:io';

import '../../core/models/composition.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';

/// Share links carry a whole composition inside the link itself, so no
/// server is needed: `melodia://app/import?d=<data>`, where the data is the
/// composition as compact JSON, gzipped, in URL-safe base64.
abstract final class ShareLink {
  static const scheme = 'melodia';
  static const host = 'app';
  static const path = '/import';

  /// Longest link we will produce. Longer ones get mangled by messengers.
  static const maxLength = 6000;

  static const _maxNotes = 5000;

  /// The link for [c], or null if the piece is too long to fit in one.
  static String? encode(Composition c) {
    final json = jsonEncode({
      'v': 1,
      't': c.title,
      if (c.description.isNotEmpty) 'd': c.description,
      'g': c.genre,
      'b': c.bpm,
      'n': c.beatsPerBar,
      'u': c.beatUnit,
      'i': c.instrument.id,
      'e': c.coverEmoji,
      'k': ?c.keyRoot,
      's': ?c.scale,
      // [pitch, start, length, velocity], times in thousandths of a beat.
      'x': [
        for (final n in c.notes)
          [n.pitch, (n.start * 1000).round(), (n.duration * 1000).round(), n.velocity],
      ],
    });
    final data = base64Url.encode(gzip.encode(utf8.encode(json))).replaceAll('=', '');
    final link = Uri(
      scheme: scheme,
      host: host,
      path: path,
      queryParameters: {'d': data},
    ).toString();
    return link.length > maxLength ? null : link;
  }

  /// Reads the `d` parameter of a share link. Returns null for anything that
  /// isn't a readable Melodia piece: links come from outside, so nothing in
  /// them is trusted.
  static Composition? decode(String? data, {DateTime? now}) {
    if (data == null || data.isEmpty || data.length > maxLength * 2) return null;
    try {
      final padded = data.padRight((data.length + 3) ~/ 4 * 4, '=');
      final json = jsonDecode(utf8.decode(gzip.decode(base64Url.decode(padded))));
      if (json is! Map || json['v'] != 1) return null;
      final title = json['t'], raw = json['x'];
      if (title is! String || raw is! List || raw.length > _maxNotes) return null;
      final notes = <Note>[];
      for (final item in raw) {
        if (item is! List || item.length < 3) continue;
        final p = item[0], s = item[1], d = item[2];
        final v = item.length > 3 ? item[3] : 100;
        if (p is! int || s is! int || d is! int || v is! int) continue;
        if (p < 0 || p > 127 || s < 0 || d <= 0) continue;
        notes.add(
          Note(
            // A link made elsewhere may hold notes the samples don't cover;
            // an octave away they can still be heard and edited.
            pitch: foldPitch(p),
            start: s / 1000,
            duration: d / 1000,
            velocity: v.clamp(1, 127),
          ),
        );
      }
      final at = now ?? DateTime.now();
      int number(Object? v, int fallback, int min, int max) =>
          v is int ? v.clamp(min, max) : fallback;
      final unit = json['u'];
      final key = json['k'];
      return Composition(
        id: 'shared',
        title: title.length > 80 ? title.substring(0, 80) : title,
        description: json['d'] is String ? json['d'] as String : '',
        genre: json['g'] is String ? json['g'] as String : 'Other',
        bpm: number(json['b'], 120, 30, 300),
        beatsPerBar: number(json['n'], 4, 1, 16),
        beatUnit: const [1, 2, 4, 8, 16].contains(unit) ? unit as int : 4,
        instrument: Instrument.byId(json['i'] is String ? json['i'] as String : null),
        coverEmoji: json['e'] is String ? json['e'] as String : '🎵',
        keyRoot: key is int ? key % 12 : null,
        scale: json['s'] is String ? json['s'] as String : null,
        notes: sortedNotes(notes),
        createdAt: at,
        updatedAt: at,
      );
    } on Object {
      // Not base64, not gzip, not JSON, or not shaped like a piece.
      return null;
    }
  }
}

/// A safe file name for an exported piece: "My First Melody" → "my-first-melody".
String exportFileStem(String title) {
  final stem = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return stem.isEmpty ? 'melody' : (stem.length > 40 ? stem.substring(0, 40) : stem);
}
