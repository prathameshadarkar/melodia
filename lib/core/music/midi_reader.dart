import 'dart:convert';
import 'dart:typed_data';

import 'instrument.dart';
import 'note.dart';
import 'pitch.dart';

/// What was read from a Standard MIDI File, and what had to be left out or
/// changed to fit Melodia, so the user can be told.
class MidiImport {
  const MidiImport({
    required this.notes,
    required this.bpm,
    required this.beatsPerBar,
    required this.beatUnit,
    required this.instrument,
    this.title,
    this.tracksWithNotes = 1,
    this.drumNotesSkipped = 0,
    this.notesMovedByOctaves = 0,
    this.hasTempoChanges = false,
  });

  /// Sorted; pitches already folded into the range the samples cover.
  final List<Note> notes;

  /// The first tempo in the file (120 if it has none).
  final int bpm;
  final int beatsPerBar;
  final int beatUnit;

  /// Nearest of the three built-in instruments to the file's first program.
  final Instrument instrument;

  /// The first track name, if the file has one.
  final String? title;

  /// How many of the file's tracks had notes; they are merged into one line.
  final int tracksWithNotes;

  /// Notes on the percussion channel, which Melodia has no sounds for.
  final int drumNotesSkipped;

  /// Notes above C7 or below C2, moved by whole octaves to stay playable.
  final int notesMovedByOctaves;

  /// True when the tempo changes during the piece; only the first is kept.
  final bool hasTempoChanges;
}

/// The most notes a file may bring in: the same ceiling as a shared link.
const int kMaxImportedNotes = 5000;

/// Reads a Standard MIDI File (format 0, 1 or 2) in pure Dart.
///
/// All tracks are merged into one line of notes. Throws a [FormatException]
/// whose message can be shown to the user when the bytes aren't a MIDI file
/// Melodia can use.
MidiImport readMidiFile(Uint8List bytes, {int maxNotes = kMaxImportedNotes}) {
  final r = _Reader(bytes);
  if (bytes.length < 14 || r.tag() != 'MThd') {
    throw const FormatException('This is not a MIDI file.');
  }
  final headerLength = r.u32();
  if (headerLength < 6) throw const FormatException('This MIDI file has a damaged header.');
  r.u16(); // format: tracks are merged whichever it is
  r.u16(); // track count: the chunks themselves are counted instead
  final division = r.u16();
  r.skip(headerLength - 6);
  if (division & 0x8000 != 0) {
    throw const FormatException(
      'This MIDI file is timed in film frames rather than beats, which Melodia cannot read.',
    );
  }
  if (division == 0) throw const FormatException('This MIDI file has a damaged header.');

  final notes = <Note>[];
  String? title;
  int? firstTempo; // microseconds per beat
  var tempoCount = 0;
  int? beatsPerBar, beatUnit;
  int? program;
  var drums = 0;
  var tracks = 0;
  var tracksWithNotes = 0;

  while (r.remaining >= 8) {
    final tag = r.tag();
    final length = r.u32();
    if (length > r.remaining) throw const FormatException('This MIDI file is cut short.');
    if (tag != 'MTrk') {
      r.skip(length); // an unknown chunk: the standard says to ignore it
      continue;
    }
    tracks++;
    final notesBefore = notes.length;
    final end = r.offset + length;
    var tick = 0;
    var status = 0;
    // Open notes by (channel, pitch): start tick and velocity, oldest first.
    final open = <int, List<(int, int)>>{};

    void close(int channel, int pitch, int atTick) {
      final stack = open[channel << 8 | pitch];
      if (stack == null || stack.isEmpty) return;
      final (start, velocity) = stack.removeAt(0);
      if (channel == 9) {
        drums++;
        return;
      }
      final length = atTick - start;
      notes.add(
        Note(
          pitch: pitch,
          start: start / division,
          // A zero-length note still makes a sound.
          duration: length > 0 ? length / division : 1 / 32,
          velocity: velocity,
        ),
      );
      if (notes.length > maxNotes) {
        throw FormatException(
          'This MIDI file has more notes than Melodia can open (the limit is $maxNotes).',
        );
      }
    }

    while (r.offset < end) {
      tick += r.vlq();
      var first = r.u8();
      if (first & 0x80 != 0) {
        status = first;
        // Channel messages keep "running status"; meta and sysex do not.
        if (status < 0xF0) first = r.data();
      } else if (status < 0x80 || status >= 0xF0) {
        throw const FormatException('This MIDI file is damaged.');
      }

      if (status == 0xFF) {
        final type = r.u8();
        final data = r.bytes(r.vlq());
        if (type == 0x51 && data.length == 3) {
          tempoCount++;
          firstTempo ??= data[0] << 16 | data[1] << 8 | data[2];
        } else if (type == 0x58 && data.length >= 2) {
          beatsPerBar ??= data[0];
          beatUnit ??= 1 << data[1];
        } else if (type == 0x03 && title == null && data.isNotEmpty) {
          final name = utf8.decode(data, allowMalformed: true).trim();
          if (name.isNotEmpty) title = name;
        } else if (type == 0x2F) {
          break;
        }
        continue;
      }
      if (status == 0xF0 || status == 0xF7) {
        r.skip(r.vlq());
        continue;
      }
      if (status > 0xF0) throw const FormatException('This MIDI file is damaged.');

      final channel = status & 0x0F;
      switch (status & 0xF0) {
        case 0x90:
          final velocity = r.data();
          if (velocity == 0) {
            // A note-on with velocity 0 is a note-off.
            close(channel, first, tick);
          } else {
            open.putIfAbsent(channel << 8 | first, () => []).add((tick, velocity));
          }
        case 0x80:
          r.data();
          close(channel, first, tick);
        case 0xC0:
          if (channel != 9) program ??= first;
        case 0xD0:
          break; // channel pressure: one data byte, already read
        default:
          r.data(); // aftertouch, controller, pitch bend: two data bytes
      }
    }
    // Notes never released ring until the end of their track.
    for (final key in open.keys.toList()) {
      while (open[key]!.isNotEmpty) {
        close(key >> 8, key & 0xFF, tick);
      }
    }
    r.offset = end;
    if (notes.length > notesBefore) tracksWithNotes++;
  }
  if (tracks == 0) throw const FormatException('This MIDI file has no tracks.');

  var moved = 0;
  final folded = <Note>[];
  for (final n in notes) {
    if (n.pitch < kLowestPitch || n.pitch > kHighestPitch) {
      moved++;
      folded.add(n.copyWith(pitch: foldPitch(n.pitch)));
    } else {
      folded.add(n);
    }
  }
  final micros = firstTempo ?? 500000;
  final unit = beatUnit ?? 4;
  return MidiImport(
    notes: sortedNotes(folded),
    bpm: (60e6 / micros).round().clamp(30, 300),
    beatsPerBar: (beatsPerBar ?? 4).clamp(1, 16),
    beatUnit: const [1, 2, 4, 8, 16].contains(unit) ? unit : 4,
    instrument: _instrumentFor(program),
    title: title,
    tracksWithNotes: tracksWithNotes,
    drumNotesSkipped: drums,
    notesMovedByOctaves: moved,
    hasTempoChanges: tempoCount > 1,
  );
}

/// The built-in instrument closest to a General MIDI program (0-based).
Instrument _instrumentFor(int? program) {
  if (program == null) return Instrument.piano;
  if (program == 4 || program == 5) return Instrument.epiano;
  // Organs, string ensembles, choirs and the synth pads all sustain.
  if ((program >= 16 && program <= 23) || (program >= 48 && program <= 54)) return Instrument.pad;
  if (program >= 88 && program <= 95) return Instrument.pad;
  return Instrument.piano;
}

class _Reader {
  _Reader(this._b);

  final Uint8List _b;
  int offset = 0;

  int get remaining => _b.length - offset;

  int u8() {
    if (offset >= _b.length) throw const FormatException('This MIDI file is cut short.');
    return _b[offset++];
  }

  /// A data byte of a channel message: always below 128. Anything else
  /// means the file is damaged, and reading on would invent notes.
  int data() {
    final byte = u8();
    if (byte & 0x80 != 0) throw const FormatException('This MIDI file is damaged.');
    return byte;
  }

  int u16() => u8() << 8 | u8();

  int u32() => u8() << 24 | u8() << 16 | u8() << 8 | u8();

  String tag() => String.fromCharCodes(bytes(4));

  Uint8List bytes(int n) {
    if (n < 0 || n > remaining) throw const FormatException('This MIDI file is cut short.');
    final out = Uint8List.sublistView(_b, offset, offset + n);
    offset += n;
    return out;
  }

  void skip(int n) => bytes(n);

  /// Variable-length quantity: seven bits a byte, at most four bytes.
  int vlq() {
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final byte = u8();
      value = value << 7 | (byte & 0x7F);
      if (byte & 0x80 == 0) return value;
    }
    throw const FormatException('This MIDI file is damaged.');
  }
}
