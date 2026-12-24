import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/composition.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/music/quantize.dart';
import '../../core/music/theory.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/playback_tracker.dart';
import '../composer/composer_controller.dart';
import 'roll_edits.dart';

enum _Tool { draw, select }

enum _Drag { none, pan, move, resize, marquee, zoom }

/// The piano-roll editor. Time runs left to right and pitch bottom to top.
///
///  * Tap an empty cell to add a note; tap a note to select it.
///  * Drag a note to move it; drag its right edge to change its length.
///  * Drag empty space to scroll; pinch to zoom.
///  * In Select mode, drag a box around notes.
///  * The toolbar copies, pastes, duplicates, deletes, transposes and
///    quantizes the selection (or everything, when nothing is selected).
class PianoRollScreen extends ConsumerStatefulWidget {
  const PianoRollScreen({super.key, required this.compositionId});

  final String compositionId;

  @override
  ConsumerState<PianoRollScreen> createState() => _PianoRollScreenState();
}

class _PianoRollScreenState extends ConsumerState<PianoRollScreen>
    with SingleTickerProviderStateMixin {
  static const double _gutter = 48;
  static const double _ruler = 30;

  late final PlaybackTracker _tracker;
  final _view = _ViewNotifier();

  double _pxPerBeat = 64;
  double _rowHeight = 22;
  double _scrollX = 0;
  double _scrollY = -1; // set on first layout
  Size _size = Size.zero;

  _Tool _tool = _Tool.draw;
  QuantizeGrid _grid = QuantizeGrid.sixteenth;
  Set<Note> _selection = {};
  double _cursor = 0;
  double _newLength = 0.5;

  // Drag in progress.
  _Drag _drag = _Drag.none;
  Offset _dragStart = Offset.zero;
  Note? _anchor;
  double _dBeat = 0;
  int _dPitch = 0;
  Rect? _marquee;
  double _zoomBaseX = 64, _zoomBaseY = 22;
  double _zoomFocalBeat = 0, _zoomFocalRow = 0;

  String get _id => widget.compositionId;

  ComposerController get _controller => ref.read(composerProvider(_id).notifier);

  List<Note> get _notes => ref.read(composerProvider(_id)).composition?.notes ?? const [];

  @override
  void initState() {
    super.initState();
    _tracker = PlaybackTracker(
      transport: ref.read(transportProvider),
      vsync: this,
      playId: 'composer:$_id',
    )..position.addListener(_followPlayhead);
  }

  @override
  void dispose() {
    _tracker.dispose();
    _view.dispose();
    super.dispose();
  }

  // ---- geometry ---------------------------------------------------------

  double get _snap => _grid.beats;

  double _lengthBeats(Composition c) {
    final bar = c.barBeats;
    final bars = math.max(16, (notesLength(c.notes) / bar).ceil() + 4);
    return bars * bar;
  }

  double _beatAt(double x) => (x - _gutter + _scrollX) / _pxPerBeat;

  double _rowAt(double y) => (y - _ruler + _scrollY) / _rowHeight;

  int _pitchAt(double y) => (kHighestPitch - _rowAt(y).floor()).clamp(kLowestPitch, kHighestPitch);

  Rect _rect(Note n, {double dBeat = 0, int dPitch = 0, double dLength = 0}) {
    final x = _gutter + (n.start + dBeat) * _pxPerBeat - _scrollX;
    final y = _ruler + (kHighestPitch - (n.pitch + dPitch)) * _rowHeight - _scrollY;
    final w = math.max(3.0, (n.duration + dLength) * _pxPerBeat);
    return Rect.fromLTWH(x, y, w, _rowHeight);
  }

  void _clampScroll(Composition c) {
    final maxX = math.max(0.0, _lengthBeats(c) * _pxPerBeat - (_size.width - _gutter));
    final rows = kHighestPitch - kLowestPitch + 1;
    final maxY = math.max(0.0, rows * _rowHeight - (_size.height - _ruler));
    _scrollX = _scrollX.clamp(0.0, maxX);
    _scrollY = _scrollY.clamp(0.0, maxY);
  }

  void _layout(Size size, Composition c) {
    _size = size;
    if (_scrollY < 0) {
      // First layout: centre vertically on the notes, or on middle C.
      var centre = 60.0;
      if (c.notes.isNotEmpty) {
        final pitches = c.notes.map((n) => n.pitch).toList()..sort();
        centre = pitches[pitches.length ~/ 2].toDouble();
      }
      _scrollY = (kHighestPitch - centre) * _rowHeight - (size.height - _ruler) / 2;
    }
    _clampScroll(c);
  }

  Note? _noteAt(Offset p) {
    final notes = _notes;
    for (var i = notes.length - 1; i >= 0; i--) {
      final r = _rect(notes[i]);
      // Short notes are still easy to hit.
      final hit = Rect.fromLTRB(
        r.left - 4,
        r.top - 2,
        math.max(r.right, r.left + 22) + 4,
        r.bottom + 2,
      );
      if (hit.contains(p)) return notes[i];
    }
    return null;
  }

  bool _onRightEdge(Note n, Offset p) {
    final r = _rect(n);
    final zone = (r.width * 0.35).clamp(10.0, 22.0);
    return r.width >= 26 && p.dx >= r.right - zone;
  }

  void _followPlayhead() {
    final beat = _tracker.position.value;
    final c = ref.read(composerProvider(_id)).composition;
    if (beat == null || c == null || _size.isEmpty) return;
    final x = _gutter + beat * _pxPerBeat - _scrollX;
    if (x > _size.width * 0.85 || x < _gutter) {
      _scrollX = beat * _pxPerBeat - (_size.width - _gutter) * 0.2;
      _clampScroll(c);
      setState(() {});
    }
  }

  // ---- audition ---------------------------------------------------------

  void _audition(int pitch) {
    final engine = ref.read(audioEngineProvider);
    final voice = engine.noteOn(pitch, velocity: 92);
    Timer(const Duration(milliseconds: 280), () => engine.noteOff(voice));
  }

  // ---- gestures ---------------------------------------------------------

  void _onTapUp(TapUpDetails d, Composition c) {
    final p = d.localPosition;
    if (p.dy < _ruler) {
      // The ruler sets the cursor: where paste lands and playback starts.
      setState(() => _cursor = math.max(0, quantizeValue(_beatAt(p.dx), _snap)));
      return;
    }
    if (p.dx < _gutter) {
      _audition(_pitchAt(p.dy));
      return;
    }
    final hit = _noteAt(p);
    if (hit != null) {
      setState(() {
        if (_tool == _Tool.select) {
          _selection = {..._selection};
          if (!_selection.remove(hit)) _selection.add(hit);
        } else {
          _selection = _selection.length == 1 && _selection.contains(hit) ? {} : {hit};
        }
        _newLength = hit.duration;
      });
      _audition(hit.pitch);
      return;
    }
    if (_tool == _Tool.select) {
      if (_selection.isNotEmpty) setState(() => _selection = {});
      return;
    }
    final beat = _beatAt(p.dx);
    if (beat < 0) return;
    final step = _snap > 0 ? _snap : 0.25;
    final note = Note(
      pitch: _pitchAt(p.dy),
      start: (beat / step).floor() * step,
      duration: _snap > 0 ? math.max(_snap, _newLength) : _newLength,
      velocity: 96,
    );
    _controller.setNotes([...c.notes, note]);
    setState(() => _selection = {note});
    _audition(note.pitch);
  }

  /// Screen-reader activation of a note: select or deselect it.
  void _toggleSelected(Note note) {
    setState(() {
      _selection = {..._selection};
      if (!_selection.remove(note)) _selection.add(note);
    });
    _audition(note.pitch);
  }

  void _onScaleStart(ScaleStartDetails d, Composition c) {
    final p = d.localFocalPoint;
    _dragStart = p;
    _dBeat = 0;
    _dPitch = 0;
    _marquee = null;
    if (d.pointerCount >= 2) {
      _drag = _Drag.zoom;
      _zoomBaseX = _pxPerBeat;
      _zoomBaseY = _rowHeight;
      _zoomFocalBeat = _beatAt(p.dx);
      _zoomFocalRow = _rowAt(p.dy);
      return;
    }
    final hit = p.dy >= _ruler && p.dx >= _gutter ? _noteAt(p) : null;
    if (hit != null) {
      _anchor = hit;
      if (!_selection.contains(hit)) setState(() => _selection = {hit});
      _drag = _onRightEdge(hit, p) ? _Drag.resize : _Drag.move;
    } else if (_tool == _Tool.select && p.dy >= _ruler && p.dx >= _gutter) {
      _drag = _Drag.marquee;
    } else {
      _drag = _Drag.pan;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d, Composition c) {
    final p = d.localFocalPoint;
    switch (_drag) {
      case _Drag.none:
        return;
      case _Drag.zoom:
        _pxPerBeat = (_zoomBaseX * d.scale).clamp(14.0, 260.0);
        _rowHeight = (_zoomBaseY * math.sqrt(d.scale)).clamp(12.0, 44.0);
        // Keep what was under the fingers under the fingers.
        _scrollX = _zoomFocalBeat * _pxPerBeat - (p.dx - _gutter);
        _scrollY = _zoomFocalRow * _rowHeight - (p.dy - _ruler);
        _clampScroll(c);
      case _Drag.pan:
        _scrollX -= d.focalPointDelta.dx;
        _scrollY -= d.focalPointDelta.dy;
        _clampScroll(c);
      case _Drag.move:
        final anchor = _anchor!;
        final raw = (p.dx - _dragStart.dx) / _pxPerBeat;
        var dBeat = quantizeValue(anchor.start + raw, _snap) - anchor.start;
        var dPitch = -((p.dy - _dragStart.dy) / _rowHeight).round();
        // The whole selection stays inside the grid.
        var minStart = double.infinity;
        var low = kHighestPitch, high = kLowestPitch;
        for (final n in _selection) {
          minStart = math.min(minStart, n.start);
          low = math.min(low, n.pitch);
          high = math.max(high, n.pitch);
        }
        if (minStart + dBeat < 0) dBeat = -minStart;
        dPitch = dPitch.clamp(kLowestPitch - low, kHighestPitch - high);
        if (dPitch != _dPitch) _audition(anchor.pitch + dPitch);
        _dBeat = dBeat;
        _dPitch = dPitch;
      case _Drag.resize:
        final anchor = _anchor!;
        final raw = (p.dx - _dragStart.dx) / _pxPerBeat;
        final minLength = _snap > 0 ? _snap : 0.0625;
        final end = math.max(anchor.start + minLength, quantizeValue(anchor.end + raw, _snap));
        _dBeat = end - anchor.end;
      case _Drag.marquee:
        _marquee = Rect.fromPoints(_dragStart, p);
        final box = _marquee!;
        _selection = {
          for (final n in c.notes)
            if (_rect(n).overlaps(box)) n,
        };
    }
    _view.changed();
  }

  void _onScaleEnd(Composition c) {
    final drag = _drag;
    _drag = _Drag.none;
    final dBeat = _dBeat, dPitch = _dPitch;
    _dBeat = 0;
    _dPitch = 0;
    _marquee = null;
    switch (drag) {
      case _Drag.move when dBeat != 0 || dPitch != 0:
        final edit = moveNotes(c.notes, _selection, dBeat: dBeat, dPitch: dPitch);
        _controller.setNotes(edit.notes);
        setState(() => _selection = edit.changed);
      case _Drag.resize when dBeat != 0:
        final minLength = _snap > 0 ? _snap : 0.0625;
        final edit = resizeNotes(c.notes, _selection, dBeat, minLength: minLength);
        _controller.setNotes(edit.notes);
        setState(() {
          _selection = edit.changed;
          _newLength = edit.changed.first.duration;
        });
      case _Drag.marquee:
        setState(() {});
      default:
        // A rebuild, not just a repaint: after scrolling or zooming, screen
        // readers need the notes' new positions.
        setState(() {});
    }
  }

  // ---- toolbar actions --------------------------------------------------

  /// What an action applies to: the selection, or every note if none.
  Set<Note> _targets(Composition c) => _selection.isEmpty ? c.notes.toSet() : _selection;

  void _applyEdit(RollEdit edit) {
    _controller.setNotes(edit.notes);
    setState(() => _selection = _selection.isEmpty ? {} : edit.changed);
  }

  void _transpose(Composition c, int semitones) {
    if (c.notes.isEmpty) return;
    final edit = transposeSelection(c.notes, _targets(c), semitones);
    _applyEdit(edit);
    if (edit.changed.isNotEmpty) {
      _audition(sortedNotes(edit.changed).first.pitch);
    }
  }

  void _quantize(Composition c) {
    if (c.notes.isEmpty) return;
    if (_snap <= 0) {
      showSnack(context, 'Choose a grid size first');
      return;
    }
    _applyEdit(quantizeSelection(c.notes, _targets(c), _snap));
    showSnack(
      context,
      _selection.isEmpty
          ? 'Quantized all notes to ${_grid.label}'
          : 'Quantized the selection to ${_grid.label}',
    );
  }

  void _copy() {
    if (_selection.isEmpty) return;
    ref.read(noteClipboardProvider.notifier).copy(_selection);
    final n = _selection.length;
    showSnack(context, 'Copied $n ${n == 1 ? 'note' : 'notes'}');
  }

  void _paste(Composition c) {
    final clip = ref.read(noteClipboardProvider);
    if (clip.isEmpty) return;
    final edit = pasteNotes(c.notes, clip, at: _cursor);
    _controller.setNotes(edit.notes);
    setState(() {
      _selection = edit.changed;
      _cursor = notesLength(edit.changed);
    });
  }

  void _duplicate(Composition c) {
    if (_selection.isEmpty) return;
    final edit = duplicateNotes(c.notes, _selection, grid: _snap);
    _controller.setNotes(edit.notes);
    setState(() => _selection = edit.changed);
  }

  void _delete(Composition c) {
    if (_selection.isEmpty) return;
    _controller.setNotes([
      for (final n in c.notes)
        if (!_selection.contains(n)) n,
    ]);
    setState(() => _selection = {});
  }

  void _zoom(Composition c, double factor) {
    final centreBeat = _beatAt(_gutter + (_size.width - _gutter) / 2);
    _pxPerBeat = (_pxPerBeat * factor).clamp(14.0, 260.0);
    _scrollX = centreBeat * _pxPerBeat - (_size.width - _gutter) / 2;
    _clampScroll(c);
    setState(() {});
  }

  // ---- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(composerProvider(_id));
    final c = state.composition;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit notes')),
        body: state.missing
            ? const EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Composition not found',
                message: 'It may have been deleted.',
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    // Undo and redo can remove notes that were selected.
    final present = c.notes.toSet();
    if (_selection.any((n) => !present.contains(n))) {
      _selection = _selection.intersection(present);
    }
    final playing = state.mode == ComposerMode.playing;
    final colors = context.colors;
    final compact = MediaQuery.sizeOf(context).height < 500;
    final clipboard = ref.watch(noteClipboardProvider);
    final scale = c.keyRoot == null ? null : ScaleType.byId(c.scale).pitchClasses(c.keyRoot!);

    return Scaffold(
      appBar: AppBar(
        // Sideways there is little height, so the bar is one line and says
        // how many notes are selected instead of a separate line below.
        toolbarHeight: compact ? 48 : null,
        title: compact
            ? Text(
                _selection.isEmpty
                    ? 'Edit notes'
                    : '${_selection.length} selected of ${c.notes.length}',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Edit notes'),
                  Text(
                    c.title,
                    style: context.text.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: state.canUndo ? _controller.undo : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: state.canRedo ? _controller.redo : null,
            icon: const Icon(Icons.redo_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton.filled(
              tooltip: playing ? 'Stop' : 'Play from the cursor',
              onPressed: c.notes.isEmpty
                  ? null
                  : () => playing ? _controller.stop() : _controller.play(fromBeat: _cursor),
              icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _toolbar(c, clipboard.isNotEmpty),
            if (!compact)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _selection.isEmpty
                        ? (_tool == _Tool.draw
                              ? 'Tap to add a note. Drag a note to move it, or its right edge to resize.'
                              : 'Drag a box around notes, or tap notes to select them.')
                        : '${_selection.length} selected of ${c.notes.length}',
                    style: context.text.bodySmall,
                    maxLines: 2,
                  ),
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  _layout(box.biggest, c);
                  return GestureDetector(
                    key: const Key('piano-roll-canvas'),
                    behavior: HitTestBehavior.opaque,
                    // Touch gestures have no meaning to a screen reader; it
                    // gets each note as its own item (see the painter) and
                    // the toolbar for editing.
                    excludeFromSemantics: true,
                    onTapUp: (d) => _onTapUp(d, c),
                    onScaleStart: (d) => _onScaleStart(d, c),
                    onScaleUpdate: (d) => _onScaleUpdate(d, c),
                    onScaleEnd: (_) => _onScaleEnd(c),
                    child: ClipRect(
                      child: CustomPaint(
                        size: box.biggest,
                        painter: _RollPainter(
                          state: this,
                          composition: c,
                          colors: colors,
                          scale: scale,
                          selection: _selection,
                          repaint: Listenable.merge([_view, _tracker.position]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(Composition c, bool canPaste) {
    final hasSelection = _selection.isNotEmpty;
    final hasNotes = c.notes.isNotEmpty;
    Widget gap() => const SizedBox(width: 4);
    Widget divider() => Container(
      width: 1,
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: context.colors.outline,
    );
    return SizedBox(
      // Tall enough for an icon and its caption at any text size.
      height: 58 + MediaQuery.textScalerOf(context).scale(18),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Center(
              child: SegmentedButton<_Tool>(
                segments: const [
                  ButtonSegment(
                    value: _Tool.draw,
                    label: Text('Draw'),
                    icon: Icon(Icons.edit_rounded, size: 18),
                  ),
                  ButtonSegment(
                    value: _Tool.select,
                    label: Text('Select'),
                    icon: Icon(Icons.highlight_alt_rounded, size: 18),
                  ),
                ],
                selected: {_tool},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _tool = s.first),
              ),
            ),
            gap(),
            Center(
              child: PopupMenuButton<QuantizeGrid>(
                tooltip: 'Grid size',
                initialValue: _grid,
                onSelected: (g) => setState(() => _grid = g),
                itemBuilder: (context) => [
                  for (final g in QuantizeGrid.values)
                    PopupMenuItem(
                      value: g,
                      child: Text(g == QuantizeGrid.off ? 'No snapping' : g.label),
                    ),
                ],
                child: Chip(
                  avatar: const Icon(Icons.grid_4x4_rounded, size: 18),
                  label: Text(_grid == QuantizeGrid.off ? 'Grid off' : 'Grid ${_grid.label}'),
                ),
              ),
            ),
            divider(),
            LabeledIconButton(
              icon: Icons.select_all_rounded,
              label: 'All',
              onPressed: hasNotes ? () => setState(() => _selection = c.notes.toSet()) : null,
            ),
            LabeledIconButton(
              icon: Icons.copy_rounded,
              label: 'Copy',
              onPressed: hasSelection ? _copy : null,
            ),
            LabeledIconButton(
              icon: Icons.paste_rounded,
              label: 'Paste',
              onPressed: canPaste ? () => _paste(c) : null,
            ),
            LabeledIconButton(
              icon: Icons.control_point_duplicate_rounded,
              label: 'Duplicate',
              onPressed: hasSelection ? () => _duplicate(c) : null,
            ),
            LabeledIconButton(
              icon: Icons.delete_outline_rounded,
              label: 'Delete',
              onPressed: hasSelection ? () => _delete(c) : null,
            ),
            divider(),
            LabeledIconButton(
              icon: Icons.keyboard_double_arrow_down_rounded,
              label: 'Down 12',
              onPressed: hasNotes ? () => _transpose(c, -12) : null,
            ),
            LabeledIconButton(
              icon: Icons.keyboard_arrow_down_rounded,
              label: 'Down 1',
              onPressed: hasNotes ? () => _transpose(c, -1) : null,
            ),
            LabeledIconButton(
              icon: Icons.keyboard_arrow_up_rounded,
              label: 'Up 1',
              onPressed: hasNotes ? () => _transpose(c, 1) : null,
            ),
            LabeledIconButton(
              icon: Icons.keyboard_double_arrow_up_rounded,
              label: 'Up 12',
              onPressed: hasNotes ? () => _transpose(c, 12) : null,
            ),
            divider(),
            LabeledIconButton(
              icon: Icons.align_horizontal_left_rounded,
              label: 'Quantize',
              onPressed: hasNotes ? () => _quantize(c) : null,
            ),
            LabeledIconButton(
              icon: Icons.zoom_out_rounded,
              label: 'Zoom out',
              onPressed: () => _zoom(c, 1 / 1.4),
            ),
            LabeledIconButton(
              icon: Icons.zoom_in_rounded,
              label: 'Zoom in',
              onPressed: () => _zoom(c, 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewNotifier extends ChangeNotifier {
  void changed() => notifyListeners();
}

class _RollPainter extends CustomPainter {
  _RollPainter({
    required this.state,
    required this.composition,
    required this.colors,
    required this.scale,
    required this.selection,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _PianoRollScreenState state;
  final Composition composition;
  final MelodiaColors colors;
  final Set<int>? scale;
  final Set<Note> selection;

  static const _gutter = _PianoRollScreenState._gutter;
  static const _ruler = _PianoRollScreenState._ruler;

  @override
  void paint(Canvas canvas, Size size) {
    final s = state;
    final bar = composition.barBeats;
    final rowH = s._rowHeight;
    final bg = colors.inset;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    // Rows: black-key rows shaded, scale rows tinted, a line under every C.
    final rowPaint = Paint();
    final firstRow = (s._scrollY / rowH).floor();
    final lastRow = ((s._scrollY + size.height - _ruler) / rowH).ceil();
    for (var row = math.max(0, firstRow); row <= lastRow; row++) {
      final pitch = kHighestPitch - row;
      if (pitch < kLowestPitch) break;
      final y = _ruler + row * rowH - s._scrollY;
      if (isBlackKey(pitch)) {
        rowPaint.color = colors.text.withValues(alpha: colors.isDark ? 0.05 : 0.06);
        canvas.drawRect(Rect.fromLTWH(_gutter, y, size.width, rowH), rowPaint);
      }
      if (scale != null && scale!.contains(pitch % 12)) {
        rowPaint.color = colors.primary.withValues(alpha: 0.10);
        canvas.drawRect(Rect.fromLTWH(_gutter, y, size.width, rowH), rowPaint);
      }
      if (pitch % 12 == 0) {
        rowPaint.color = colors.text.withValues(alpha: 0.16);
        canvas.drawRect(Rect.fromLTWH(_gutter, y + rowH - 1, size.width, 1), rowPaint);
      }
    }

    // Vertical grid: bars, beats, and grid steps when zoomed in enough.
    final grid = Paint()..strokeWidth = 1;
    final step = s._snap > 0 && s._snap * s._pxPerBeat >= 10 ? s._snap : 1.0;
    final firstBeat = (s._scrollX / s._pxPerBeat / step).floor() * step;
    final lastBeat = (s._scrollX + size.width - _gutter) / s._pxPerBeat;
    for (var b = firstBeat; b <= lastBeat; b += step) {
      final x = _gutter + b * s._pxPerBeat - s._scrollX;
      if (x < _gutter) continue;
      final onBar = (b / bar - (b / bar).round()).abs() < 1e-6;
      final onBeat = (b - b.round()).abs() < 1e-6;
      grid.color = colors.text.withValues(alpha: onBar ? 0.28 : (onBeat ? 0.12 : 0.05));
      canvas.drawLine(Offset(x, _ruler), Offset(x, size.height), grid);
    }

    // Notes.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(_gutter, _ruler, size.width, size.height));
    final moving = s._drag == _Drag.move, resizing = s._drag == _Drag.resize;
    for (final n in composition.notes) {
      final selected = selection.contains(n);
      final r = selected && moving
          ? s._rect(n, dBeat: s._dBeat, dPitch: s._dPitch)
          : selected && resizing
          ? s._rect(n, dLength: math.max(-n.duration + 0.0625, s._dBeat))
          : s._rect(n);
      if (r.right < _gutter || r.left > size.width || r.bottom < _ruler || r.top > size.height) {
        continue;
      }
      final body = RRect.fromRectAndRadius(r.deflate(1), const Radius.circular(4));
      final base = MelodiaColors.noteColor(n.pitch + (selected && moving ? s._dPitch : 0));
      canvas.drawRRect(body, Paint()..color = base);
      // The right edge is the resize handle.
      if (r.width >= 26) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(r.right - 6, r.top + 4, 2.5, r.height - 8),
            const Radius.circular(2),
          ),
          Paint()..color = Colors.black.withValues(alpha: 0.35),
        );
      }
      if (selected) {
        canvas.drawRRect(
          body,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = colors.isDark ? Colors.white : colors.text,
        );
        // A notch as well as the outline, so selection isn't colour alone.
        canvas.drawCircle(
          Offset(r.left + 7, r.center.dy),
          2.5,
          Paint()..color = colors.isDark ? Colors.white : colors.text,
        );
      }
    }
    final marquee = s._marquee;
    if (marquee != null) {
      canvas.drawRect(marquee, Paint()..color = colors.primary.withValues(alpha: 0.18));
      canvas.drawRect(
        marquee,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = colors.primaryText,
      );
    }
    canvas.restore();

    // Cursor and playhead.
    void vline(double beat, Color color, double width) {
      final x = _gutter + beat * s._pxPerBeat - s._scrollX;
      if (x < _gutter || x > size.width) return;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = color
          ..strokeWidth = width,
      );
    }

    vline(s._cursor, colors.primaryText, 1.5);
    final head = s._tracker.position.value;
    if (head != null && head >= 0) vline(head, colors.accent, 2);

    // Ruler with bar numbers.
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, _ruler), Paint()..color = colors.card);
    final firstBar = (s._scrollX / s._pxPerBeat / bar).floor();
    final barsVisible = ((size.width - _gutter) / s._pxPerBeat / bar).ceil() + 1;
    final every = (40 / (bar * s._pxPerBeat)).ceil().clamp(1, 64);
    for (var i = firstBar; i <= firstBar + barsVisible; i++) {
      if (i < 0 || i % every != 0) continue;
      final x = _gutter + i * bar * s._pxPerBeat - s._scrollX;
      if (x < _gutter - 1) continue;
      _text(canvas, '${i + 1}', Offset(x + 4, 8), colors.textSecondary, 11.5, FontWeight.w600);
      canvas.drawLine(Offset(x, _ruler - 8), Offset(x, _ruler), Paint()..color = colors.textMuted);
    }
    // Cursor marker in the ruler.
    final cx = _gutter + s._cursor * s._pxPerBeat - s._scrollX;
    if (cx >= _gutter) {
      final path = Path()
        ..moveTo(cx - 6, _ruler - 10)
        ..lineTo(cx + 6, _ruler - 10)
        ..lineTo(cx, _ruler)
        ..close();
      canvas.drawPath(path, Paint()..color = colors.primaryText);
    }

    // Key gutter.
    canvas.drawRect(
      Rect.fromLTWH(0, _ruler, _gutter, size.height - _ruler),
      Paint()..color = colors.card,
    );
    for (var row = math.max(0, firstRow); row <= lastRow; row++) {
      final pitch = kHighestPitch - row;
      if (pitch < kLowestPitch) break;
      final y = _ruler + row * rowH - s._scrollY;
      if (y + rowH < _ruler) continue;
      final black = isBlackKey(pitch);
      canvas.drawRect(
        Rect.fromLTWH(0, y + 0.5, black ? _gutter * 0.62 : _gutter - 1, rowH - 1),
        Paint()..color = black ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F5),
      );
      if (pitch % 12 == 0 || rowH >= 20 && !black) {
        _text(
          canvas,
          pitch % 12 == 0 ? pitchName(pitch) : kNoteNames[pitch % 12],
          Offset(_gutter - 22, y + (rowH - 12) / 2),
          const Color(0xFF3A3F4B),
          10,
          pitch % 12 == 0 ? FontWeight.w700 : FontWeight.w500,
        );
      }
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, _gutter, _ruler), Paint()..color = colors.card);
  }

  void _text(Canvas canvas, String text, Offset at, Color color, double size, FontWeight weight) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final s = state;
    final bar = composition.barBeats;
    final nodes = <CustomPainterSemantics>[];
    for (final n in composition.notes) {
      final r = s._rect(n);
      if (r.right < _gutter || r.left > size.width || r.bottom < _ruler || r.top > size.height) {
        continue;
      }
      final barNumber = (n.start / bar).floor() + 1;
      final beat = n.start % bar + 1;
      nodes.add(
        CustomPainterSemantics(
          // Notes are thin; give screen readers a full-size target.
          rect: Rect.fromCenter(
            center: r.center,
            width: math.max(48, r.width),
            height: math.max(48, r.height),
          ),
          properties: SemanticsProperties(
            label:
                '${pitchSpoken(n.pitch)}, bar $barNumber, beat ${_trim(beat)}, '
                '${_trim(n.duration)} ${n.duration == 1 ? 'beat' : 'beats'} long',
            selected: selection.contains(n),
            button: true,
            textDirection: TextDirection.ltr,
            onTap: () => s._toggleSelected(n),
          ),
        ),
      );
    }
    return nodes;
  };

  static String _trim(double v) {
    final text = v.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  bool shouldRepaint(_RollPainter old) => true;

  @override
  bool shouldRebuildSemantics(_RollPainter old) => true;
}
