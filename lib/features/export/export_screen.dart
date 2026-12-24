import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/midi_writer.dart';
import '../../core/music/wav_renderer.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'share_gateway.dart';
import 'share_link.dart';

/// Where exported files are written before sharing. Overridden in tests.
final exportDirectoryProvider = Provider<Future<Directory> Function()>((ref) {
  return () async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'exports'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  };
});

/// Export and share: a MIDI file, a WAV rendered on the phone, or a link
/// that carries the piece inside it.
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key, required this.compositionId});

  final String compositionId;

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  bool _rendering = false;
  String? _lastFile;

  Rect? _origin(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  Future<File> _write(String name, Uint8List bytes) async {
    final dir = await ref.read(exportDirectoryProvider)();
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  String _size(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  Future<void> _shareMidi(Composition c, BuildContext anchor) async {
    final origin = _origin(anchor);
    final bytes = writeMidiFile(
      notes: c.notes,
      bpm: c.bpm.toDouble(),
      beatsPerBar: c.beatsPerBar,
      beatUnit: c.beatUnit,
      program: c.instrument.gmProgram,
      title: c.title,
    );
    final file = await _write('${exportFileStem(c.title)}.mid', bytes);
    if (!mounted) return;
    setState(() => _lastFile = '${p.basename(file.path)}, ${_size(bytes.length)}');
    await ref
        .read(shareGatewayProvider)
        .shareFile(file.path, mimeType: 'audio/midi', subject: c.title, origin: origin);
  }

  Future<void> _shareWav(Composition c, BuildContext anchor) async {
    final origin = _origin(anchor);
    setState(() => _rendering = true);
    try {
      final bytes = await compute(
        renderWavFile,
        WavRenderJob(notes: c.notes, bpm: c.bpm.toDouble(), instrument: c.instrument),
      );
      final file = await _write('${exportFileStem(c.title)}.wav', bytes);
      if (!mounted) return;
      setState(() => _lastFile = '${p.basename(file.path)}, ${_size(bytes.length)}');
      await ref
          .read(shareGatewayProvider)
          .shareFile(file.path, mimeType: 'audio/wav', subject: c.title, origin: origin);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not render the audio. Try again.');
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(compositionProvider(widget.compositionId));
    final c = async.value;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Export and share')),
        body: async.isLoading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Not found',
                message: 'This piece is no longer here.',
              ),
      );
    }
    final empty = c.notes.isEmpty;
    final link = empty ? null : ShareLink.encode(c);
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(title: const Text('Export and share')),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.title, style: context.serif(26)),
                    const SizedBox(height: 4),
                    Text(
                      empty
                          ? 'This piece has no notes yet, so there is nothing to export.'
                          : '${c.notes.length} ${c.notes.length == 1 ? 'note' : 'notes'}, '
                                '${c.formattedDuration} long',
                      style: context.text.bodyMedium,
                    ),
                  ],
                ),
              ),
              const Divider(),
              _Option(
                icon: Icons.queue_music_rounded,
                title: 'MIDI file',
                body:
                    'For notation apps and music software. Keeps every note, the tempo '
                    'and the time signature.',
                action: Builder(
                  builder: (anchor) => FilledButton.icon(
                    onPressed: empty ? null : () => _shareMidi(c, anchor),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('Share .mid'),
                  ),
                ),
              ),
              _Option(
                icon: Icons.graphic_eq_rounded,
                title: 'WAV audio',
                body:
                    'Rendered on your phone with the ${c.instrument.label.toLowerCase()} '
                    'sound. Plays anywhere. Reverb is not included.',
                action: Builder(
                  builder: (anchor) => FilledButton.icon(
                    onPressed: empty || _rendering ? null : () => _shareWav(c, anchor),
                    icon: _rendering
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(_rendering ? 'Rendering' : 'Render and share'),
                  ),
                ),
              ),
              _Option(
                icon: Icons.link_rounded,
                title: 'Link',
                body: empty || link != null
                    ? 'Opens this piece in Melodia on another phone. The notes travel '
                          'inside the link, so nothing is uploaded.'
                    : 'This piece is too long to fit in a link. Share the MIDI file instead.',
                action: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Builder(
                      builder: (anchor) => FilledButton.icon(
                        onPressed: link == null
                            ? null
                            : () => ref
                                  .read(shareGatewayProvider)
                                  .shareText(
                                    '${c.title}, made with Melodia\n$link',
                                    subject: c.title,
                                    origin: _origin(anchor),
                                  ),
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('Share link'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: link == null
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: link));
                              if (context.mounted) showSnack(context, 'Link copied');
                            },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
              ),
              if (_lastFile != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 18, color: colors.success),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Created $_lastFile', style: context.text.bodySmall)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return ListRow(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, color: context.colors.primaryText),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.serif(20)),
                const SizedBox(height: 4),
                Text(body, style: context.text.bodyMedium),
                const SizedBox(height: 12),
                action,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
