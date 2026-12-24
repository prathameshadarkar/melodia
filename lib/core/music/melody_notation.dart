import 'note.dart';
import 'pitch.dart';

/// Parses a compact text notation into notes, for the built-in melodies and
/// demo pieces.
///
/// Each token is `pitches:beats`. Pitches are note names with an octave,
/// sharps written `s` (`Fs4`); join several with `+` for a chord; `r` is a
/// rest. Bars (`|`) are ignored and only help readability.
///
///     melody('C4:1 E4:1 G4:2 | C4+E4+G4:4 | r:1 Fs4:.5')
List<Note> melody(String source, {int velocity = 96, double start = 0}) {
  final notes = <Note>[];
  var beat = start;
  for (final token in source.split(RegExp(r'\s+'))) {
    if (token.isEmpty || token == '|') continue;
    final parts = token.split(':');
    if (parts.length != 2) throw FormatException('Bad melody token "$token"');
    final length = double.parse(parts[1].startsWith('.') ? '0${parts[1]}' : parts[1]);
    if (parts[0] != 'r') {
      for (final name in parts[0].split('+')) {
        notes.add(
          Note(pitch: _parsePitch(name), start: beat, duration: length, velocity: velocity),
        );
      }
    }
    beat += length;
  }
  return notes;
}

/// Merges several lines that play at the same time (melody plus bass).
List<Note> voices(List<List<Note>> parts) => sortedNotes(parts.expand((p) => p));

final _pitchPattern = RegExp(r'^([A-G])(s?)(-?\d)$');

int _parsePitch(String name) {
  final m = _pitchPattern.firstMatch(name);
  if (m == null) throw FormatException('Bad pitch "$name"');
  final pitch = pitchFromLegacy('${m[1]}${m[2] == 's' ? '#' : ''}', int.parse(m[3]!));
  if (pitch == null) throw FormatException('Bad pitch "$name"');
  return pitch;
}
