// lib/widgets/melody_roll.dart
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../utils/theme.dart';

/// A horizontal piano-roll style visualizer showing the recorded notes.
class MelodyRoll extends StatelessWidget {
  final Composition composition;
  final double currentBeat;
  final double height;

  const MelodyRoll({
    super.key,
    required this.composition,
    this.currentBeat = 0,
    this.height = 120,
  });

  static const _noteOrder = [
    'B', 'A#', 'A', 'G#', 'G', 'F#', 'F', 'E', 'D#', 'D', 'C#', 'C'
  ];

  @override
  Widget build(BuildContext context) {
    if (composition.notes.isEmpty) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: MelodiaTheme.surfaceCard,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: Text(
            'Press keys to record notes',
            style: TextStyle(color: MelodiaTheme.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: CustomPaint(
          painter: _MelodyRollPainter(
            notes: composition.notes,
            currentBeat: currentBeat,
            totalBeats: composition.totalBeats,
          ),
        ),
      ),
    );
  }
}

class _MelodyRollPainter extends CustomPainter {
  final List<NoteEvent> notes;
  final double currentBeat;
  final double totalBeats;

  _MelodyRollPainter({
    required this.notes,
    required this.currentBeat,
    required this.totalBeats,
  });

  static const _allNotes = [
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = MelodiaTheme.surfaceCard;
    canvas.drawRect(Offset.zero & size, bgPaint);

    // Grid lines
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1;

    // Beat lines
    final maxBeats = totalBeats > 0 ? totalBeats + 1 : 8.0;
    for (double b = 0; b <= maxBeats; b += 1) {
      final x = (b / maxBeats) * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // Horizontal note lanes (unique notes in range)
    final presentNotes = notes.map((n) => n.note).toSet().toList();
    if (presentNotes.isEmpty) return;

    // Determine vertical layout based on unique notes
    final laneHeight = size.height / (presentNotes.length + 1).clamp(4, 12).toDouble();

    // Sort notes by pitch
    final sortedNotes = [...presentNotes]..sort((a, b) =>
        _allNotes.indexOf(a).compareTo(_allNotes.indexOf(b)));

    // Draw note blocks
    for (final noteEvent in notes) {
      final laneIndex = sortedNotes.indexOf(noteEvent.note);
      if (laneIndex < 0) continue;

      final x = (noteEvent.startBeat / maxBeats) * size.width;
      final w = ((noteEvent.duration / maxBeats) * size.width).clamp(6.0, double.infinity);
      final y = size.height - (laneIndex + 1) * laneHeight;

      final noteColor = MelodiaTheme.noteColors[
        _allNotes.indexOf(noteEvent.note) % MelodiaTheme.noteColors.length
      ];

      final notePaint = Paint()
        ..color = noteColor.withValues(alpha: 0.9)
        ..style = PaintingStyle.fill;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 1, y + 2, w - 2, laneHeight - 4),
        const Radius.circular(4),
      );
      canvas.drawRRect(rect, notePaint);

      // Glow
      final glowPaint = Paint()
        ..color = noteColor.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawRRect(rect, glowPaint);
    }

    // Playhead
    if (currentBeat > 0 && totalBeats > 0) {
      final headX = (currentBeat / maxBeats) * size.width;
      final headPaint = Paint()
        ..color = MelodiaTheme.accent
        ..strokeWidth = 2;
      canvas.drawLine(Offset(headX, 0), Offset(headX, size.height), headPaint);
    }
  }

  @override
  bool shouldRepaint(_MelodyRollPainter old) =>
      old.currentBeat != currentBeat || old.notes.length != notes.length;
}
