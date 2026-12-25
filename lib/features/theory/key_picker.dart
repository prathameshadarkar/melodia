import 'package:flutter/material.dart';

import '../../core/music/pitch.dart';
import '../../core/music/theory.dart';
import '../../core/theme/app_theme.dart';
import 'chord_insert.dart';

/// What the key sheet hands back: a key, or "no key".
class KeyChoice {
  const KeyChoice(int this.root, ScaleType this.scale);
  const KeyChoice.none() : root = null, scale = null;

  /// Pitch class 0..11, or null for no key.
  final int? root;
  final ScaleType? scale;

  bool get isNone => root == null;
}

/// The two keys a key signature can stand for: its major key and the minor
/// key that shares its notes. [fifths] counts sharps, or flats if negative.
List<(int, ScaleType)> keysOfSignature(int fifths) {
  final major = (fifths * 7) % 12;
  return [(major, ScaleType.major), ((major + 9) % 12, ScaleType.minor)];
}

/// Asks for the key of a piece. Returns null if the sheet is dismissed.
///
/// [root] and [scale] are the piece's key now, if it has one. [suggestion]
/// is the key signature its notes fit best (see `fitKeySignature`), offered
/// as a shortcut; leave it null for a piece with no notes.
Future<KeyChoice?> pickKey(BuildContext context, {int? root, String? scale, int? suggestion}) {
  return showModalBottomSheet<KeyChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _KeySheet(
      root: root,
      scale: root == null ? null : ScaleType.byId(scale),
      suggestion: suggestion,
    ),
  );
}

class _KeySheet extends StatefulWidget {
  const _KeySheet({required this.root, required this.scale, required this.suggestion});

  final int? root;
  final ScaleType? scale;
  final int? suggestion;

  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  late int _root = widget.root ?? _suggested.first.$1;
  late ScaleType _scale = widget.scale ?? ScaleType.major;

  List<(int, ScaleType)> get _suggested => keysOfSignature(widget.suggestion ?? 0);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final suggested = widget.suggestion == null ? const <(int, ScaleType)>[] : _suggested;
    return SafeArea(
      child: ConstrainedBox(
        // Leave the top of the page showing, so it still reads as a sheet.
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The choices scroll; the two buttons under them stay in reach.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(header: true, child: Text('Key', style: context.serif(24))),
                    const SizedBox(height: 6),
                    Text(
                      'Sets the key signature in sheet music, and marks the notes of the scale on '
                      'the keyboard and in the note editor.',
                      style: context.text.bodyMedium!.copyWith(color: c.textSecondary),
                    ),
                    if (suggested.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('These notes fit', style: context.text.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (root, scale) in suggested)
                            ActionChip(
                              avatar: Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: c.primaryText,
                              ),
                              label: Text(keyName(root, scale)),
                              tooltip: 'Choose ${keySpoken(root, scale)}',
                              onPressed: () => setState(() {
                                _root = root;
                                _scale = scale;
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    Text('Root', style: context.text.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var root = 0; root < 12; root++)
                          Semantics(
                            label: pitchClassSpoken(root, flats: keyUsesFlats(root, _scale)),
                            excludeSemantics: true,
                            selected: root == _root,
                            button: true,
                            onTap: () => setState(() => _root = root),
                            child: ChoiceChip(
                              // Spelled as this root's key is written: Eb for a major
                              // scale, D# for a natural minor one.
                              label: Text(pitchClassName(root, flats: keyUsesFlats(root, _scale))),
                              selected: root == _root,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _root = root),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text('Scale', style: context.text.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final scale in ScaleType.all)
                          ChoiceChip(
                            label: Text(scale.name),
                            selected: scale.id == _scale.id,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _scale = scale),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: c.outline),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context, const KeyChoice.none()),
                    child: const Text('No key'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, KeyChoice(_root, _scale)),
                      child: Text(
                        'Use ${keyName(_root, _scale)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
