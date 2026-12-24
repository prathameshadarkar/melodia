import 'dart:convert';
import 'dart:typed_data';

import 'note.dart';

/// Writes a Standard MIDI File (format 0, one track) in pure Dart.
///
/// [beatUnit] is the time-signature denominator and must be a power of two.
/// [program] is a General MIDI program number, 0..127.
Uint8List writeMidiFile({
  required Iterable<Note> notes,
  required double bpm,
  int beatsPerBar = 4,
  int beatUnit = 4,
  int program = 0,
  String? title,
  int ticksPerBeat = 480,
}) {
  assert(bpm > 0);
  assert(ticksPerBeat > 0 && ticksPerBeat < 0x8000);

  // (tick, order, bytes). Offs sort before ons on the same tick so a
  // repeated note is released before it is struck again.
  final events = <({int tick, int order, List<int> bytes})>[];
  for (final n in notes) {
    final on = (n.start * ticksPerBeat).round();
    var off = (n.end * ticksPerBeat).round();
    if (off <= on) off = on + 1;
    final pitch = n.pitch.clamp(0, 127);
    events.add((tick: on, order: 1, bytes: [0x90, pitch, n.velocity.clamp(1, 127)]));
    events.add((tick: off, order: 0, bytes: [0x80, pitch, 0]));
  }
  events.sort((a, b) {
    final c = a.tick.compareTo(b.tick);
    return c != 0 ? c : a.order.compareTo(b.order);
  });

  final track = BytesBuilder();
  void meta(int type, List<int> data) {
    track.addByte(0); // delta time
    track.add([0xFF, type]);
    track.add(_vlq(data.length));
    track.add(data);
  }

  if (title != null && title.isNotEmpty) meta(0x03, utf8.encode(title));
  final microsPerBeat = (60e6 / bpm).round().clamp(1, 0xFFFFFF);
  meta(0x51, [
    (microsPerBeat >> 16) & 0xFF,
    (microsPerBeat >> 8) & 0xFF,
    microsPerBeat & 0xFF,
  ]);
  meta(0x58, [beatsPerBar.clamp(1, 255), _log2(beatUnit), 24, 8]);
  track.add([0, 0xC0, program.clamp(0, 127)]);

  var last = 0;
  for (final e in events) {
    track.add(_vlq(e.tick - last));
    track.add(e.bytes);
    last = e.tick;
  }
  track.add([0, 0xFF, 0x2F, 0]); // end of track

  final body = track.toBytes();
  final out = BytesBuilder();
  out.add(ascii.encode('MThd'));
  out.add(_u32(6));
  out.add(_u16(0)); // format 0
  out.add(_u16(1)); // one track
  out.add(_u16(ticksPerBeat));
  out.add(ascii.encode('MTrk'));
  out.add(_u32(body.length));
  out.add(body);
  return out.toBytes();
}

/// MIDI variable-length quantity: 7 bits per byte, high bit set on all but
/// the last.
List<int> _vlq(int value) {
  assert(value >= 0);
  final bytes = <int>[value & 0x7F];
  value >>= 7;
  while (value > 0) {
    bytes.insert(0, (value & 0x7F) | 0x80);
    value >>= 7;
  }
  return bytes;
}

int _log2(int v) {
  var p = 0;
  while (v > 1) {
    v >>= 1;
    p++;
  }
  return p;
}

List<int> _u16(int v) => [(v >> 8) & 0xFF, v & 0xFF];

List<int> _u32(int v) => [
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];
