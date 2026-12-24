import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/composition.dart';
import '../../core/music/midi_reader.dart';

/// A file the user chose, already read into memory.
class PickedMidiFile {
  const PickedMidiFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Lets the user choose a MIDI file. Screens use this rather than the picker
/// plugin, so tests can swap in a fake.
abstract class MidiFilePicker {
  /// Null if they cancelled. Throws a [FormatException] with a message fit
  /// to show if the file is far too large to be a melody.
  Future<PickedMidiFile?> pick();
}

class DeviceMidiFilePicker implements MidiFilePicker {
  const DeviceMidiFilePicker();

  /// MIDI files are tiny: a long piano piece is under 100 KB.
  static const int _maxBytes = 8 * 1024 * 1024;

  @override
  Future<PickedMidiFile?> pick() async {
    // Android filters by the type each app reports for a file, and MIDI
    // files turn up under half a dozen of them (or none), which would grey
    // out files that are fine. So there any file may be chosen, and the
    // reader says so if it isn't MIDI.
    final file = Platform.isAndroid
        ? await FilePicker.pickFile()
        : await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: const ['mid', 'midi'],
          );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > _maxBytes) {
      throw const FormatException('That file is too large to be a MIDI melody.');
    }
    // Read through the picker: on Android the file may have no path at all.
    return PickedMidiFile(name: file.name, bytes: await file.readAsBytes());
  }
}

final midiFilePickerProvider = Provider<MidiFilePicker>((ref) => const DeviceMidiFilePicker());

/// A piece read from a file, shown for approval before it is saved.
class FileImport {
  const FileImport({required this.piece, required this.remarks});

  final Composition piece;

  /// What was changed or left out to fit Melodia, one sentence each.
  final List<String> remarks;
}

/// Turns what [readMidiFile] found into a piece and a plain account of what
/// was changed. [fileName] names the piece when the file itself doesn't.
FileImport fileImportFromMidi(MidiImport midi, {required String fileName, DateTime? now}) {
  final at = now ?? DateTime.now();
  var title = midi.title ?? _withoutExtension(fileName);
  if (title.length > 80) title = title.substring(0, 80);
  String count(int n, String one, String many) => n == 1 ? one : '$n $many';
  return FileImport(
    piece: Composition(
      id: 'midi-file',
      title: title.isEmpty ? 'Imported melody' : title,
      bpm: midi.bpm,
      beatsPerBar: midi.beatsPerBar,
      beatUnit: midi.beatUnit,
      instrument: midi.instrument,
      notes: midi.notes,
      createdAt: at,
      updatedAt: at,
    ),
    remarks: [
      if (midi.tracksWithNotes > 1)
        'Its ${midi.tracksWithNotes} tracks are merged into one line of notes.',
      if (midi.hasTempoChanges)
        'The file changes tempo along the way. Only the first tempo, ${midi.bpm} BPM, is kept.',
      if (midi.drumNotesSkipped > 0)
        '${count(midi.drumNotesSkipped, 'One drum note is', 'drum notes are')} left out, '
            'because Melodia has no drum sounds.',
      if (midi.notesMovedByOctaves > 0)
        '${count(midi.notesMovedByOctaves, 'One note', 'notes')} outside C2 to C7 '
            '${midi.notesMovedByOctaves == 1 ? 'is' : 'are'} moved by whole octaves '
            'so ${midi.notesMovedByOctaves == 1 ? 'it' : 'they'} can be played.',
    ],
  );
}

String _withoutExtension(String name) {
  final base = name.split(RegExp(r'[/\\]')).last.trim();
  final dot = base.lastIndexOf('.');
  return (dot > 0 ? base.substring(0, dot) : base).trim();
}
