import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/transport.dart';
import '../music/note.dart';
import '../providers.dart';
import '../theme/app_theme.dart';

/// A read-only picture of a melody: time runs left to right, pitch bottom to
/// top, one coloured block per note.
///
/// Pass [playId] (the id given to `Transport.play`) to show a moving playhead
/// while that item is playing.
class MelodyRoll extends ConsumerStatefulWidget {
  const MelodyRoll({
    super.key,
    required this.notes,
    this.playId,
    this.height = 120,
    this.beatsPerBar = 4,
    this.emptyLabel = 'No notes yet',
    this.borderRadius = 12,
    this.liveNotes,
  });

  final List<Note> notes;
  final String? playId;
  final double height;
  final double beatsPerBar;
  final String emptyLabel;
  final double borderRadius;

  /// Extra notes drawn on top and repainted as they change: the take being
  /// recorded.
  final ValueListenable<List<Note>>? liveNotes;

  @override
  ConsumerState<MelodyRoll> createState() => _MelodyRollState();
}

class _MelodyRollState extends ConsumerState<MelodyRoll> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double?> _playhead = ValueNotifier(null);
  late Transport _transport;

  @override
  void initState() {
    super.initState();
    _transport = ref.read(transportProvider);
    _ticker = createTicker((_) {
      final id = widget.playId;
      _playhead.value = id != null && _transport.isPlayingId(id) ? _transport.positionBeats : null;
    });
    _transport.addListener(_syncTicker);
    _syncTicker();
  }

  void _syncTicker() {
    final id = widget.playId;
    final playing = id != null && _transport.isPlayingId(id);
    if (playing && !_ticker.isActive) {
      _ticker.start();
    } else if (!playing && _ticker.isActive) {
      _ticker.stop();
      _playhead.value = null;
    }
  }

  @override
  void didUpdateWidget(MelodyRoll old) {
    super.didUpdateWidget(old);
    if (old.playId != widget.playId) _syncTicker();
  }

  @override
  void dispose() {
    _transport.removeListener(_syncTicker);
    _ticker.dispose();
    _playhead.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final empty = widget.notes.isEmpty && widget.liveNotes == null;
    return Semantics(
      label: empty
          ? widget.emptyLabel
          : 'Melody, ${widget.notes.length} '
                '${widget.notes.length == 1 ? 'note' : 'notes'}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: Container(
          height: widget.height,
          color: c.inset,
          child: empty
              ? Center(child: Text(widget.emptyLabel, style: context.text.bodySmall))
              : CustomPaint(
                  size: Size.infinite,
                  painter: _RollPainter(
                    notes: widget.notes,
                    live: widget.liveNotes,
                    playhead: _playhead,
                    beatsPerBar: widget.beatsPerBar,
                    colors: c,
                  ),
                ),
        ),
      ),
    );
  }
}

class _RollPainter extends CustomPainter {
  _RollPainter({
    required this.notes,
    required this.live,
    required this.playhead,
    required this.beatsPerBar,
    required this.colors,
  }) : super(repaint: Listenable.merge([playhead, live]));

  final List<Note> notes;
  final ValueListenable<List<Note>>? live;
  final ValueListenable<double?> playhead;
  final double beatsPerBar;
  final MelodiaColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final extra = live?.value ?? const <Note>[];
    final all = extra.isEmpty ? notes : [...notes, ...extra];
    final head = playhead.value;

    // Always show at least two bars, and keep whole bars so the grid is calm.
    var length = notesLength(all);
    if (head != null && head > length) length = head;
    final bars = (length / beatsPerBar).ceil().clamp(2, 100000);
    final beats = bars * beatsPerBar;
    final dx = size.width / beats;

    final grid = Paint()..strokeWidth = 1;
    for (var b = 0; b <= beats; b++) {
      final bar = b % beatsPerBar == 0;
      if (!bar && dx < 6) continue;
      grid.color = colors.text.withValues(alpha: bar ? 0.14 : 0.05);
      canvas.drawLine(Offset(b * dx, 0), Offset(b * dx, size.height), grid);
    }
    if (all.isEmpty) return;

    var low = all.first.pitch, high = all.first.pitch;
    for (final n in all) {
      if (n.pitch < low) low = n.pitch;
      if (n.pitch > high) high = n.pitch;
    }
    // At least an octave tall, so a one-note melody isn't a full-height bar.
    while (high - low < 11) {
      if (low > 0) low--;
      if (high - low < 11) high++;
    }
    final rows = high - low + 1;
    final pad = size.height < 60 ? 4.0 : 6.0;
    final rowHeight = (size.height - pad * 2) / rows;
    final noteHeight = rowHeight.clamp(3.0, 14.0);

    void drawNote(Note n, {required bool recording}) {
      final sounding = head != null && head >= n.start && head < n.end;
      final x = n.start * dx;
      final w = (n.duration * dx - 1).clamp(2.5, double.infinity);
      final y = pad + (high - n.pitch) * rowHeight + (rowHeight - noteHeight) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, noteHeight),
        Radius.circular(noteHeight / 3),
      );
      final base = recording ? colors.accent : colors.note(n.pitch);
      canvas.drawRRect(
        rect,
        // The sounding note turns to the page's ink: white on a dark page.
        Paint()
          ..color = sounding
              ? (colors.isDark ? Colors.white : colors.text)
              : base.withValues(alpha: 0.95),
      );
      if (sounding) {
        canvas.drawRRect(
          rect.inflate(2),
          Paint()
            ..color = base.withValues(alpha: 0.6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    for (final n in notes) {
      drawNote(n, recording: false);
    }
    for (final n in extra) {
      drawNote(n, recording: true);
    }

    if (head != null && head >= 0) {
      final x = head * dx;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = colors.accent
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_RollPainter old) =>
      !identical(old.notes, notes) || old.colors != colors || old.beatsPerBar != beatsPerBar;
}
