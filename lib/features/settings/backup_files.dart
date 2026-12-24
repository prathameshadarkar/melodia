import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// A file the user chose, already read as text.
class PickedTextFile {
  const PickedTextFile({required this.name, required this.contents});

  final String name;
  final String contents;
}

/// Getting backup files out of and into the app. Screens use this rather
/// than the file, share and picker plugins, so tests can swap in a fake.
abstract class BackupFiles {
  /// Writes [contents] to [fileName] in the temporary folder and opens the
  /// system share sheet for it. [origin] is where the sheet is anchored on
  /// tablets: the bounds of the control that was tapped.
  Future<void> shareJson({required String fileName, required String contents, Rect? origin});

  /// Lets the user choose a `.json` file. Null if they cancelled. Throws a
  /// [FormatException] with a message fit to show if the file can't be a
  /// backup (not text, or far too large).
  Future<PickedTextFile?> pickJson();
}

/// [BackupFiles] on path_provider, share_plus and file_picker.
class DeviceBackupFiles implements BackupFiles {
  const DeviceBackupFiles();

  /// Larger than any real backup; stops a wrong pick from filling memory.
  static const int _maxBytes = 64 * 1024 * 1024;

  @override
  Future<void> shareJson({required String fileName, required String contents, Rect? origin}) async {
    final directory = await getTemporaryDirectory();
    final file = File(p.join(directory.path, fileName));
    await file.writeAsString(contents, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json', name: fileName)],
        subject: 'Melodia backup',
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  Future<PickedTextFile?> pickJson() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > _maxBytes) {
      throw const FormatException('That file is too large to be a Melodia backup.');
    }
    // Read through the picker: on Android the file may have no path at all.
    final bytes = await file.readAsBytes();
    try {
      return PickedTextFile(name: file.name, contents: utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('That file is not text, so it is not a Melodia backup.');
    }
  }
}

final backupFilesProvider = Provider<BackupFiles>((ref) => const DeviceBackupFiles());
