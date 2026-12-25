import 'note.dart';

/// Turning a list of notes into what a musician would write on a staff:
/// bars of notes and rests with the right values, dots and ties, and each
/// pitch spelled for the key. Plain Dart: nothing here draws anything.
///
/// The grid is the sixteenth note. A quarter-note beat is four of them.
const int kSixteenthsPerBeat = 4;

/// Note values that can be written with one symbol, in sixteenths: whole,
/// dotted half, half, dotted quarter, quarter, dotted eighth, eighth,
/// sixteenth.
const List<int> kWritableLengths = [16, 12, 8, 6, 4, 3, 2, 1];

enum Clef { treble, bass }

enum Accidental { sharp, flat, natural }

/// One notehead.
class ScoreNote {
  const ScoreNote({required this.pitch, required this.step, this.accidental});

  final int pitch;

  /// Position by letter name: C4 is 28, D4 is 29, an octave is 7. Sharps and
  /// flats share the step of their letter.
  final int step;

  /// The sign to draw before the note, or null if the key signature or an
  /// earlier note in the bar already says it.
  final Accidental? accidental;
}

/// A note, a chord or a rest: one symbol's worth of time.
class ScoreToken {
  const ScoreToken({
    required this.start,
    required this.length,
    this.notes = const [],
    this.tieToNext = false,
    this.tiedFromPrevious = false,
    this.wholeBarRest = false,
  });

  /// Sixteenths from the start of the bar.
  final int start;

  /// Sixteenths. Always one of [kWritableLengths], except for a
  /// [wholeBarRest], which lasts the bar whatever its length.
  final int length;

  /// Low to high. Empty for a rest.
  final List<ScoreNote> notes;

  /// The same notes carry on into the next token (which may be in the next
  /// bar): draw a tie.
  final bool tieToNext;
  final bool tiedFromPrevious;

  /// A bar with nothing in it is written as one centred whole rest.
  final bool wholeBarRest;

  bool get isRest => notes.isEmpty;
  bool get dotted => length == 3 || length == 6 || length == 12;
  int get end => start + length;
}

class ScoreBar {
  const ScoreBar(this.tokens);

  final List<ScoreToken> tokens;
}

class ScoreStaff {
  const ScoreStaff({required this.clef, required this.bars});

  final Clef clef;
  final List<ScoreBar> bars;
}

sealed class ScoreResult {
  const ScoreResult();
}

class Score extends ScoreResult {
  const Score({
    required this.staves,
    required this.beatsPerBar,
    required this.beatUnit,
    required this.barLength,
    required this.fifths,
    required this.rounded,
    required this.shortened,
  });

  /// One staff, or two (treble over bass) for music in two parts.
  final List<ScoreStaff> staves;
  final int beatsPerBar;
  final int beatUnit;

  /// Sixteenths in a bar.
  final int barLength;

  /// Key signature: sharps if positive, flats if negative.
  final int fifths;

  /// Some note was not on the sixteenth-note grid and was moved to it.
  final bool rounded;

  /// Some note ran slightly into the next and was written shorter.
  final bool shortened;

  int get barCount => staves.first.bars.length;
}

/// The piece can't be written by these rules. [reason] is a sentence for
/// the user: better than a score that is wrong.
class Unscorable extends ScoreResult {
  const Unscorable(this.reason);

  final String reason;
}

/// Sharps or flats in the key signature for a key: -7..7. [keyRoot] is a
/// pitch class and [scale] one of the ids in `theory.dart`; with either
/// missing, or a scale with no key signature, the answer is 0.
int keySignatureFifths(int? keyRoot, String? scale) {
  if (keyRoot == null || scale == null) return 0;
  // Semitones from the scale's root up to the major key with the same notes.
  const toMajor = {
    'major': 0,
    'majorPentatonic': 0,
    'minor': 3,
    'harmonicMinor': 3,
    'melodicMinor': 3,
    'minorPentatonic': 3,
    'blues': 3,
    'dorian': 10,
    'phrygian': 8,
    'lydian': 7,
    'mixolydian': 5,
  };
  final offset = toMajor[scale];
  if (offset == null) return 0;
  const fifthsOfMajor = [0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5];
  return fifthsOfMajor[(keyRoot + offset) % 12];
}

/// The key signature that fits [notes] best, for a piece with no key set:
/// the one that leaves the fewest notes needing a sign. Among equals, the
/// one with fewer sharps or flats wins, and sharps win over flats. It names
/// no key: A minor and C major get the same answer.
int fitKeySignature(Iterable<Note> notes) {
  final counts = List.filled(12, 0);
  for (final n in notes) {
    counts[n.pitch % 12]++;
  }
  var best = 0, bestMisses = -1;
  for (final fifths in const [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6]) {
    final key = keySignatureAlterations(fifths);
    final inKey = <int>{
      for (var letter = 0; letter < 7; letter++) (_letterPitchClass[letter] + key[letter]) % 12,
    };
    var misses = 0;
    for (var pc = 0; pc < 12; pc++) {
      if (!inKey.contains(pc)) misses += counts[pc];
    }
    if (bestMisses < 0 || misses < bestMisses) {
      best = fifths;
      bestMisses = misses;
    }
  }
  return best;
}

const List<int> _letterPitchClass = [0, 2, 4, 5, 7, 9, 11]; // C D E F G A B
const List<int> _sharpOrder = [3, 0, 4, 1, 5, 2, 6]; // F C G D A E B
const List<int> _flatOrder = [6, 2, 5, 1, 4, 0, 3]; // B E A D G C F

/// What the key signature does to each letter (C..B): 1 sharp, -1 flat.
List<int> keySignatureAlterations(int fifths) {
  final alterations = List.filled(7, 0);
  for (var i = 0; i < fifths.abs() && i < 7; i++) {
    if (fifths > 0) {
      alterations[_sharpOrder[i]] = 1;
    } else {
      alterations[_flatOrder[i]] = -1;
    }
  }
  return alterations;
}

/// The letter-name step and alteration (-1, 0 or 1) to write [pitch] with in
/// a key. Notes of the key take the key's spelling; other white keys are
/// written as naturals; other black keys as sharps in sharp keys and C, and
/// as flats in flat keys.
({int step, int alteration}) spellPitch(int pitch, int fifths) {
  final key = keySignatureAlterations(fifths);
  final pc = pitch % 12;
  int? letter;
  var alteration = 0;
  for (var l = 0; l < 7; l++) {
    if ((_letterPitchClass[l] + key[l]) % 12 == pc) {
      letter = l;
      alteration = key[l];
      break;
    }
  }
  if (letter == null) {
    final natural = _letterPitchClass.indexOf(pc);
    if (natural >= 0) {
      letter = natural;
    } else if (fifths >= 0) {
      letter = _letterPitchClass.indexOf((pc + 11) % 12);
      alteration = 1;
    } else {
      letter = _letterPitchClass.indexOf((pc + 1) % 12);
      alteration = -1;
    }
  }
  // The octave is the letter's, so B sharp stays with the B below it.
  final natural = pitch - alteration;
  final octave = natural ~/ 12 - 1;
  return (step: octave * 7 + letter, alteration: alteration);
}

/// Writes [notes] (times in quarter-note beats) as a score.
///
/// A single line of notes gets one staff in whichever clef suits it. Music
/// in two parts gets a treble and a bass staff, split at middle C. Anything
/// that still has notes overlapping on one staff is [Unscorable].
///
/// The key signature comes from [keyRoot] and [scale]. When the piece has no
/// key, pass [fifths] (see [fitKeySignature]) to choose one anyway; without
/// either there is no key signature and every black key gets a sign.
ScoreResult spellScore(
  List<Note> notes, {
  required int beatsPerBar,
  required int beatUnit,
  int? keyRoot,
  String? scale,
  int? fifths,
}) {
  if (notes.isEmpty) return const Unscorable('There are no notes to write out yet.');
  if (beatsPerBar < 1 || !const [1, 2, 4, 8, 16].contains(beatUnit)) {
    return const Unscorable('This time signature cannot be written out.');
  }
  final barLength = beatsPerBar * 16 ~/ beatUnit;
  final signature = keyRoot != null && scale != null
      ? keySignatureFifths(keyRoot, scale)
      : (fifths ?? 0).clamp(-7, 7);
  final meter = _Meter(barLength: barLength, beatsPerBar: beatsPerBar, beatUnit: beatUnit);

  var rounded = false;
  final all = <_Timed>[];
  for (final n in notes) {
    final start = (n.start * kSixteenthsPerBeat).round();
    var end = (n.end * kSixteenthsPerBeat).round();
    if (end <= start) end = start + 1;
    if ((n.start * kSixteenthsPerBeat - start).abs() > 1e-6 ||
        (n.end * kSixteenthsPerBeat - end).abs() > 1e-6) {
      rounded = true;
    }
    if (start < 0) return const Unscorable('This piece cannot be written out.');
    all.add(_Timed(n.pitch, start, end, n.start, n.end));
  }

  final lowest = all.map((n) => n.pitch).reduce((a, b) => a < b ? a : b);
  final highest = all.map((n) => n.pitch).reduce((a, b) => a > b ? a : b);
  final List<(Clef, _Voice)> parts;
  final whole = _Voice.from(all);
  // One staff if the music is a single line and a clef suits it: treble
  // for G3 and up, bass for F4 and down. A line that wanders a little past
  // both still reads better on one staff than hopping between two, so up
  // to three ledger lines are allowed (down to E3 in treble, up to A4 in
  // bass), in whichever clef needs fewer of them.
  final single = whole == null ? null : _singleStaffClef(all, signature, lowest, highest);
  if (whole != null && single != null) {
    parts = [(single, whole)];
  } else {
    // Two staves. Middle C is the usual place to divide them, but a tune
    // that dips below it, or an accompaniment that reaches above, would put
    // two parts on one staff; so nearby dividing lines are tried too, the
    // closest to middle C first.
    (_Voice, _Voice)? found;
    for (var distance = 0; distance <= 12 && found == null; distance++) {
      for (final split in distance == 0 ? [60] : [60 - distance, 60 + distance]) {
        final upper = _Voice.from([
          for (final n in all)
            if (n.pitch >= split) n,
        ]);
        final lower = _Voice.from([
          for (final n in all)
            if (n.pitch < split) n,
        ]);
        if (upper != null && lower != null && upper.events.isNotEmpty && lower.events.isNotEmpty) {
          found = (upper, lower);
          break;
        }
      }
    }
    if (found == null) {
      return const Unscorable(
        'This piece has notes of different lengths sounding together in the same '
        'hand, which this view cannot write out yet.',
      );
    }
    parts = [(Clef.treble, found.$1), (Clef.bass, found.$2)];
  }

  var lastEnd = 0;
  for (final (_, voice) in parts) {
    if (voice.events.isNotEmpty && voice.events.last.end > lastEnd) {
      lastEnd = voice.events.last.end;
    }
  }
  final barCount = (lastEnd + barLength - 1) ~/ barLength;
  return Score(
    staves: [
      for (final (clef, voice) in parts)
        ScoreStaff(clef: clef, bars: _bars(voice, barCount, meter, signature)),
    ],
    beatsPerBar: beatsPerBar,
    beatUnit: beatUnit,
    barLength: barLength,
    fifths: signature,
    rounded: rounded,
    shortened: parts.any((p) => p.$2.shortened),
  );
}

/// The clef for music that can go on one staff, or null if it is too wide.
Clef? _singleStaffClef(List<_Timed> notes, int fifths, int lowest, int highest) {
  if (lowest >= 55) return Clef.treble;
  if (highest <= 65) return Clef.bass;
  final trebleFits = lowest >= 52, bassFits = highest <= 69;
  if (!trebleFits && !bassFits) return null;
  if (trebleFits != bassFits) return trebleFits ? Clef.treble : Clef.bass;
  var treble = 0, bass = 0;
  for (final n in notes) {
    final step = spellPitch(n.pitch, fifths).step;
    treble += _ledgerLines(Clef.treble, step);
    bass += _ledgerLines(Clef.bass, step);
  }
  return bass < treble ? Clef.bass : Clef.treble;
}

/// How many ledger lines a note on [step] needs.
int _ledgerLines(Clef clef, int step) {
  // Bottom and top lines: E4 and F5, or G2 and A3.
  final bottom = clef == Clef.treble ? 30 : 18;
  final top = bottom + 8;
  if (step < bottom) return (bottom - step) ~/ 2;
  if (step > top) return (step - top) ~/ 2;
  return 0;
}

class _Timed {
  _Timed(this.pitch, this.start, this.end, this.rawStart, this.rawEnd);

  final int pitch;
  final int start;
  final int end;
  final double rawStart;
  final double rawEnd;
}

class _Event {
  _Event(this.start, this.end, this.pitches);

  final int start;
  int end;
  final List<int> pitches;
}

/// A line of notes and chords where nothing overlaps: what one staff with
/// one voice can hold.
class _Voice {
  _Voice(this.events, this.shortened);

  final List<_Event> events;
  final bool shortened;

  /// Null if [notes] can't be one voice: a chord whose notes have different
  /// lengths, or a note still sounding well after the next one starts.
  /// Overlaps of less than a sixteenth are legato playing, and are trimmed.
  static _Voice? from(List<_Timed> notes) {
    const tolerance = 1 / kSixteenthsPerBeat - 1e-9;
    final sorted = [...notes]
      ..sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
    final events = <_Event>[];
    final rawEnds = <double>[]; // latest raw end of each event
    var shortened = false;
    var i = 0;
    while (i < sorted.length) {
      var j = i;
      var end = sorted[i].end;
      var rawLow = sorted[i].rawEnd, rawHigh = sorted[i].rawEnd;
      final pitches = <int>[];
      while (j < sorted.length && sorted[j].start == sorted[i].start) {
        final n = sorted[j];
        if (!pitches.contains(n.pitch)) pitches.add(n.pitch);
        if (n.end < end) end = n.end;
        if (n.rawEnd < rawLow) rawLow = n.rawEnd;
        if (n.rawEnd > rawHigh) rawHigh = n.rawEnd;
        j++;
      }
      if (rawHigh - rawLow > tolerance) return null;
      if (events.isNotEmpty) {
        final before = events.last;
        final rawStart = sorted
            .sublist(i, j)
            .map((n) => n.rawStart)
            .reduce((a, b) => a < b ? a : b);
        if (rawEnds.last - rawStart > tolerance) return null;
        if (before.end > sorted[i].start) {
          before.end = sorted[i].start;
          shortened = true;
        }
      }
      events.add(_Event(sorted[i].start, end, pitches));
      rawEnds.add(rawHigh);
      i = j;
    }
    return _Voice(events, shortened);
  }
}

class _Meter {
  _Meter({required this.barLength, required int beatsPerBar, required int beatUnit})
    : compound = (beatUnit == 8 || beatUnit == 16) && beatsPerBar % 3 == 0 && beatsPerBar >= 6,
      group = 3 * 16 ~/ beatUnit;

  final int barLength;

  /// 6/8, 9/8, 12/8: beats are dotted, in groups of three.
  final bool compound;

  /// Sixteenths in one dotted beat of a compound meter.
  final int group;

  /// Whether a symbol lasting [length] may start [at] this many sixteenths
  /// into the bar. The rules keep the beat visible: a value may sit across
  /// a stronger beat only as plain syncopation, when it is [exact], the
  /// whole of what is left of the note in this bar (eighth, quarter, eighth).
  /// A note that carries on past that point is broken at the beat instead.
  bool allows(int at, int length, {required bool exact, required bool rest}) {
    if (length == 1) return true;
    if (compound) {
      final g = at % group;
      // Only the rules for an eighth-note beat (group of 6) are spelled out;
      // other compound meters fall back to sixteenths and eighths.
      if (group != 6) return length == 2 && at.isEven && g + 2 <= group;
      return switch (length) {
        12 => g == 0 && !rest,
        6 => g == 0,
        4 => g == 0 || (g == 2 && !rest),
        3 => !rest && (g == 0 || g == 3),
        2 => g.isEven || (!rest && exact && (g == 1 || g == 3)),
        _ => false,
      };
    }
    if (rest) {
      // Rests are never dotted or syncopated here: plain values on their
      // own beat, which is always right.
      return switch (length) {
        16 => at % 16 == 0,
        8 => at % 8 == 0,
        4 => at % 4 == 0,
        2 => at.isEven,
        _ => false,
      };
    }
    return switch (length) {
      16 => at % 16 == 0,
      12 => at % 16 == 0 || (exact && at % 4 == 0),
      8 => at % 8 == 0 || (exact && at % 4 == 0),
      6 => at % 8 == 0 || (exact && at % 4 == 0),
      4 => at % 4 == 0 || (exact && at.isEven),
      3 => at % 4 == 0 || (exact && at % 4 == 1),
      2 => at.isEven || (exact && at % 4 == 1),
      _ => false,
    };
  }

  /// Splits [from, to) within one bar into writable lengths.
  List<int> split(int from, int to, {required bool rest}) {
    final out = <int>[];
    var at = from;
    while (at < to) {
      final left = to - at;
      final length = kWritableLengths.firstWhere(
        (l) => l <= left && allows(at, l, exact: l == left, rest: rest),
      );
      out.add(length);
      at += length;
    }
    return out;
  }
}

List<ScoreBar> _bars(_Voice voice, int barCount, _Meter meter, int fifths) {
  final barLength = meter.barLength;
  final bars = [for (var i = 0; i < barCount; i++) <ScoreToken>[]];
  final key = keySignatureAlterations(fifths);
  // Alterations in force in each bar, by step: an accidental lasts the bar.
  final inForce = [for (var i = 0; i < barCount; i++) <int, int>{}];

  void rest(int from, int to) {
    var at = from;
    while (at < to) {
      final bar = at ~/ barLength;
      final barStart = bar * barLength;
      final stop = to < barStart + barLength ? to : barStart + barLength;
      if (at == barStart && stop == barStart + barLength) {
        bars[bar].add(ScoreToken(start: 0, length: barLength, wholeBarRest: true));
      } else {
        var p = at - barStart;
        for (final length in meter.split(p, stop - barStart, rest: true)) {
          bars[bar].add(ScoreToken(start: p, length: length));
          p += length;
        }
      }
      at = stop;
    }
  }

  void sound(_Event e) {
    var at = e.start;
    var first = true;
    while (at < e.end) {
      final bar = at ~/ barLength;
      final barStart = bar * barLength;
      final stop = e.end < barStart + barLength ? e.end : barStart + barLength;
      var p = at - barStart;
      for (final length in meter.split(p, stop - barStart, rest: false)) {
        final notes = <ScoreNote>[];
        for (final pitch in e.pitches) {
          final spelled = spellPitch(pitch, fifths);
          Accidental? sign;
          // A tie carries its accidental; only a fresh note states one.
          if (first) {
            final current = inForce[bar][spelled.step] ?? key[spelled.step % 7];
            if (current != spelled.alteration) {
              sign = switch (spelled.alteration) {
                1 => Accidental.sharp,
                -1 => Accidental.flat,
                _ => Accidental.natural,
              };
              inForce[bar][spelled.step] = spelled.alteration;
            }
          }
          notes.add(ScoreNote(pitch: pitch, step: spelled.step, accidental: sign));
        }
        final last = at + length >= e.end;
        bars[bar].add(
          ScoreToken(
            start: p,
            length: length,
            notes: notes,
            tieToNext: !last,
            tiedFromPrevious: !first,
          ),
        );
        first = false;
        p += length;
        at += length;
      }
    }
  }

  var cursor = 0;
  for (final e in voice.events) {
    if (e.start > cursor) rest(cursor, e.start);
    sound(e);
    cursor = e.end;
  }
  final total = barCount * barLength;
  if (cursor < total) rest(cursor, total);
  return [for (final tokens in bars) ScoreBar(tokens)];
}
