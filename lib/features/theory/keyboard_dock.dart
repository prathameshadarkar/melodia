import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/piano_keyboard.dart';
import '../../core/widgets/sound_loading.dart';

/// A playable keyboard for the bottom of a screen that shows a few octaves.
///
/// When the whole range fits the width with comfortably wide keys it is
/// stretched to fit. Otherwise the keys keep the user's key width and scroll,
/// moved by a range bar above them, and the keyboard moves by itself to keep
/// highlighted keys in view.
class KeyboardDock extends StatefulWidget {
  const KeyboardDock({
    super.key,
    required this.lowPitch,
    required this.highPitch,
    required this.keyWidth,
    required this.height,
    this.focusLow,
    this.focusHigh,
    this.onNoteOn,
    this.onNoteOff,
    this.highlights,
    this.scaleRoot,
    this.scalePitchClasses,
    this.compact = false,
  });

  final int lowPitch;
  final int highPitch;

  /// Width of a white key when the keyboard has to scroll.
  final double keyWidth;

  /// Height of the keys.
  final double height;

  /// Keys to centre on when a scrolling keyboard first appears. Defaults to
  /// the middle of the range.
  final int? focusLow, focusHigh;

  final void Function(int pitch, int velocity)? onNoteOn;
  final void Function(int pitch)? onNoteOff;

  /// Pitches lit from outside. A scrolling keyboard follows them.
  final ValueListenable<Set<int>>? highlights;
  final int? scaleRoot;
  final Set<int>? scalePitchClasses;

  /// Uses a shorter range bar, for when there is little height to spare.
  final bool compact;

  @override
  State<KeyboardDock> createState() => _KeyboardDockState();
}

class _KeyboardDockState extends State<KeyboardDock> {
  /// Narrowest white key the keyboard is stretched down to before it
  /// scrolls instead, and the widest it is stretched up to.
  static const double _minFittedKey = 40;
  static const double _maxFittedKey = 72;

  final ScrollController _scroll = ScrollController();

  /// True once a scrolling keyboard has been moved to its starting place.
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    widget.highlights?.addListener(_followHighlights);
  }

  @override
  void didUpdateWidget(KeyboardDock old) {
    super.didUpdateWidget(old);
    if (old.highlights != widget.highlights) {
      old.highlights?.removeListener(_followHighlights);
      widget.highlights?.addListener(_followHighlights);
    }
  }

  @override
  void dispose() {
    widget.highlights?.removeListener(_followHighlights);
    _scroll.dispose();
    super.dispose();
  }

  KeyboardLayout get _layout => KeyboardLayout(
    lowPitch: widget.lowPitch,
    highPitch: widget.highPitch,
    whiteWidth: widget.keyWidth,
    height: 1,
  );

  /// Scrolls so the keys from [low] to [high] are centred. With
  /// [onlyIfHidden], leaves the keyboard alone when they are already in view.
  void _center(int low, int high, {bool onlyIfHidden = false}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final layout = _layout;
    final left = layout.keyRect(low.clamp(layout.lowPitch, layout.highPitch)).left;
    final right = layout.keyRect(high.clamp(layout.lowPitch, layout.highPitch)).right;
    final viewport = position.viewportDimension;
    if (onlyIfHidden && left >= position.pixels && right <= position.pixels + viewport) return;
    final target = ((left + right) / 2 - viewport / 2).clamp(0.0, position.maxScrollExtent);
    if (target != position.pixels) _scroll.jumpTo(target);
  }

  void _followHighlights() {
    final lit = widget.highlights?.value;
    if (lit == null || lit.isEmpty) return;
    _center(lit.reduce(math.min), lit.reduce(math.max), onlyIfHidden: true);
  }

  /// After layout: puts a newly shown scrolling keyboard on its starting
  /// keys, and pulls it back if a resize left it scrolled past the end (the
  /// keys never scroll by themselves, so nothing else would).
  void _settle() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    if (!_placed) {
      _placed = true;
      final layout = _layout;
      final middle = (layout.lowPitch + layout.highPitch) ~/ 2;
      _center(widget.focusLow ?? middle, widget.focusHigh ?? widget.focusLow ?? middle);
    } else if (position.pixels > position.maxScrollExtent) {
      _scroll.jumpTo(position.maxScrollExtent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      color: c.card,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final whites = KeyboardLayout(
            lowPitch: widget.lowPitch,
            highPitch: widget.highPitch,
            whiteWidth: 1,
            height: 1,
          ).whiteCount;
          final available = constraints.maxWidth;
          final scrolls =
              available / whites < _minFittedKey && widget.keyWidth * whites > available;

          if (!scrolls) {
            _placed = false;
            return Center(
              child: SizedBox(
                width: math.min(available, whites * _maxFittedKey),
                height: widget.height,
                child: _keyboard(null),
              ),
            );
          }

          WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PianoRangeBar(
                scrollController: _scroll,
                keyWidth: widget.keyWidth,
                lowPitch: widget.lowPitch,
                highPitch: widget.highPitch,
                height: widget.compact ? 32 : 40,
              ),
              const SizedBox(height: 6),
              SizedBox(height: widget.height, child: _keyboard(widget.keyWidth)),
            ],
          );
        },
      ),
    );
  }

  Widget _keyboard(double? keyWidth) => SoundLoadingNotice(
    child: PianoKeyboard(
      lowPitch: widget.lowPitch,
      highPitch: widget.highPitch,
      keyWidth: keyWidth,
      scrollController: keyWidth == null ? null : _scroll,
      onNoteOn: widget.onNoteOn,
      onNoteOff: widget.onNoteOff,
      highlights: widget.highlights,
      scaleRoot: widget.scaleRoot,
      scalePitchClasses: widget.scalePitchClasses,
    ),
  );
}
