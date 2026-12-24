import 'dart:math' as math;

import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/settings/app_settings.dart';

/// The two exercises on the ear-training screen.
enum EarMode {
  intervals('Intervals'),
  notes('Notes');

  const EarMode(this.label);

  /// Shown on the mode switch, and stored as the label of a logged sitting.
  final String label;
}

/// How the two notes of an interval question are played.
enum IntervalPlayback {
  ascending('Ascending', 'Low note, then high note'),
  descending('Descending', 'High note, then low note'),
  together('Together', 'Both notes at once');

  const IntervalPlayback(this.label, this.description);

  final String label;
  final String description;
}

/// The note every Notes question plays first, as a reference: middle C.
const int kReferencePitch = 60;

/// Tempo questions are played at. One beat is 0.75 seconds.
const double kEarQuestionBpm = 80;

/// Interval sizes, in semitones, offered at [level], smallest first.
List<int> intervalsFor(SkillLevel level) => switch (level) {
  SkillLevel.beginner => const [2, 4, 5, 7, 12],
  SkillLevel.intermediate => const [1, 2, 3, 4, 5, 7, 8, 9, 12],
  SkillLevel.advanced => const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
};

/// Pitches a Notes question can ask for at [level], lowest first.
List<int> notePitchesFor(SkillLevel level) => switch (level) {
  SkillLevel.beginner => [
    for (var p = 60; p <= 72; p++)
      if (!isBlackKey(p)) p,
  ],
  SkillLevel.intermediate => [for (var p = 60; p <= 72; p++) p],
  SkillLevel.advanced => [for (var p = 48; p <= 72; p++) p],
};

/// One thing to listen to and identify.
class EarQuestion {
  /// Two notes [semitones] apart, the lower one at [low].
  const EarQuestion.interval({required int low, required int semitones})
    : mode = EarMode.intervals,
      first = low,
      second = low + semitones;

  /// The reference note followed by [target].
  const EarQuestion.note(int target)
    : mode = EarMode.notes,
      first = kReferencePitch,
      second = target;

  final EarMode mode;

  /// Intervals: the lower note. Notes: the reference note.
  final int first;

  /// Intervals: the upper note. Notes: the note to identify.
  final int second;

  /// The right answer: a size in semitones for an interval, a pitch for a
  /// note.
  int get answer => mode == EarMode.intervals ? second - first : second;

  /// What to play, at [kEarQuestionBpm]. [playback] only matters for
  /// intervals; a note question always plays the reference first.
  List<Note> notes([IntervalPlayback playback = IntervalPlayback.ascending]) {
    if (mode == EarMode.notes) {
      return [
        Note(pitch: first, start: 0, duration: 1),
        Note(pitch: second, start: 1.5, duration: 2),
      ];
    }
    return switch (playback) {
      IntervalPlayback.ascending => [
        Note(pitch: first, start: 0, duration: 1),
        Note(pitch: second, start: 1, duration: 2),
      ],
      IntervalPlayback.descending => [
        Note(pitch: second, start: 0, duration: 1),
        Note(pitch: first, start: 1, duration: 2),
      ],
      IntervalPlayback.together => [
        Note(pitch: first, start: 0, duration: 2),
        Note(pitch: second, start: 0, duration: 2),
      ],
    };
  }
}

/// What happened when a question was answered.
class EarResult {
  const EarResult({required this.question, required this.given, required this.newBest});

  final EarQuestion question;

  /// The answer that was chosen, in the same terms as [EarQuestion.answer].
  final int given;

  /// True when this answer took the streak past the best so far.
  final bool newBest;

  bool get correct => given == question.answer;
}

/// One mode's share of a visit to the ear-training screen, for the stats log.
class EarSitting {
  const EarSitting({
    required this.mode,
    required this.startedAt,
    required this.duration,
    required this.answered,
    required this.correct,
  });

  final EarMode mode;

  /// When [mode] was first shown during the visit.
  final DateTime startedAt;

  /// Time spent with [mode] on screen.
  final Duration duration;
  final int answered;
  final int correct;

  /// Share of answers that were right, 0..1.
  double get accuracy => correct / answered;
}

class _ModeState {
  _ModeState(this.best);

  EarQuestion? question;
  EarResult? result;
  int streak = 0;
  int best;
  int answered = 0;
  int correct = 0;
  DateTime? startedAt;
  Duration spent = Duration.zero;
}

/// Ear training without the screen: makes questions, checks answers, keeps a
/// streak for each mode and times how long each mode was used.
class EarTrainer {
  EarTrainer({
    required this.level,
    math.Random? random,
    DateTime Function()? now,
    int bestIntervalStreak = 0,
    int bestNoteStreak = 0,
  }) : _random = random ?? math.Random(),
       _now = now ?? DateTime.now,
       _modes = {
         EarMode.intervals: _ModeState(bestIntervalStreak),
         EarMode.notes: _ModeState(bestNoteStreak),
       };

  /// Decides which intervals and notes are asked.
  final SkillLevel level;
  final math.Random _random;
  final DateTime Function() _now;
  final Map<EarMode, _ModeState> _modes;

  /// Lowest note an interval can start on (E3) and how many semitones above
  /// it the start may be, which keeps the upper note at or below G5.
  static const int _lowestRoot = 52;
  static const int _rootSpan = 16;

  EarMode? _active;
  DateTime? _enteredAt;

  /// Every answer on offer in [mode]: interval sizes or pitches. The right
  /// answer to a question is always one of them.
  List<int> choices(EarMode mode) => switch (mode) {
    EarMode.intervals => intervalsFor(level),
    EarMode.notes => notePitchesFor(level),
  };

  /// The question [mode] is on, or null before the first [next].
  EarQuestion? question(EarMode mode) => _modes[mode]!.question;

  /// How the current question in [mode] was answered, or null if it hasn't
  /// been yet.
  EarResult? result(EarMode mode) => _modes[mode]!.result;

  /// Right answers in a row in [mode].
  int streak(EarMode mode) => _modes[mode]!.streak;

  /// Longest streak in [mode], counting the best carried in from settings.
  int best(EarMode mode) => _modes[mode]!.best;

  /// Moves [mode] on to a new question whose answer differs from the one
  /// before, so the same thing is never asked twice in a row.
  EarQuestion next(EarMode mode) {
    final state = _modes[mode]!;
    final previous = state.question?.answer;
    final pool = [
      for (final choice in choices(mode))
        if (choice != previous) choice,
    ];
    final answer = pool[_random.nextInt(pool.length)];
    final question = switch (mode) {
      EarMode.intervals => EarQuestion.interval(
        low: _lowestRoot + _random.nextInt(_rootSpan),
        semitones: answer,
      ),
      EarMode.notes => EarQuestion.note(answer),
    };
    state
      ..question = question
      ..result = null;
    return question;
  }

  /// Checks [given] against the current question in [mode] and updates the
  /// streak. Only the first answer to a question counts: returns null when
  /// there is no question or it has been answered already.
  EarResult? answer(EarMode mode, int given) {
    final state = _modes[mode]!;
    final question = state.question;
    if (question == null || state.result != null) return null;
    final right = given == question.answer;
    state.answered++;
    if (right) {
      state.correct++;
      state.streak++;
    } else {
      state.streak = 0;
    }
    final newBest = state.streak > state.best;
    if (newBest) state.best = state.streak;
    return state.result = EarResult(question: question, given: given, newBest: newBest);
  }

  /// Marks [mode] as the one on screen: time from now on counts towards it.
  void enter(EarMode mode) {
    _settle();
    _active = mode;
    _modes[mode]!.startedAt ??= _enteredAt;
  }

  /// Adds the time since the last [enter] to the mode that was on screen.
  void _settle() {
    final now = _now();
    final active = _active, since = _enteredAt;
    if (active != null && since != null) {
      _modes[active]!.spent += now.difference(since);
    }
    _enteredAt = now;
  }

  /// Ends the visit. Returns a sitting for each mode in which at least one
  /// question was answered, and clears the visit's counts (streaks stay).
  List<EarSitting> finish() {
    _settle();
    _active = null;
    final sittings = <EarSitting>[];
    for (final MapEntry(key: mode, value: state) in _modes.entries) {
      final startedAt = state.startedAt;
      if (state.answered > 0 && startedAt != null) {
        sittings.add(
          EarSitting(
            mode: mode,
            startedAt: startedAt,
            duration: state.spent,
            answered: state.answered,
            correct: state.correct,
          ),
        );
      }
      state
        ..answered = 0
        ..correct = 0
        ..startedAt = null
        ..spent = Duration.zero;
    }
    return sittings;
  }
}
