import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/transport.dart';
import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/music/pitch.dart';
import '../../core/music/tempo.dart';
import '../../core/music/theory.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/playback_tracker.dart';
import 'chord_insert.dart';
import 'keyboard_dock.dart';

/// Chords and scales helper: pick a key, see and hear its scale and the
/// chords built on it, and try them on a keyboard with the scale marked.
///
/// Opened with [compositionId], the key is saved to that composition and
/// each chord can be inserted at its end. Opened on its own, a chord can be
/// inserted into any composition, or a new one.
class TheoryScreen extends ConsumerStatefulWidget {
  const TheoryScreen({super.key, this.compositionId});

  /// The composition chords are inserted into and whose key is set, if any.
  final String? compositionId;

  @override
  ConsumerState<TheoryScreen> createState() => _TheoryScreenState();
}

class _TheoryScreenState extends ConsumerState<TheoryScreen> with SingleTickerProviderStateMixin {
  static const _scaleId = 'theory-scale';
  static const _chordId = 'theory-chord';

  /// The keyboard runs from C3 to C6; scales and chords sit from C4 up.
  static const _lowPitch = 48;
  static const _highPitch = 84;
  static const _flashTime = Duration(seconds: 1);

  late final Transport _transport;
  late final AudioEngine _engine;
  late final CompositionRepository _repository;
  late final PlaybackTracker _scaleTracker;

  /// Keys lit on the keyboard: the chord just tapped, or the scale as it
  /// plays.
  final ValueNotifier<Set<int>> _highlights = ValueNotifier(const {});
  final Map<int, int> _voices = {};
  Timer? _flash;

  int _root = 0;
  ScaleType _scale = ScaleType.major;
  bool _sevenths = false;

  /// False until the composition (if any) has loaded and set the key.
  bool _seeded = false;

  /// The last database change started here. Each change reads a composition,
  /// alters it and writes it back, so they run one after another: a key
  /// change and a chord insert must not overwrite each other.
  Future<void> _lastWrite = Future.value();

  @override
  void initState() {
    super.initState();
    _transport = ref.read(transportProvider);
    _engine = ref.read(audioEngineProvider);
    _repository = ref.read(compositionRepositoryProvider);
    _scaleTracker = PlaybackTracker(transport: _transport, vsync: this, playId: _scaleId);
    _scaleTracker.sounding.addListener(_followScale);
    _seeded = widget.compositionId == null;
  }

  @override
  void dispose() {
    _flash?.cancel();
    _scaleTracker.sounding.removeListener(_followScale);
    _scaleTracker.dispose();
    // Normally already stopped when the route popped; this covers the screen
    // being removed any other way.
    _stopPlayback();
    _highlights.dispose();
    super.dispose();
  }

  bool get _playing => _transport.isPlayingId(_scaleId) || _transport.isPlayingId(_chordId);

  void _stopPlayback() {
    if (_playing) _transport.stop();
  }

  /// The instrument to play with: the composition's, else the default.
  Instrument get _instrument {
    final id = widget.compositionId;
    final composition = id == null ? null : ref.read(compositionProvider(id)).value;
    return composition?.instrument ?? ref.read(settingsProvider).defaultInstrument;
  }

  /// Runs [change] after every change queued before it has finished.
  Future<void> _inTurn(Future<void> Function() change) {
    final done = _lastWrite.then((_) => change());
    _lastWrite = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Lights each key of the scale as it sounds, unless a chord is showing.
  void _followScale() {
    if (_flash == null) _highlights.value = _scaleTracker.sounding.value;
  }

  void _seed(Composition composition) {
    final root = composition.keyRoot;
    if (root != null) _root = root % 12;
    if (composition.scale != null) _scale = ScaleType.byId(composition.scale);
    _seeded = true;
  }

  /// Whether this key is written with flats, so its notes and chords are
  /// named Eb and Bb rather than D# and A#.
  bool get _flats => keyUsesFlats(_root, _scale);

  void _setKey({int? root, ScaleType? scale}) {
    final nextRoot = root ?? _root, nextScale = scale ?? _scale;
    if (nextRoot == _root && nextScale == _scale) return;
    // What is playing belongs to the old key.
    if (_transport.isPlayingId(_scaleId)) _transport.stop();
    setState(() {
      _root = nextRoot;
      _scale = nextScale;
    });
    unawaited(_saveKey(nextRoot, nextScale));
  }

  Future<void> _saveKey(int root, ScaleType scale) async {
    final id = widget.compositionId;
    if (id == null) return;
    try {
      await _inTurn(() async {
        // Read the row again so nothing else about it is overwritten.
        final current = await _repository.get(id);
        if (current == null) return;
        await _repository.save(current.copyWith(keyRoot: root, scale: scale.id));
      });
    } catch (_) {
      if (mounted) showSnack(context, 'Could not save the key.');
    }
  }

  void _toggleScale() {
    if (_transport.isPlayingId(_scaleId)) {
      _transport.stop();
      return;
    }
    _flash?.cancel();
    _flash = null;
    _highlights.value = const {};
    final base = 60 + _root;
    final steps = [..._scale.intervals, 12];
    unawaited(
      _transport.play(
        id: _scaleId,
        notes: [
          for (final (i, step) in steps.indexed)
            Note(pitch: base + step, start: i * 0.5, duration: 0.5),
        ],
        bpm: 112,
        instrument: _instrument,
      ),
    );
  }

  /// Plays [chord] and lights its keys for about a second.
  void _playChord(Chord chord) {
    final notes = chord.notes(start: 0, duration: 2);
    unawaited(_transport.play(id: _chordId, notes: notes, bpm: 120, instrument: _instrument));
    _flash?.cancel();
    _highlights.value = {for (final n in notes) n.pitch};
    _flash = Timer(_flashTime, () {
      _flash = null;
      _highlights.value = const {};
    });
  }

  void _noteOn(int pitch, int velocity) {
    _voices[pitch] = _engine.noteOn(pitch, velocity: velocity);
  }

  void _noteOff(int pitch) {
    final voice = _voices.remove(pitch);
    if (voice != null) _engine.noteOff(voice);
  }

  /// Appends [chord] to the composition [id] and offers to undo it.
  Future<void> _insert(Chord chord, String id, ScaffoldMessengerState messenger) async {
    try {
      Composition? current;
      await _inTurn(() async {
        // Read the row again: two quick inserts must both land.
        current = await _repository.get(id);
        final found = current;
        if (found == null) return;
        await _repository.save(
          found.copyWith(notes: [...found.notes, ...chordNotesFor(found, chord)]),
        );
      });
      final before = current;
      if (before == null) {
        _say(messenger, 'That composition no longer exists.');
        return;
      }
      _say(
        messenger,
        'Added ${chord.symbolIn(flats: _flats)} to ${before.title}',
        undone: 'Removed ${chord.symbolIn(flats: _flats)} from ${before.title}',
        undo: () => _inTurn(() async {
          final latest = await _repository.get(id);
          if (latest != null) await _repository.save(latest.copyWith(notes: before.notes));
        }),
      );
    } catch (_) {
      _say(messenger, 'Could not add ${chord.symbolIn(flats: _flats)}.');
    }
  }

  /// Starts a new composition in the current key with [chord] as its first
  /// bar. Undo deletes it again.
  Future<void> _insertIntoNew(Chord chord, ScaffoldMessengerState messenger) async {
    final settings = ref.read(settingsProvider);
    final root = _root, scale = _scale;
    try {
      late final Composition created;
      await _inTurn(() async {
        created = await _repository.create(
          bpm: settings.defaultBpm,
          instrument: settings.defaultInstrument,
        );
        await _repository.save(
          created.copyWith(keyRoot: root, scale: scale.id, notes: chordNotesFor(created, chord)),
        );
      });
      _say(
        messenger,
        'Started ${created.title} with ${chord.symbolIn(flats: _flats)}',
        undone: 'Deleted ${created.title}',
        undo: () => _inTurn(() => _repository.delete(created.id)),
      );
    } catch (_) {
      _say(messenger, 'Could not create a composition.');
    }
  }

  /// Asks which composition [chord] should go into, then inserts it.
  Future<void> _insertInto(Chord chord) async {
    final messenger = ScaffoldMessenger.of(context);
    final target = await showModalBottomSheet<_InsertTarget>(
      context: context,
      builder: (context) => _CompositionPicker(chord: chord, flats: _flats),
    );
    if (target == null || !mounted) return;
    final id = target.compositionId;
    if (id == null) {
      await _insertIntoNew(chord, messenger);
    } else {
      await _insert(chord, id, messenger);
    }
  }

  /// Shows [message], with an Undo action when [undo] is given.
  ///
  /// Built here rather than with `showSnack` because a snackbar that has an
  /// action stays up until dismissed unless told not to.
  void _say(
    ScaffoldMessengerState messenger,
    String message, {
    Future<void> Function()? undo,
    String? undone,
  }) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 6),
          persist: false,
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  onPressed: () async {
                    try {
                      await undo();
                      if (undone != null) _say(messenger, undone);
                    } catch (_) {
                      _say(messenger, 'Could not undo that.');
                    }
                  },
                ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.compositionId;
    final loaded = id == null ? null : ref.watch(compositionProvider(id));
    final composition = loaded?.value;
    if (composition != null && !_seeded) _seed(composition);

    final ready = _seeded && (id == null || composition != null);
    final Widget body;
    if (ready) {
      body = _content(context, composition);
    } else if (loaded != null && loaded.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = const EmptyState(
        icon: Icons.music_off_rounded,
        title: 'Composition not found',
        message: 'It may have been deleted. Go back and open chords and scales from another one.',
      );
    }

    return PopScope(
      // Stop playback as the screen is left, while the tree can still
      // rebuild in response.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _stopPlayback();
      },
      child: Scaffold(
        appBar: AppBar(
          title: composition == null
              ? const Text('Chords and scales')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Chords and scales'),
                    Text(
                      composition.title,
                      style: context.serif(14, color: context.colors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
        ),
        body: SafeArea(child: body),
      ),
    );
  }

  Widget _content(BuildContext context, Composition? composition) {
    final c = context.colors;
    final keyWidth = ref.watch(settingsProvider.select((s) => s.keyWidth));
    final short = MediaQuery.sizeOf(context).height < 520;
    final chords = diatonicChords(_root, _scale, sevenths: _sevenths);
    final flats = _flats;
    final noteNames = [for (final i in _scale.intervals) pitchClassName(_root + i, flats: flats)];
    final messenger = ScaffoldMessenger.of(context);

    const inset = EdgeInsets.symmetric(horizontal: 20);
    final list = ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        if (composition != null)
          Padding(
            padding: inset.copyWith(bottom: 14),
            child: _SavedToLine(title: composition.title),
          ),
        Padding(
          padding: inset,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  initialValue: _root,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Key'),
                  dropdownColor: c.elevated,
                  items: [
                    for (var root = 0; root < 12; root++)
                      DropdownMenuItem(
                        value: root,
                        // Each root spelled as its own key is written.
                        child: Text(
                          pitchClassName(root, flats: keyUsesFlats(root, _scale)),
                          semanticsLabel: pitchClassSpoken(root, flats: keyUsesFlats(root, _scale)),
                        ),
                      ),
                  ],
                  onChanged: (root) {
                    if (root != null) _setKey(root: root);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<ScaleType>(
                  initialValue: _scale,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Scale'),
                  dropdownColor: c.elevated,
                  items: [
                    for (final scale in ScaleType.all)
                      DropdownMenuItem(
                        value: scale,
                        child: Text(scale.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (scale) {
                    if (scale != null) _setKey(scale: scale);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Padding(
          padding: inset,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      label: keySpoken(_root, _scale),
                      excludeSemantics: true,
                      child: Text(keyName(_root, _scale), style: context.serif(24)),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      container: true,
                      label:
                          'Notes: ${[for (final i in _scale.intervals) pitchClassSpoken(_root + i, flats: flats)].join(', ')}',
                      excludeSemantics: true,
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          for (final (i, name) in noteNames.indexed)
                            Text(
                              name,
                              style: context.text.titleMedium!.copyWith(
                                color: i == 0 ? c.primaryText : c.text,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ListenableBuilder(
                listenable: _transport,
                builder: (context, _) {
                  final playing = _transport.isPlayingId(_scaleId);
                  return RoundButton(
                    icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    label: playing ? 'Stop the scale' : 'Play scale',
                    onPressed: _toggleScale,
                    size: 52,
                    // Coral while the scale is sounding.
                    background: playing ? c.accent : null,
                    foreground: playing ? c.onAccent : null,
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        if (chords.isEmpty) ...[
          const Padding(padding: inset, child: SectionLabel('Chords')),
          Padding(
            padding: inset,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.info_outline_rounded, size: 18, color: c.textMuted),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${_scale.name} has ${_scale.intervals.length} notes, so it has no '
                    'set of chords built on each degree. Choose a seven-note scale, such '
                    'as major or natural minor, to see its chords.',
                    style: context.text.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Padding(
            padding: inset,
            child: SectionLabel(
              'Chords',
              trailing: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Triads')),
                  ButtonSegment(value: true, label: Text('Sevenths')),
                ],
                selected: {_sevenths},
                onSelectionChanged: (selection) => setState(() => _sevenths = selection.first),
              ),
            ),
          ),
          for (final chord in chords)
            _ChordRow(
              chord: chord,
              flats: flats,
              onPlay: () => _playChord(chord),
              insertLabel: composition == null ? 'Insert into…' : 'Insert',
              insertSemantics: composition == null
                  ? 'Insert ${chordSpoken(chord, flats: flats)} into a composition'
                  : 'Insert ${chordSpoken(chord, flats: flats)} into ${composition.title}',
              onInsert: composition == null
                  ? () => _insertInto(chord)
                  : () => _insert(chord, composition.id, messenger),
            ),
        ],
      ],
    );

    return Column(
      children: [
        Expanded(child: ContentWidth(child: list)),
        KeyboardDock(
          lowPitch: _lowPitch,
          highPitch: _highPitch,
          keyWidth: keyWidth,
          height: short ? 104 : 168,
          compact: short,
          focusLow: 60,
          focusHigh: 71,
          onNoteOn: _noteOn,
          onNoteOff: _noteOff,
          highlights: _highlights,
          scaleRoot: _root,
          scalePitchClasses: _scale.pitchClasses(_root),
        ),
      ],
    );
  }
}

/// Says which composition the key and inserted chords go to.
class _SavedToLine extends StatelessWidget {
  const _SavedToLine({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.save_outlined, size: 18, color: c.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'The key and the chords you insert are saved to '),
                TextSpan(
                  text: title,
                  style: context.serif(15, color: c.textSecondary),
                ),
                const TextSpan(text: '.'),
              ],
            ),
            style: context.text.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// One chord of the key: its roman numeral, symbol, quality and notes. Tap
/// the row to hear it; the button on the right inserts it.
class _ChordRow extends StatelessWidget {
  const _ChordRow({
    required this.chord,
    required this.flats,
    required this.onPlay,
    required this.insertLabel,
    required this.insertSemantics,
    required this.onInsert,
  });

  final Chord chord;

  /// Name the notes with flats, as the key is written.
  final bool flats;
  final VoidCallback onPlay;
  final String insertLabel;
  final String insertSemantics;
  final VoidCallback onInsert;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pitches = chord.pitches();
    final degree = chord.degree;
    return ListRow(
      onTap: onPlay,
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
      semanticLabel:
          '${chordSpoken(chord, flats: flats)}'
          '${degree == null ? '' : ', chord ${degree + 1} of the key'}, '
          'notes ${[for (final p in pitches) pitchClassSpoken(p, flats: flats)].join(', ')}. Play',
      child: Row(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 58,
              child: Text(
                chord.roman ?? '',
                style: context.marking(size: 21, color: c.primaryText),
                maxLines: 1,
              ),
            ),
          ),
          Expanded(
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(chord.symbolIn(flats: flats), style: context.text.titleMedium),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(chord.type.name, style: context.text.bodySmall),
                      Text(
                        [for (final p in pitches) pitchClassName(p, flats: flats)].join('  '),
                        style: context.text.labelMedium,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: onInsert,
            child: Text(insertLabel, semanticsLabel: insertSemantics),
          ),
        ],
      ),
    );
  }
}

/// Where a chord should go: an existing composition, or a new one when
/// [compositionId] is null.
class _InsertTarget {
  const _InsertTarget.existing(String this.compositionId);

  const _InsertTarget.create() : compositionId = null;

  final String? compositionId;
}

/// The sheet behind "Insert into…": a new composition, or one of yours.
class _CompositionPicker extends ConsumerWidget {
  const _CompositionPicker({required this.chord, required this.flats});

  final Chord chord;
  final bool flats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final compositions = ref.watch(compositionsProvider);
    final all = compositions.value;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Semantics(
              header: true,
              child: Text(
                'Insert ${chord.symbolIn(flats: flats)} into',
                style: context.text.titleLarge,
                semanticsLabel: 'Insert ${chordSpoken(chord, flats: flats)} into',
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListRow(
                  onTap: () => Navigator.pop(context, const _InsertTarget.create()),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(Icons.add_circle_outline_rounded, color: c.primaryText),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Text('New composition', style: context.text.titleMedium)),
                    ],
                  ),
                ),
                if (all == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Text(
                      'You have no compositions yet. Start a new one with this chord.',
                      style: context.text.bodyMedium,
                    ),
                  )
                else
                  for (final composition in all)
                    ListRow(
                      onTap: () => Navigator.pop(context, _InsertTarget.existing(composition.id)),
                      semanticLabel:
                          '${composition.title}, ${composition.timeSignature}, '
                          '${tempoMarking(composition.bpm)} ${composition.bpm}, '
                          '${_noteCount(composition)}',
                      child: ExcludeSemantics(
                        child: Row(
                          children: [
                            EmojiAvatar(emoji: composition.coverEmoji, size: 40, radius: 12),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    composition.title,
                                    style: context.serif(18),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 3),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 2,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: tempoMarking(composition.bpm),
                                              style: context.marking(size: 14.5),
                                            ),
                                            TextSpan(
                                              text: '  ${composition.bpm}',
                                              style: context.numeral(12.5, color: c.textMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        composition.timeSignature,
                                        style: context.numeral(
                                          12.5,
                                          weight: FontWeight.w500,
                                          color: c.textMuted,
                                        ),
                                      ),
                                      Text(_noteCount(composition), style: context.text.bodySmall),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _noteCount(Composition composition) {
    final count = composition.notes.length;
    return switch (count) {
      0 => 'No notes yet',
      1 => '1 note',
      _ => '$count notes',
    };
  }
}
