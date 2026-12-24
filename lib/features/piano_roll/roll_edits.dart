import 'dart:math' as math;

import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/music/quantize.dart';

/// The result of an edit in the piano roll: the full note list afterwards,
/// and the notes the edit produced (which become the new selection).
class RollEdit {
  const RollEdit(this.notes, this.changed);

  final List<Note> notes;
  final Set<Note> changed;
}

RollEdit _replace(List<Note> all, Set<Note> targets, Note Function(Note n) change) {
  final out = <Note>[];
  final changed = <Note>{};
  for (final n in all) {
    if (targets.contains(n)) {
      final next = change(n);
      out.add(next);
      changed.add(next);
    } else {
      out.add(n);
    }
  }
  return RollEdit(sortedNotes(out), changed);
}

/// Moves [selection] by [dBeat] beats and [dPitch] semitones. Starts never
/// go below zero and pitches stay inside the sampled range.
RollEdit moveNotes(
  List<Note> all,
  Set<Note> selection, {
  required double dBeat,
  required int dPitch,
}) => _replace(
  all,
  selection,
  (n) => n.copyWith(start: math.max(0, n.start + dBeat), pitch: clampPitch(n.pitch + dPitch)),
);

/// Lengthens or shortens [selection] by [dBeat], never below [minLength].
RollEdit resizeNotes(
  List<Note> all,
  Set<Note> selection,
  double dBeat, {
  required double minLength,
}) =>
    _replace(all, selection, (n) => n.copyWith(duration: math.max(minLength, n.duration + dBeat)));

/// Transposes [targets] by [semitones], folding by octaves to stay in range.
RollEdit transposeSelection(List<Note> all, Set<Note> targets, int semitones) {
  int fold(int pitch) {
    while (pitch > kHighestPitch) {
      pitch -= 12;
    }
    while (pitch < kLowestPitch) {
      pitch += 12;
    }
    return pitch;
  }

  return _replace(all, targets, (n) => n.copyWith(pitch: fold(n.pitch + semitones)));
}

/// Snaps the starts of [targets] to [grid]; other notes are untouched.
RollEdit quantizeSelection(List<Note> all, Set<Note> targets, double grid) {
  final moved = quantizeNotes(all.where(targets.contains), grid);
  final rest = [
    for (final n in all)
      if (!targets.contains(n)) n,
  ];
  return RollEdit(sortedNotes([...rest, ...moved]), moved.toSet());
}

/// Inserts [clipboard] (whose first note starts at beat 0) at beat [at].
RollEdit pasteNotes(List<Note> all, List<Note> clipboard, {required double at}) {
  final pasted = [for (final n in clipboard) n.copyWith(start: n.start + at)];
  return RollEdit(sortedNotes([...all, ...pasted]), pasted.toSet());
}

/// Copies [selection] to just after itself, on the next [grid] line.
RollEdit duplicateNotes(List<Note> all, Set<Note> selection, {required double grid}) {
  if (selection.isEmpty) return RollEdit(all, const {});
  var first = double.infinity, last = 0.0;
  for (final n in selection) {
    first = math.min(first, n.start);
    last = math.max(last, n.end);
  }
  var span = last - first;
  if (grid > 0) span = (span / grid - 1e-9).ceil() * grid;
  final copies = [for (final n in selection) n.copyWith(start: n.start + span)];
  return RollEdit(sortedNotes([...all, ...copies]), copies.toSet());
}
