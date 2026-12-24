import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/music/score.dart';
import 'score_layout.dart';

/// Symbols in the Bravura font, by their SMuFL code points. The font is
/// drawn so that one em is four staff spaces and each symbol's origin is
/// where it attaches: a notehead's centre line, the line a clef names, the
/// end of the stem a flag hangs from.
abstract final class Glyph {
  static const brace = 0xE000;
  static const gClef = 0xE050;
  static const fClef = 0xE062;
  static const timeSig0 = 0xE080;
  static const noteheadWhole = 0xE0A2;
  static const noteheadHalf = 0xE0A3;
  static const noteheadBlack = 0xE0A4;
  static const augmentationDot = 0xE1E7;
  static const flag8thUp = 0xE240;
  static const flag8thDown = 0xE241;
  static const flag16thUp = 0xE242;
  static const flag16thDown = 0xE243;
  static const flat = 0xE260;
  static const natural = 0xE261;
  static const sharp = 0xE262;
  static const restWhole = 0xE4E3;
  static const restHalf = 0xE4E4;
  static const restQuarter = 0xE4E5;
  static const rest8th = 0xE4E6;
  static const rest16th = 0xE4E7;
}

/// Where each sharp or flat of a key signature sits on a treble staff, as
/// steps above the top line (negative is below). A bass staff is the same
/// pattern two steps lower.
const List<int> _sharpSteps = [0, -3, 1, -2, -5, -1, -4];
const List<int> _flatSteps = [-4, -1, -5, -2, -6, -3, -7];

/// Draws one system (one line) of a score.
class SystemPainter extends CustomPainter {
  SystemPainter({
    required this.layout,
    required this.index,
    required this.space,
    required this.ink,
    required this.live,
    required this.playhead,
  }) : super(repaint: playhead);

  final ScoreLayout layout;
  final int index;

  /// Pixels in one staff space.
  final double space;
  final Color ink;

  /// Colour of the notes sounding now.
  final Color live;

  /// Sixteenths from the start of the piece to what is sounding; -1 when
  /// nothing is playing.
  final ValueListenable<int> playhead;

  static final Map<(int, int, int), (TextPainter, double)> _glyphs = {};

  void _glyph(Canvas canvas, int codePoint, double x, double y, {Color? color, double? size}) {
    final fontSize = size ?? space * 4;
    final c = color ?? ink;
    final key = (codePoint, (fontSize * 64).round(), c.toARGB32());
    var entry = _glyphs[key];
    if (entry == null) {
      if (_glyphs.length > 600) _glyphs.clear();
      final painter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(codePoint),
          style: TextStyle(fontFamily: 'Bravura', fontSize: fontSize, color: c, height: 1),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      entry = (painter, painter.computeDistanceToActualBaseline(TextBaseline.alphabetic));
      _glyphs[key] = entry;
    }
    entry.$1.paint(canvas, Offset(x, y - entry.$2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final system = layout.systems[index];
    final score = layout.score;
    final sp = space;
    final grand = score.staves.length > 1;
    final now = playhead.value;
    final line = Paint()
      ..color = ink.withValues(alpha: 0.7)
      ..strokeWidth = math.max(0.9, kStaffLine * sp);
    final solid = Paint()..color = ink;

    final staffLeft = grand ? 1.0 * sp : 0.0;
    final right = system.width * sp;
    final top = system.staffTop.first * sp;
    final bottom = (system.staffTop.last + 4) * sp;

    for (final staffTop in system.staffTop) {
      for (var l = 0; l < 5; l++) {
        final y = (staffTop + l) * sp;
        canvas.drawLine(Offset(staffLeft, y), Offset(right, y), line);
      }
    }

    // What starts the line: brace, clef, key signature, time signature.
    if (grand) {
      canvas.drawRect(Rect.fromLTRB(staffLeft, top, staffLeft + kThinBarline * sp, bottom), solid);
      _glyph(canvas, Glyph.brace, 0.1 * sp, bottom, size: bottom - top);
    }
    var x = (grand ? 1.0 : 0.4) + 0.5;
    for (var s = 0; s < score.staves.length; s++) {
      final treble = score.staves[s].clef == Clef.treble;
      // The G clef curls round the G line; the F clef's dots straddle F.
      final clefLine = system.staffTop[s] + (treble ? 3 : 1);
      _glyph(canvas, treble ? Glyph.gClef : Glyph.fClef, x * sp, clefLine * sp);
    }
    x += 2.75;
    if (score.fifths != 0) {
      x += 0.4;
      final steps = score.fifths > 0 ? _sharpSteps : _flatSteps;
      for (var i = 0; i < score.fifths.abs() && i < 7; i++) {
        for (var s = 0; s < score.staves.length; s++) {
          final shift = score.staves[s].clef == Clef.treble ? 0 : 2;
          final y = system.staffTop[s] - (steps[i] - shift) / 2;
          _glyph(canvas, score.fifths > 0 ? Glyph.sharp : Glyph.flat, x * sp, y * sp);
        }
        x += 1.0;
      }
    }
    if (system.showTime) {
      x += 0.6;
      final upper = '${score.beatsPerBar}', lower = '${score.beatUnit}';
      final width = math.max(upper.length, lower.length) * 1.8;
      for (final staffTop in system.staffTop) {
        _digits(canvas, upper, (x + (width - upper.length * 1.8) / 2) * sp, (staffTop + 1) * sp);
        _digits(canvas, lower, (x + (width - lower.length * 1.8) / 2) * sp, (staffTop + 3) * sp);
      }
    }

    // Bar lines.
    final lastBarOfPiece = score.barCount - 1;
    for (final bar in system.bars) {
      final barRight = (bar.x + bar.width) * sp;
      if (bar.index == lastBarOfPiece) {
        canvas.drawRect(Rect.fromLTRB(barRight, top, barRight + kThinBarline * sp, bottom), solid);
        canvas.drawRect(Rect.fromLTRB(right - kThickBarline * sp, top, right, bottom), solid);
      } else {
        canvas.drawRect(Rect.fromLTRB(barRight, top, barRight + kThinBarline * sp, bottom), solid);
      }
    }

    // The music.
    for (final bar in system.bars) {
      for (var s = 0; s < bar.staves.length; s++) {
        final clef = score.staves[s].clef;
        final staffTop = system.staffTop[s] * sp;
        for (final t in bar.staves[s]) {
          final at = t.bar * score.barLength + t.token.start;
          final sounding = !t.token.isRest && now >= at && now < at + t.token.length;
          _token(canvas, t, clef, staffTop, sounding ? live : ink, line);
          if (t.beam != null && identical(t.beam!.tokens.first, t)) {
            _beam(canvas, t.beam!, clef, staffTop, solid);
          }
          if (t.token.tieToNext) _tiesFrom(canvas, t, clef, staffTop, right);
        }
      }
    }
    // Ties arriving from the line above.
    for (var s = 0; s < score.staves.length; s++) {
      final first = system.bars.first.staves[s].first;
      if (!first.token.tiedFromPrevious) continue;
      final clef = score.staves[s].clef;
      for (var i = 0; i < first.token.notes.length; i++) {
        final y = system.staffTop[s] * sp + stepOffset(clef, first.token.notes[i].step) * sp;
        _tie(
          canvas,
          (system.bars.first.x + 0.2) * sp,
          (first.headX(i) - 0.15) * sp,
          y,
          _tieUp(first, i),
        );
      }
    }
  }

  void _digits(Canvas canvas, String digits, double x, double y) {
    for (var i = 0; i < digits.length; i++) {
      _glyph(canvas, Glyph.timeSig0 + digits.codeUnitAt(i) - 0x30, x + i * 1.8 * space, y);
    }
  }

  void _token(
    Canvas canvas,
    TokenLayout t,
    Clef clef,
    double staffTop,
    Color color,
    Paint staffLine,
  ) {
    final sp = space;
    final token = t.token;
    if (token.isRest) {
      final (glyph, lineOffset) = switch (token.wholeBarRest ? 16 : token.length) {
        16 => (Glyph.restWhole, 1.0), // hangs from the fourth line
        8 => (Glyph.restHalf, 2.0), // sits on the middle line
        4 || 6 => (Glyph.restQuarter, 2.0),
        2 || 3 => (Glyph.rest8th, 2.0),
        _ => (Glyph.rest16th, 2.0),
      };
      _glyph(canvas, glyph, t.x * sp, staffTop + lineOffset * sp, color: color);
      if (token.dotted && !token.wholeBarRest) {
        _glyph(canvas, Glyph.augmentationDot, (t.x + 1.45) * sp, staffTop + 1.5 * sp, color: color);
      }
      return;
    }

    final notes = token.notes;
    double yOf(int i) => staffTop + stepOffset(clef, notes[i].step) * sp;
    final head = t.headWidth;
    var minX = t.x, maxX = t.x + head;
    for (var i = 0; i < notes.length; i++) {
      minX = math.min(minX, t.headX(i));
      maxX = math.max(maxX, t.headX(i) + head);
    }

    // Ledger lines, for notes beyond the staff.
    final ledger = Paint()
      ..color = staffLine.color
      ..strokeWidth = math.max(1.0, kLedgerLine * sp);
    final topStep = topLineStep(clef), bottomStep = topStep - 8;
    for (var step = topStep + 2; step <= notes.last.step; step += 2) {
      final y = staffTop + stepOffset(clef, step) * sp;
      canvas.drawLine(
        Offset((minX - kLedgerExtension) * sp, y),
        Offset((maxX + kLedgerExtension) * sp, y),
        ledger,
      );
    }
    for (var step = bottomStep - 2; step >= notes.first.step; step -= 2) {
      final y = staffTop + stepOffset(clef, step) * sp;
      canvas.drawLine(
        Offset((minX - kLedgerExtension) * sp, y),
        Offset((maxX + kLedgerExtension) * sp, y),
        ledger,
      );
    }

    final headGlyph = switch (token.length) {
      16 => Glyph.noteheadWhole,
      8 || 12 => Glyph.noteheadHalf,
      _ => Glyph.noteheadBlack,
    };
    final dotYs = <double>{};
    for (var i = 0; i < notes.length; i++) {
      final y = yOf(i);
      _glyph(canvas, headGlyph, t.headX(i) * sp, y, color: color);
      final sign = notes[i].accidental;
      if (sign != null) {
        final (glyph, width) = switch (sign) {
          Accidental.sharp => (Glyph.sharp, 0.996),
          Accidental.flat => (Glyph.flat, 0.904),
          Accidental.natural => (Glyph.natural, 0.672),
        };
        final ax = minX - 0.25 - width - t.accidentalColumn[i] * kAccidentalColumn;
        _glyph(canvas, glyph, ax * sp, y, color: color);
      }
      if (token.dotted) {
        // A dot never sits on a line: it moves up into the space.
        final onLine = (topStep - notes[i].step).isEven;
        dotYs.add(onLine ? y - sp / 2 : y);
      }
    }
    for (final y in dotYs) {
      _glyph(canvas, Glyph.augmentationDot, (maxX + 0.35) * sp, y, color: color);
    }

    if (token.length == 16) return; // whole notes have no stem
    final stem = Paint()..color = color;
    final tip = staffTop + (t.beam != null ? beamOffset(t.beam!, clef) : stemTip(t, clef)) * sp;
    final stemX = t.stemX * sp, half = kStemThickness * sp / 2;
    // The stem leaves the head a little off its centre line, where the
    // head's outline is.
    final from = t.stemUp ? yOf(0) - 0.168 * sp : yOf(notes.length - 1) + 0.168 * sp;
    canvas.drawRect(
      Rect.fromLTRB(stemX - half, math.min(from, tip), stemX + half, math.max(from, tip)),
      stem,
    );
    if (t.beam == null && token.length <= 3) {
      final sixteenth = token.length == 1;
      final glyph = t.stemUp
          ? (sixteenth ? Glyph.flag16thUp : Glyph.flag8thUp)
          : (sixteenth ? Glyph.flag16thDown : Glyph.flag8thDown);
      _glyph(canvas, glyph, stemX - half, tip, color: color);
    }
  }

  void _beam(Canvas canvas, BeamGroup group, Clef clef, double staffTop, Paint fill) {
    final sp = space;
    final up = group.tokens.first.stemUp;
    final y = staffTop + beamOffset(group, clef) * sp;
    final half = kStemThickness * sp / 2;
    final thickness = kBeamThickness * sp;
    // The beam starts at the stem tips and is as thick as it is towards the
    // noteheads.
    Rect bar(double x1, double x2, int level) {
      final offset = level * (kBeamThickness + kBeamGap) * sp * (up ? 1 : -1);
      final edge = y + offset;
      return up
          ? Rect.fromLTRB(x1, edge, x2, edge + thickness)
          : Rect.fromLTRB(x1, edge - thickness, x2, edge);
    }

    final tokens = group.tokens;
    canvas.drawRect(bar(tokens.first.stemX * sp - half, tokens.last.stemX * sp + half, 0), fill);
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i].token.length != 1) continue;
      final x = tokens[i].stemX * sp;
      final nextToo = i + 1 < tokens.length && tokens[i + 1].token.length == 1;
      final previousToo = i > 0 && tokens[i - 1].token.length == 1;
      if (nextToo) {
        canvas.drawRect(bar(x - half, tokens[i + 1].stemX * sp + half, 1), fill);
      } else if (!previousToo) {
        // A lone sixteenth gets a stub, pointing into the group.
        final stub = 1.0 * sp;
        canvas.drawRect(i == 0 ? bar(x - half, x + stub, 1) : bar(x - stub, x + half, 1), fill);
      }
    }
  }

  /// A lone note's tie bows away from its stem; in a chord the upper notes'
  /// ties bow up and the lower ones' down.
  bool _tieUp(TokenLayout t, int i) {
    final count = t.token.notes.length;
    return count == 1 ? !t.stemUp : i >= count / 2;
  }

  void _tiesFrom(Canvas canvas, TokenLayout t, Clef clef, double staffTop, double systemRight) {
    final sp = space;
    final next = t.next;
    if (next == null) return;
    final sameLine = next.system == t.system;
    for (var i = 0; i < t.token.notes.length; i++) {
      final y = staffTop + stepOffset(clef, t.token.notes[i].step) * sp;
      final from = (t.headX(i) + t.headWidth + 0.15) * sp;
      final to = sameLine ? (next.headX(i) - 0.15) * sp : systemRight - 0.15 * sp;
      _tie(canvas, from, to, y, _tieUp(t, i));
    }
  }

  void _tie(Canvas canvas, double x1, double x2, double y, bool up) {
    if (x2 <= x1) return;
    final sp = space;
    final direction = up ? -1.0 : 1.0;
    final y0 = y + direction * 0.5 * sp;
    final span = x2 - x1;
    final height = (0.3 * sp + span * 0.1).clamp(0.45 * sp, 1.3 * sp) * direction;
    final thickness = 0.2 * sp * direction;
    final path = Path()
      ..moveTo(x1, y0)
      ..cubicTo(x1 + span * 0.25, y0 + height, x1 + span * 0.75, y0 + height, x2, y0)
      ..cubicTo(
        x1 + span * 0.75,
        y0 + height - thickness,
        x1 + span * 0.25,
        y0 + height - thickness,
        x1,
        y0,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(SystemPainter old) =>
      old.layout != layout ||
      old.index != index ||
      old.space != space ||
      old.ink != ink ||
      old.live != live ||
      old.playhead != playhead;
}
