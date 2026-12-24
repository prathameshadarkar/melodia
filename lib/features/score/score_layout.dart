import 'dart:math' as math;

import '../../core/music/score.dart';

// Where everything in a score goes. All sizes here are in staff spaces (the
// gap between two staff lines), so the same layout can be drawn at any size.
// Nothing in this file draws.

/// Sizes from the Bravura font and the SMuFL engraving defaults it ships.
const double kHeadWidth = 1.18;
const double kWholeHeadWidth = 1.688;
const double kStemThickness = 0.12;
const double kStemLength = 3.5;
const double kStaffLine = 0.13;
const double kLedgerLine = 0.16;
const double kLedgerExtension = 0.4;
const double kBeamThickness = 0.5;
const double kBeamGap = 0.25;
const double kThinBarline = 0.16;
const double kThickBarline = 0.5;

/// The double bar line that closes a piece: thin, a gap, thick.
const double kFinalBarGap = 0.4;
const double kFinalBarline = kThinBarline + kFinalBarGap + kThickBarline;
const double kAccidentalColumn = 1.1;
const double kDotAdvance = 0.75;

/// Step (see [ScoreNote.step]) of the top line of a staff: F5 or A3.
int topLineStep(Clef clef) => clef == Clef.treble ? 38 : 26;

/// Step of the middle line: B4 or D3.
int middleLineStep(Clef clef) => topLineStep(clef) - 4;

bool _flagged(ScoreToken t) => !t.isRest && t.length <= 3;

/// One note, chord or rest, placed.
class TokenLayout {
  TokenLayout({required this.token, required this.staff, required this.bar});

  final ScoreToken token;
  final int staff;

  /// Bar number from 0, in the whole piece.
  final int bar;

  /// Left edge of the noteheads (or the rest), from the left of the system.
  double x = 0;

  bool stemUp = true;

  /// For each note: sits on the far side of the stem, because the note next
  /// to it is only a step away and they would overlap.
  List<bool> flipped = const [];

  /// For each note with an accidental, which column left of the chord it is
  /// in (0 is nearest); -1 for notes without one.
  List<int> accidentalColumn = const [];

  /// Tokens joined by a beam share a group; null means a flag (or nothing).
  BeamGroup? beam;

  /// The token after this one on the same staff, wherever it is; ties run
  /// to it. Null at the end of the piece.
  TokenLayout? next;

  /// Which system this token was placed in.
  int system = 0;

  double get headWidth => token.length == 16 ? kWholeHeadWidth : kHeadWidth;

  /// X of the stem's centre line.
  double get stemX => stemUp ? x + headWidth - kStemThickness / 2 : x + kStemThickness / 2;

  /// Left edge of note [i]'s head.
  double headX(int i) => !flipped[i] ? x : (stemUp ? x + headWidth : x - headWidth);

  double get leftExtent {
    var columns = 0;
    for (final c in accidentalColumn) {
      if (c + 1 > columns) columns = c + 1;
    }
    final flip = !stemUp && flipped.contains(true) ? headWidth : 0.0;
    return flip + (columns == 0 ? 0 : 0.25 + columns * kAccidentalColumn);
  }

  double get rightExtent {
    if (token.isRest) return 1.2 + (token.dotted ? kDotAdvance : 0);
    final flip = stemUp && flipped.contains(true) ? headWidth : 0.0;
    final flag = _flagged(token) && beam == null && stemUp ? 0.9 : 0.0;
    return headWidth + flip + math.max(token.dotted ? kDotAdvance : 0.0, flag);
  }
}

class BeamGroup {
  BeamGroup(this.tokens);

  final List<TokenLayout> tokens;
}

class BarLayout {
  BarLayout({required this.index, required this.staves});

  final int index;

  /// Tokens per staff.
  final List<List<TokenLayout>> staves;

  /// From the left of the system; set when the system is laid out.
  double x = 0;
  double width = 0;

  /// The width the bar would like, and how much of that is spacing that
  /// can stretch (the rest is the symbols themselves).
  double naturalWidth = 0;
  double flexWidth = 0;
}

class SystemLayout {
  SystemLayout({required this.bars, required this.showTime, required this.prefixWidth});

  final List<BarLayout> bars;

  /// The first system also shows the time signature.
  final bool showTime;

  /// Room taken by the brace, clef, key signature and time signature.
  final double prefixWidth;

  double width = 0;

  /// Top line of each staff, from the top of the system.
  List<double> staffTop = const [];
  double height = 0;

  int get firstBar => bars.first.index;
  int get lastBar => bars.last.index;
}

class ScoreLayout {
  ScoreLayout({required this.score, required this.systems, required this.width});

  final Score score;
  final List<SystemLayout> systems;

  /// Width every system was laid out to.
  final double width;

  /// Which system holds [bar].
  int systemOfBar(int bar) {
    for (var i = 0; i < systems.length; i++) {
      if (bar <= systems[i].lastBar) return i;
    }
    return systems.length - 1;
  }
}

/// Room before the first bar of a system: brace, clef and key signature,
/// plus the time signature on the first system.
double prefixWidth(Score score, {required bool showTime}) {
  var w = score.staves.length > 1 ? 1.0 : 0.4; // brace or margin
  w += 0.5 + 2.75; // clef
  if (score.fifths != 0) w += 0.4 + score.fifths.abs() * 1.0;
  if (showTime) {
    final digits = math.max('${score.beatsPerBar}'.length, '${score.beatUnit}'.length);
    w += 0.6 + digits * 1.8;
  }
  return w + 0.4;
}

/// How far apart two symbols sit when the first lasts [sixteenths]: longer
/// notes get more room, but not in proportion.
double _advance(int sixteenths) => 2.3 * math.pow(sixteenths, 0.36);

/// Room between a bar line and the first thing in the bar: enough that a
/// stem on the left of a note is not read as a second bar line.
const double _barPadding = 1.4;

/// Lays [score] out in systems [width] staff spaces wide.
ScoreLayout layoutScore(Score score, {required double width}) {
  final groupSize = _beamGroupSize(score);
  final bars = <BarLayout>[];
  for (var b = 0; b < score.barCount; b++) {
    final staves = <List<TokenLayout>>[];
    for (var s = 0; s < score.staves.length; s++) {
      final tokens = [
        for (final t in score.staves[s].bars[b].tokens) TokenLayout(token: t, staff: s, bar: b),
      ];
      _stemsAndBeams(tokens, score.staves[s].clef, groupSize);
      staves.add(tokens);
    }
    final bar = BarLayout(index: b, staves: staves);
    _placeColumns(bar, score.barLength, stretch: 0);
    bars.add(bar);
  }

  // Fill each system with as many bars as fit.
  final systems = <SystemLayout>[];
  var i = 0;
  while (i < bars.length) {
    final first = systems.isEmpty;
    final prefix = prefixWidth(score, showTime: first);
    // Room for bars on a line that ends with bar [through]: the closing
    // double bar line of the piece is wider than a plain one.
    double room(int through) =>
        width - prefix - (through == bars.length - 1 ? kFinalBarline : kThinBarline);
    final line = <BarLayout>[bars[i]];
    var used = bars[i].naturalWidth;
    var flex = bars[i].flexWidth;
    i++;
    while (i < bars.length && used + bars[i].naturalWidth <= room(i)) {
      used += bars[i].naturalWidth;
      flex += bars[i].flexWidth;
      line.add(bars[i]);
      i++;
    }
    final system = SystemLayout(bars: line, showTime: first, prefixWidth: prefix);
    // Spread the bars to the full width, except a short last line.
    final last = i >= bars.length;
    final available = room(i - 1);
    final target = last && used < available * 0.6 ? used : available;
    // Only the spacing stretches, so the extra is shared out over that.
    final stretch = flex > 0 ? (target - used) / flex : 0.0;
    var x = prefix;
    for (final bar in line) {
      _placeColumns(bar, score.barLength, stretch: stretch);
      bar.x = x;
      for (final staff in bar.staves) {
        for (final t in staff) {
          t.x += x;
        }
      }
      x += bar.width;
    }
    system.width = x + (last ? kFinalBarline : kThinBarline);
    _vertical(system, score);
    for (final bar in line) {
      for (final staff in bar.staves) {
        for (final t in staff) {
          t.system = systems.length;
        }
      }
    }
    systems.add(system);
  }
  for (var s = 0; s < score.staves.length; s++) {
    TokenLayout? previous;
    for (final bar in bars) {
      for (final t in bar.staves[s]) {
        previous?.next = t;
        previous = t;
      }
    }
  }
  return ScoreLayout(score: score, systems: systems, width: width);
}

/// The widest any bar wants to be, with the first system's prefix: a score
/// must be drawn small enough for this to fit.
double widestBar(Score score) {
  final layout = layoutScore(score, width: double.maxFinite);
  var widest = 0.0;
  for (final bar in layout.systems.single.bars) {
    if (bar.naturalWidth > widest) widest = bar.naturalWidth;
  }
  return widest + prefixWidth(score, showTime: true) + kFinalBarline;
}

int _beamGroupSize(Score score) {
  final compound =
      (score.beatUnit == 8 || score.beatUnit == 16) &&
      score.beatsPerBar % 3 == 0 &&
      score.beatsPerBar >= 6;
  return compound ? 3 * 16 ~/ score.beatUnit : 4;
}

void _stemsAndBeams(List<TokenLayout> tokens, Clef clef, int groupSize) {
  final middle = middleLineStep(clef);

  // Farthest note from the middle line decides: above it, stems go down.
  bool upFor(Iterable<TokenLayout> group) {
    var far = 0;
    for (final t in group) {
      for (final n in t.token.notes) {
        final d = n.step - middle;
        if (d.abs() > far.abs() || (d.abs() == far.abs() && d > 0)) far = d;
      }
    }
    return far < 0;
  }

  var i = 0;
  while (i < tokens.length) {
    final t = tokens[i];
    if (t.token.isRest) {
      i++;
      continue;
    }
    var j = i + 1;
    if (_flagged(t.token)) {
      while (j < tokens.length &&
          _flagged(tokens[j].token) &&
          tokens[j].token.start ~/ groupSize == t.token.start ~/ groupSize) {
        j++;
      }
    }
    final group = tokens.sublist(i, j);
    final up = upFor(group);
    final beam = group.length > 1 ? BeamGroup(group) : null;
    for (final g in group) {
      g.stemUp = up;
      g.beam = beam;
      _chord(g);
    }
    i = j;
  }
}

/// Puts notes a step apart on opposite sides of the stem, and stacks
/// accidentals so they don't collide.
void _chord(TokenLayout t) {
  final notes = t.token.notes;
  final flipped = List.filled(notes.length, false);
  if (t.stemUp) {
    for (var i = 1; i < notes.length; i++) {
      flipped[i] = !flipped[i - 1] && notes[i].step - notes[i - 1].step == 1;
    }
  } else {
    for (var i = notes.length - 2; i >= 0; i--) {
      flipped[i] = !flipped[i + 1] && notes[i + 1].step - notes[i].step == 1;
    }
  }
  t.flipped = flipped;

  final columns = List.filled(notes.length, -1);
  final lastInColumn = <int>[]; // step of the lowest accidental so far, per column
  for (var i = notes.length - 1; i >= 0; i--) {
    if (notes[i].accidental == null) continue;
    var c = 0;
    // Accidentals closer than a seventh need their own column.
    while (c < lastInColumn.length && lastInColumn[c] - notes[i].step < 6) {
      c++;
    }
    if (c == lastInColumn.length) {
      lastInColumn.add(notes[i].step);
    } else {
      lastInColumn[c] = notes[i].step;
    }
    columns[i] = c;
  }
  t.accidentalColumn = columns;
}

/// Sets each token's x within the bar (from the bar's left edge) and the
/// bar's width. Tokens that start together on different staves line up.
/// [stretch] is how much extra to give the flexible space, as a fraction.
void _placeColumns(BarLayout bar, int barLength, {required double stretch}) {
  final starts = <int>{};
  for (final staff in bar.staves) {
    for (final t in staff) {
      if (!t.token.wholeBarRest) starts.add(t.token.start);
    }
  }
  final order = starts.toList()..sort();
  if (order.isEmpty) {
    // Nothing but whole-bar rests.
    bar.naturalWidth = 6;
    bar.flexWidth = 6;
    bar.width = 6 * (1 + stretch);
    for (final staff in bar.staves) {
      for (final t in staff) {
        t.x = (bar.width - 1.13) / 2;
      }
    }
    return;
  }

  List<TokenLayout> at(int start) => [
    for (final staff in bar.staves)
      for (final t in staff)
        if (!t.token.wholeBarRest && t.token.start == start) t,
  ];
  double left(int start) => at(start).fold(0.0, (m, t) => math.max(m, t.leftExtent));
  double right(int start) => at(start).fold(0.0, (m, t) => math.max(m, t.rightExtent));

  var x = _barPadding + left(order.first);
  var natural = x;
  var flex = 0.0;
  final xs = <int, double>{};
  for (var i = 0; i < order.length; i++) {
    xs[order[i]] = x;
    final next = i + 1 < order.length ? order[i + 1] : barLength;
    final ideal = _advance(next - order[i]);
    final needed = right(order[i]) + (i + 1 < order.length ? 0.45 + left(order[i + 1]) : 0.7);
    final step = math.max(ideal, needed);
    natural += step;
    flex += ideal;
    // Only the ideal spacing stretches; room made for accidentals does not.
    x += step + ideal * stretch;
  }
  bar.naturalWidth = natural;
  bar.flexWidth = flex;
  bar.width = x;
  for (final staff in bar.staves) {
    for (final t in staff) {
      t.x = t.token.wholeBarRest ? (bar.width - 1.13) / 2 : xs[t.token.start]!;
    }
  }
}

/// Top line of note [step] relative to the staff's top line, in spaces
/// (positive is below).
double stepOffset(Clef clef, int step) => (topLineStep(clef) - step) / 2;

/// Where a stem ends, relative to the staff's top line.
double stemTip(TokenLayout t, Clef clef) {
  final notes = t.token.notes;
  if (t.stemUp) {
    final top = stepOffset(clef, notes.last.step);
    // Reach at least the middle line, as stems on ledger-line notes do.
    return math.min(top - kStemLength, 2.0);
  }
  final bottom = stepOffset(clef, notes.first.step);
  return math.max(bottom + kStemLength, 2.0);
}

/// Where a beam sits, relative to the staff's top line: level, at the stem
/// tip that reaches farthest.
double beamOffset(BeamGroup beam, Clef clef) {
  final tips = beam.tokens.map((t) => stemTip(t, clef));
  return beam.tokens.first.stemUp ? tips.reduce(math.min) : tips.reduce(math.max);
}

void _vertical(SystemLayout system, Score score) {
  // How far the music reaches above the top line and below the bottom line
  // of each staff. Clefs set the least: the treble clef overshoots both.
  final above = [for (final s in score.staves) s.clef == Clef.treble ? 1.6 : 0.6];
  final below = [for (final s in score.staves) s.clef == Clef.treble ? 1.9 : 0.6];
  for (final bar in system.bars) {
    for (var s = 0; s < bar.staves.length; s++) {
      final clef = score.staves[s].clef;
      for (final t in bar.staves[s]) {
        if (t.token.isRest) continue;
        final notes = t.token.notes;
        var top = stepOffset(clef, notes.last.step) - 0.6;
        var bottom = stepOffset(clef, notes.first.step) + 0.6;
        if (t.token.length < 16) {
          final tip = t.beam != null ? beamOffset(t.beam!, clef) : stemTip(t, clef);
          top = math.min(top, tip - 0.3);
          bottom = math.max(bottom, tip + 0.3);
        }
        // Ties bow away from the stem.
        if (t.token.tieToNext || t.token.tiedFromPrevious) {
          top -= 0.6;
          bottom += 0.6;
        }
        above[s] = math.max(above[s], -top);
        below[s] = math.max(below[s], bottom - 4);
      }
    }
  }
  final tops = <double>[];
  var y = above.first + 0.5;
  for (var s = 0; s < score.staves.length; s++) {
    if (s > 0) y += math.max(5.0, below[s - 1] + above[s] + 0.8);
    tops.add(y);
    y += 4;
  }
  system.staffTop = tops;
  system.height = y + below.last + 0.5;
}
