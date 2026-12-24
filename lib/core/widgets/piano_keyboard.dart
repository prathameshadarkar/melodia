import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../music/pitch.dart';
import '../theme/app_theme.dart';

/// Geometry of a piano keyboard laid out left to right: where each key is and
/// which key is under a point. Shared by the keyboard, the range bar and the
/// falling-notes view so they always line up.
@immutable
class KeyboardLayout {
  KeyboardLayout({
    required int lowPitch,
    required int highPitch,
    required this.whiteWidth,
    required this.height,
  }) : lowPitch = _whiteAtOrBelow(lowPitch),
       highPitch = _whiteAtOrAbove(highPitch) {
    for (var p = this.lowPitch; p <= this.highPitch; p++) {
      if (!isBlackKey(p)) _whites.add(p);
    }
  }

  static int _whiteAtOrBelow(int p) => isBlackKey(p) ? p - 1 : p;

  static int _whiteAtOrAbove(int p) => isBlackKey(p) ? p + 1 : p;

  /// First and last key; both are white keys.
  final int lowPitch, highPitch;
  final double whiteWidth;
  final double height;
  final List<int> _whites = [];

  int get whiteCount => _whites.length;

  double get width => whiteCount * whiteWidth;

  double get blackWidth => whiteWidth * 0.62;

  double get blackHeight => height * 0.62;

  List<int> get whitePitches => _whites;

  /// Number of white keys below [pitch] within this layout.
  int _whiteIndex(int pitch) {
    final octaves = (pitch ~/ 12) - (lowPitch ~/ 12);
    const before = [0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6];
    return octaves * 7 + before[pitch % 12] - before[lowPitch % 12];
  }

  /// Bounds of the key for [pitch]. Black keys sit across the boundary
  /// between two white keys.
  Rect keyRect(int pitch) {
    final i = _whiteIndex(pitch);
    if (isBlackKey(pitch)) {
      final x = i * whiteWidth - blackWidth / 2;
      return Rect.fromLTWH(x, 0, blackWidth, blackHeight);
    }
    return Rect.fromLTWH(i * whiteWidth, 0, whiteWidth, height);
  }

  /// The area a screen reader treats as the key. Black keys are drawn narrow,
  /// so theirs is widened to a comfortable touch target.
  Rect semanticRect(int pitch) {
    final r = keyRect(pitch);
    if (!isBlackKey(pitch) || r.width >= 48) return r;
    return Rect.fromCenter(center: r.center, width: 48, height: r.height);
  }

  /// Horizontal centre of [pitch]'s key.
  double keyCenter(int pitch) => keyRect(pitch).center.dx;

  /// The key under [point], or null outside the keyboard. Black keys take
  /// touches a little beyond their drawn edge, since they are narrow.
  int? pitchAt(Offset point) {
    if (point.dx < 0 || point.dx >= width || point.dy < 0 || point.dy > height) {
      return null;
    }
    if (point.dy <= blackHeight) {
      final boundary = (point.dx / whiteWidth).round();
      final reach = math.max(blackWidth / 2, math.min(22.0, whiteWidth * 0.42));
      if ((point.dx - boundary * whiteWidth).abs() <= reach &&
          boundary > 0 &&
          boundary < whiteCount) {
        final below = _whites[boundary - 1];
        if (_whites[boundary] - below == 2) return below + 1;
      }
    }
    final i = (point.dx / whiteWidth).floor().clamp(0, whiteCount - 1);
    return _whites[i];
  }

  @override
  bool operator ==(Object other) =>
      other is KeyboardLayout &&
      other.lowPitch == lowPitch &&
      other.highPitch == highPitch &&
      other.whiteWidth == whiteWidth &&
      other.height == height;

  @override
  int get hashCode => Object.hash(lowPitch, highPitch, whiteWidth, height);
}

/// A piano keyboard with real multi-touch: every finger plays its own key,
/// and sliding a finger glides from key to key.
///
/// The keys never scroll under a dragging finger. To reach other octaves,
/// pass a [scrollController] and move it with a [PianoRangeBar] (or leave
/// [keyWidth] null to fit the whole range to the available width).
class PianoKeyboard extends StatefulWidget {
  const PianoKeyboard({
    super.key,
    this.lowPitch = kLowestPitch,
    this.highPitch = kHighestPitch,
    this.keyWidth,
    this.scrollController,
    this.onNoteOn,
    this.onNoteOff,
    this.highlights,
    this.scaleRoot,
    this.scalePitchClasses,
    this.labelAllKeys = false,
    this.enabled = true,
  });

  final int lowPitch;
  final int highPitch;

  /// Width of a white key. Null stretches the keys to fill the width.
  final double? keyWidth;
  final ScrollController? scrollController;

  /// Called with the pitch and a velocity (touches lower on a key are louder).
  final void Function(int pitch, int velocity)? onNoteOn;
  final void Function(int pitch)? onNoteOff;

  /// Pitches lit from outside: notes sounding during playback, the next note
  /// to play in practice mode, a chord being shown.
  final ValueListenable<Set<int>>? highlights;

  /// When set, keys in the scale get a dot and the root a filled one.
  final int? scaleRoot;
  final Set<int>? scalePitchClasses;

  final bool labelAllKeys;
  final bool enabled;

  @override
  State<PianoKeyboard> createState() => _PianoKeyboardState();
}

class _PianoKeyboardState extends State<PianoKeyboard> {
  /// Pointer id → the key that finger is on.
  final Map<int, int> _pointers = {};
  final ValueNotifier<Set<int>> _pressed = ValueNotifier(const {});
  ScrollController? _ownController;

  ScrollController get _scroll =>
      widget.scrollController ?? (_ownController ??= ScrollController());

  @override
  void dispose() {
    _releaseAll();
    _pressed.dispose();
    _ownController?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PianoKeyboard old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && old.enabled) _releaseAll();
  }

  void _releaseAll() {
    for (final pitch in _pointers.values.toSet()) {
      widget.onNoteOff?.call(pitch);
    }
    _pointers.clear();
    if (_pressed.value.isNotEmpty) _pressed.value = const {};
  }

  void _sync() => _pressed.value = _pointers.values.toSet();

  Offset _toContent(Offset local) => local.translate(_scroll.hasClients ? _scroll.offset : 0, 0);

  int _velocity(KeyboardLayout layout, int pitch, double dy) {
    final keyHeight = isBlackKey(pitch) ? layout.blackHeight : layout.height;
    final t = (dy / keyHeight).clamp(0.0, 1.0);
    return (72 + 48 * t).round();
  }

  void _down(KeyboardLayout layout, PointerDownEvent e) {
    if (!widget.enabled) return;
    final at = _toContent(e.localPosition);
    final pitch = layout.pitchAt(at);
    if (pitch == null) return;
    final alreadyHeld = _pointers.containsValue(pitch);
    _pointers[e.pointer] = pitch;
    if (!alreadyHeld) widget.onNoteOn?.call(pitch, _velocity(layout, pitch, at.dy));
    _sync();
  }

  void _move(KeyboardLayout layout, PointerMoveEvent e) {
    final current = _pointers[e.pointer];
    if (current == null) return;
    final at = _toContent(e.localPosition);
    final pitch = layout.pitchAt(at);
    if (pitch == null || pitch == current) return;
    _pointers[e.pointer] = pitch;
    if (!_pointers.containsValue(current)) widget.onNoteOff?.call(current);
    final heldByOther = _pointers.entries.any((p) => p.key != e.pointer && p.value == pitch);
    if (!heldByOther) widget.onNoteOn?.call(pitch, _velocity(layout, pitch, at.dy));
    _sync();
  }

  void _up(PointerEvent e) {
    final pitch = _pointers.remove(e.pointer);
    if (pitch == null) return;
    if (!_pointers.containsValue(pitch)) widget.onNoteOff?.call(pitch);
    _sync();
  }

  /// Screen-reader activation: a short note.
  void _tapFromSemantics(int pitch) {
    if (!widget.enabled) return;
    widget.onNoteOn?.call(pitch, 96);
    _pressed.value = {..._pressed.value, pitch};
    Timer(const Duration(milliseconds: 450), () {
      widget.onNoteOff?.call(pitch);
      if (mounted) _pressed.value = {..._pressed.value}..remove(pitch);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final probe = KeyboardLayout(
          lowPitch: widget.lowPitch,
          highPitch: widget.highPitch,
          whiteWidth: 1,
          height: constraints.maxHeight,
        );
        final whiteWidth = widget.keyWidth ?? constraints.maxWidth / probe.whiteCount;
        final layout = KeyboardLayout(
          lowPitch: widget.lowPitch,
          highPitch: widget.highPitch,
          whiteWidth: whiteWidth,
          height: constraints.maxHeight,
        );
        final painter = _KeyboardPainter(
          layout: layout,
          colors: colors,
          pressed: _pressed,
          highlights: widget.highlights,
          scaleRoot: widget.scaleRoot,
          scalePitchClasses: widget.scalePitchClasses,
          labelAllKeys: widget.labelAllKeys,
          onSemanticTap: _tapFromSemantics,
        );
        final keys = RepaintBoundary(
          child: CustomPaint(size: Size(layout.width, layout.height), painter: painter),
        );
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(layout, e),
          onPointerMove: (e) => _move(layout, e),
          onPointerUp: _up,
          onPointerCancel: _up,
          child: widget.keyWidth == null
              ? keys
              : SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  // Moved only by the range bar, never by a finger on the keys.
                  physics: const NeverScrollableScrollPhysics(),
                  child: keys,
                ),
        );
      },
    );
  }
}

class _KeyboardPainter extends CustomPainter {
  _KeyboardPainter({
    required this.layout,
    required this.colors,
    required this.pressed,
    required this.highlights,
    required this.scaleRoot,
    required this.scalePitchClasses,
    required this.labelAllKeys,
    required this.onSemanticTap,
  }) : super(repaint: Listenable.merge([pressed, highlights]));

  final KeyboardLayout layout;
  final MelodiaColors colors;
  final ValueListenable<Set<int>> pressed;
  final ValueListenable<Set<int>>? highlights;
  final int? scaleRoot;
  final Set<int>? scalePitchClasses;
  final bool labelAllKeys;
  final void Function(int pitch) onSemanticTap;

  /// Height of the red felt strip where the keys meet the case.
  static const double _felt = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final down = pressed.value;
    final lit = highlights?.value ?? const <int>{};
    final scale = scalePitchClasses;
    final gap = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF8E887B);

    // White keys: ivory with a soft shade toward the front edge, and a lip
    // at the bottom that disappears when the key is pressed.
    for (final pitch in layout.whitePitches) {
      final r = layout.keyRect(pitch).deflate(0.5);
      final isDown = down.contains(pitch);
      final isLit = lit.contains(pitch);
      final rr = RRect.fromRectAndCorners(
        r,
        bottomLeft: const Radius.circular(7),
        bottomRight: const Radius.circular(7),
      );
      final Paint face = Paint();
      if (isDown) {
        face.color = Color.alphaBlend(colors.primary.withValues(alpha: 0.9), MelodiaColors.ivory);
      } else if (isLit) {
        face.color = Color.alphaBlend(colors.accent.withValues(alpha: 0.85), MelodiaColors.ivory);
      } else {
        face.shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFBF8F1), MelodiaColors.ivory, MelodiaColors.ivoryShade],
          stops: [0, 0.82, 1],
        ).createShader(r);
      }
      canvas.drawRRect(rr, face);
      if (!isDown) {
        // The lip: the front edge of the key catching the light.
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(r.left, r.bottom - 6, r.right, r.bottom),
            bottomLeft: const Radius.circular(7),
            bottomRight: const Radius.circular(7),
          ),
          Paint()..color = const Color(0x1F000000),
        );
      }
      canvas.drawRRect(rr, gap);

      final active = isDown || isLit;
      final isC = pitch % 12 == 0;
      if (isC || labelAllKeys) {
        _label(
          canvas,
          isC ? pitchName(pitch) : kNoteNames[pitch % 12],
          Offset(r.center.dx, r.bottom - 16),
          active ? Colors.white : MelodiaColors.keyInk,
          bold: isC,
        );
      }
      if (scale != null && scale.contains(pitch % 12)) {
        _dot(
          canvas,
          Offset(r.center.dx, r.bottom - 38),
          root: pitch % 12 == scaleRoot,
          onDark: active,
        );
      }
    }

    // Black keys: ebony with a lighter top face and a bevel at the front.
    for (var pitch = layout.lowPitch; pitch <= layout.highPitch; pitch++) {
      if (!isBlackKey(pitch)) continue;
      final r = layout.keyRect(pitch);
      final isDown = down.contains(pitch);
      final isLit = lit.contains(pitch);
      final rr = RRect.fromRectAndCorners(
        r,
        bottomLeft: const Radius.circular(5),
        bottomRight: const Radius.circular(5),
      );
      // A soft shadow onto the white keys, shorter when the key is down.
      canvas.drawRRect(
        rr.shift(Offset(0, isDown ? 1 : 3)),
        Paint()
          ..color = const Color(0x55000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      final Paint face = Paint();
      if (isDown) {
        face.color = Color.alphaBlend(colors.primary.withValues(alpha: 0.75), MelodiaColors.ebony);
      } else if (isLit) {
        face.color = Color.alphaBlend(colors.accent.withValues(alpha: 0.7), MelodiaColors.ebony);
      } else {
        face.shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B2B33), MelodiaColors.ebony, Color(0xFF0C0C10)],
          stops: [0, 0.8, 1],
        ).createShader(r);
      }
      canvas.drawRRect(rr, face);
      if (!isDown) {
        // Top face highlight, inset from the edges.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(r.left + 3, r.top, r.right - 3, r.bottom - 9),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0x14FFFFFF),
        );
      }
      if (scale != null && scale.contains(pitch % 12)) {
        _dot(
          canvas,
          Offset(r.center.dx, r.bottom - 16),
          root: pitch % 12 == scaleRoot,
          onDark: true,
        );
      }
    }

    // The felt strip, drawn last so it sits over the top of every key.
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, _felt), Paint()..color = MelodiaColors.felt);
    canvas.drawRect(
      Rect.fromLTWH(0, _felt, size.width, 3),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x40000000), Color(0x00000000)],
        ).createShader(Rect.fromLTWH(0, _felt, size.width, 3)),
    );
  }

  void _dot(Canvas canvas, Offset at, {required bool root, required bool onDark}) {
    final color = onDark ? Colors.white : colors.primary;
    final paint = Paint()..color = color;
    if (root) {
      canvas.drawCircle(at, 5.5, paint);
    } else {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(at, 4.5, paint);
    }
  }

  void _label(Canvas canvas, String text, Offset center, Color color, {bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final down = pressed.value;
    return [
      for (var pitch = layout.lowPitch; pitch <= layout.highPitch; pitch++)
        CustomPainterSemantics(
          rect: layout.semanticRect(pitch),
          properties: SemanticsProperties(
            label: pitchSpoken(pitch),
            button: true,
            selected: down.contains(pitch),
            textDirection: TextDirection.ltr,
            onTap: () => onSemanticTap(pitch),
          ),
        ),
    ];
  };

  @override
  bool shouldRepaint(_KeyboardPainter old) =>
      old.layout != layout ||
      old.colors != colors ||
      old.scaleRoot != scaleRoot ||
      old.labelAllKeys != labelAllKeys ||
      !setEquals(old.scalePitchClasses, scalePitchClasses);

  @override
  bool shouldRebuildSemantics(_KeyboardPainter old) => old.layout != layout;
}

/// A strip showing the whole keyboard with a window over the part that is
/// visible. Drag or tap it to move the keys; this is how the piano scrolls
/// without stealing touches from the keys themselves.
class PianoRangeBar extends StatefulWidget {
  const PianoRangeBar({
    super.key,
    required this.scrollController,
    required this.keyWidth,
    this.lowPitch = kLowestPitch,
    this.highPitch = kHighestPitch,
    this.height = 48,
  });

  final ScrollController scrollController;
  final double keyWidth;
  final int lowPitch;
  final int highPitch;
  final double height;

  @override
  State<PianoRangeBar> createState() => _PianoRangeBarState();
}

class _PianoRangeBarState extends State<PianoRangeBar> {
  void _jump(double localX, double barWidth, double contentWidth) {
    final c = widget.scrollController;
    if (!c.hasClients) return;
    final viewport = c.position.viewportDimension;
    final target = localX / barWidth * contentWidth - viewport / 2;
    c.jumpTo(target.clamp(0.0, c.position.maxScrollExtent));
  }

  void _nudge(int octaves) {
    final c = widget.scrollController;
    if (!c.hasClients) return;
    final target = c.offset + octaves * 7 * widget.keyWidth;
    c.jumpTo(target.clamp(0.0, c.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final whiteCount = KeyboardLayout(
          lowPitch: widget.lowPitch,
          highPitch: widget.highPitch,
          whiteWidth: 1,
          height: 1,
        ).whiteCount;
        final mini = KeyboardLayout(
          lowPitch: widget.lowPitch,
          highPitch: widget.highPitch,
          whiteWidth: constraints.maxWidth / whiteCount,
          height: widget.height - 12,
        );
        final contentWidth = mini.whiteCount * widget.keyWidth;
        return Semantics(
          label: 'Keyboard range',
          hint: 'Swipe up or down to move by an octave',
          slider: true,
          onIncrease: () => _nudge(1),
          onDecrease: () => _nudge(-1),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _jump(d.localPosition.dx, constraints.maxWidth, contentWidth),
            onHorizontalDragUpdate: (d) =>
                _jump(d.localPosition.dx, constraints.maxWidth, contentWidth),
            child: SizedBox(
              height: widget.height,
              child: CustomPaint(
                size: Size(constraints.maxWidth, widget.height),
                painter: _RangeBarPainter(
                  layout: mini,
                  colors: colors,
                  scroll: widget.scrollController,
                  contentWidth: contentWidth,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RangeBarPainter extends CustomPainter {
  _RangeBarPainter({
    required this.layout,
    required this.colors,
    required this.scroll,
    required this.contentWidth,
  }) : super(repaint: scroll);

  final KeyboardLayout layout;
  final MelodiaColors colors;
  final ScrollController scroll;
  final double contentWidth;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 6.0;
    canvas.save();
    canvas.translate(0, top);
    final white = Paint()..color = const Color(0xFFDADCE3);
    final gap = Paint()
      ..color = const Color(0xFF8A8F9C)
      ..strokeWidth = 1;
    final black = Paint()..color = const Color(0xFF1C1C1E);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, layout.width, layout.height),
        const Radius.circular(4),
      ),
      white,
    );
    for (var i = 1; i < layout.whiteCount; i++) {
      final x = i * layout.whiteWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, layout.height), gap);
    }
    for (var p = layout.lowPitch; p <= layout.highPitch; p++) {
      if (isBlackKey(p)) canvas.drawRect(layout.keyRect(p), black);
    }
    canvas.restore();

    if (scroll.hasClients && scroll.position.hasContentDimensions) {
      final viewport = scroll.position.viewportDimension;
      final left = scroll.offset / contentWidth * size.width;
      final width = math.min(size.width, viewport / contentWidth * size.width);
      final window = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 1, width, size.height - 2),
        const Radius.circular(8),
      );
      canvas.drawRRect(window, Paint()..color = colors.primary.withValues(alpha: 0.28));
      canvas.drawRRect(
        window,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = colors.primaryText,
      );
    }
  }

  @override
  bool shouldRepaint(_RangeBarPainter old) =>
      old.layout != layout || old.colors != colors || old.contentWidth != contentWidth;
}
