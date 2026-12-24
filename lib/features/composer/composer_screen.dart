import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/composition.dart';
import '../../core/music/instrument.dart';
import '../../core/music/pitch.dart';
import '../../core/music/quantize.dart';
import '../../core/music/tempo.dart';
import '../../core/music/theory.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/melody_roll.dart';
import '../../core/widgets/piano_keyboard.dart';
import '../../core/widgets/sound_loading.dart';
import '../../core/widgets/playback_tracker.dart';
import '../instruments/instruments_screen.dart';
import 'composer_controller.dart';

/// The composer studio: a multi-octave piano, record and play with undo and
/// redo, and a live picture of the melody. Lays itself out for portrait,
/// landscape (where the keys get most of the screen) and tablets.
class ComposerScreen extends ConsumerStatefulWidget {
  const ComposerScreen({super.key, required this.compositionId});

  final String compositionId;

  @override
  ConsumerState<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends ConsumerState<ComposerScreen>
    with SingleTickerProviderStateMixin {
  late final PlaybackTracker _tracker;
  ScrollController? _keys;

  String get _id => widget.compositionId;

  ComposerController get _controller => ref.read(composerProvider(_id).notifier);

  @override
  void initState() {
    super.initState();
    _tracker = PlaybackTracker(
      transport: ref.read(transportProvider),
      vsync: this,
      playId: 'composer:$_id',
    );
  }

  @override
  void dispose() {
    _tracker.dispose();
    _keys?.dispose();
    super.dispose();
  }

  /// Keys start centred on middle C.
  ScrollController _keyScroll(double keyWidth, double viewport) {
    return _keys ??= ScrollController(
      initialScrollOffset: (14 * keyWidth - (viewport - 7 * keyWidth) / 2).clamp(
        0.0,
        double.infinity,
      ),
    );
  }

  /// Opens another screen that edits this composition through the database,
  /// then picks up what it changed.
  Future<void> _visit(String route) async {
    _controller.stop();
    await _controller.flush();
    if (!mounted) return;
    await context.push(route);
    if (mounted) await _controller.reload();
  }

  Future<void> _pickInstrument(Composition c) async {
    _controller.stop();
    final picked = await Navigator.of(context).push<Instrument>(
      MaterialPageRoute(builder: (_) => InstrumentsScreen(selected: c.instrument, pickMode: true)),
    );
    if (picked != null) _controller.setInstrument(picked);
  }

  Future<void> _rename(Composition c) async {
    final title = await promptText(
      context,
      title: 'Rename',
      initial: c.title,
      hint: 'Composition title',
    );
    if (title != null && title.isNotEmpty) {
      _controller.updateDetails((c) => c.copyWith(title: title));
    }
  }

  Future<void> _clear() async {
    final ok = await confirm(
      context,
      title: 'Clear all notes?',
      message: 'Every note is removed. You can bring them back with Undo.',
      confirmLabel: 'Clear',
      destructive: true,
    );
    if (ok) _controller.clearNotes();
  }

  void _toggleRecord(ComposerState state) {
    if (state.mode == ComposerMode.recording) {
      final count = _controller.stopRecording();
      showSnack(
        context,
        count == 0 ? 'Nothing recorded' : 'Recorded $count ${count == 1 ? 'note' : 'notes'}',
      );
    } else {
      _controller.startRecording();
    }
  }

  void _togglePlay(ComposerState state) {
    if (state.mode == ComposerMode.idle) {
      if (state.composition!.notes.isEmpty) {
        showSnack(context, 'Record or draw some notes first');
        return;
      }
      unawaited(_controller.play());
    } else {
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(composerProvider(_id));
    final c = state.composition;
    if (state.missing) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.search_off_rounded,
          title: 'Composition not found',
          message: 'It may have been deleted.',
        ),
      );
    }
    if (c == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxHeight < 520;
            return compact ? _landscape(state, c, box) : _portrait(state, c, box);
          },
        ),
      ),
    );
  }

  // ---- layouts ----------------------------------------------------------

  Widget _portrait(ComposerState state, Composition c, BoxConstraints box) {
    final keyboardHeight = (box.maxHeight * 0.3).clamp(170.0, 300.0);
    return Column(
      children: [
        _header(state, c),
        Expanded(
          child: ContentWidth(
            maxWidth: 900,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The melody gets all the room the controls leave.
                  Expanded(child: _roll(state, c, height: double.infinity)),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _chips(c, wrap: false),
                  ),
                  const SizedBox(height: 10),
                  _transport(state, c),
                  const SizedBox(height: 4),
                  _status(state, c),
                ],
              ),
            ),
          ),
        ),
        _keyboard(c, keyboardHeight, box.maxWidth),
      ],
    );
  }

  Widget _landscape(ComposerState state, Composition c, BoxConstraints box) {
    final keyboardHeight = (box.maxHeight * 0.5).clamp(130.0, 260.0);
    final recording = state.mode == ComposerMode.recording;
    return Column(
      children: [
        Row(
          children: [
            const BackButton(),
            Expanded(child: _titleButton(c)),
            IconButton(
              tooltip: 'Edit notes',
              onPressed: recording ? null : _openEditor,
              icon: const Icon(Icons.grid_on_rounded),
            ),
            _transport(state, c, dense: true),
            _menu(c, compact: true),
          ],
        ),
        // Height is scarce sideways: the melody is a strip across the full
        // width, and tempo, instrument, key and quantize live in the menu.
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _roll(state, c, height: double.infinity, editButton: false),
          ),
        ),
        const SizedBox(height: 4),
        _keyboard(c, keyboardHeight, box.maxWidth),
      ],
    );
  }

  void _openEditor() {
    _controller.stop();
    context.push(Routes.pianoRoll(_id));
  }

  Future<void> _pickQuantize() async {
    final current = ref.read(settingsProvider).recordQuantize;
    final grid = await showDialog<QuantizeGrid>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Quantize recordings'),
        children: [
          for (final g in QuantizeGrid.values)
            ListTile(
              title: Text(g == QuantizeGrid.off ? 'No quantize' : g.label),
              selected: g == current,
              trailing: g == current
                  ? const Icon(Icons.check_rounded, semanticLabel: 'Current')
                  : null,
              onTap: () => Navigator.pop(context, g),
            ),
        ],
      ),
    );
    if (grid != null) {
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(recordQuantize: grid));
    }
  }

  // ---- pieces -----------------------------------------------------------

  Widget _header(ComposerState state, Composition c) {
    return Row(
      children: [
        const BackButton(),
        Expanded(child: _titleButton(c)),
        _menu(c),
      ],
    );
  }

  Widget _titleButton(Composition c) {
    return Semantics(
      container: true,
      button: true,
      label: 'Title: ${c.title}. Tap to rename',
      onTap: () => _rename(c),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _rename(c),
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  c.title,
                  style: context.text.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.edit_rounded, size: 16, color: context.colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu(Composition c, {bool compact = false}) {
    final quantize = ref.watch(settingsProvider).recordQuantize;
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) {
        switch (value) {
          case 'tempo':
            _visit(Routes.metronome(compositionId: _id));
          case 'instrument':
            _pickInstrument(c);
          case 'theory':
            _visit(Routes.theory(compositionId: _id));
          case 'quantize':
            _pickQuantize();
          case 'details':
            _visit(Routes.composition(_id));
          case 'export':
            _visit(Routes.export(_id));
          case 'memos':
            _visit(Routes.memos(attachTo: _id));
          case 'clear':
            _clear();
        }
      },
      itemBuilder: (context) => [
        if (compact) ...[
          PopupMenuItem(
            value: 'tempo',
            child: Text('Tempo: ${tempoMarking(c.bpm)} ${c.bpm}, ${c.timeSignature}'),
          ),
          PopupMenuItem(value: 'instrument', child: Text('Instrument: ${c.instrument.label}')),
          const PopupMenuItem(value: 'theory', child: Text('Chords and scales')),
          PopupMenuItem(
            value: 'quantize',
            child: Text(
              quantize == QuantizeGrid.off ? 'Quantize: off' : 'Quantize: ${quantize.label}',
            ),
          ),
          const PopupMenuDivider(),
        ],
        const PopupMenuItem(value: 'details', child: Text('Details and player')),
        const PopupMenuItem(value: 'export', child: Text('Export and share')),
        const PopupMenuItem(value: 'memos', child: Text('Voice memos')),
        PopupMenuItem(
          value: 'clear',
          enabled: c.notes.isNotEmpty,
          child: const Text('Clear all notes'),
        ),
      ],
    );
  }

  Widget _roll(
    ComposerState state,
    Composition c, {
    required double height,
    bool editButton = true,
  }) {
    final colors = context.colors;
    return Stack(
      children: [
        Positioned.fill(
          child: MelodyRoll(
            notes: c.notes,
            playId: 'composer:$_id',
            height: height,
            beatsPerBar: c.barBeats,
            liveNotes: _controller.liveNotes,
            emptyLabel: 'Press record and play, or draw notes in the editor',
          ),
        ),
        if (height.isFinite) SizedBox(height: height),
        if (editButton)
          Positioned(
            right: 8,
            bottom: 8,
            child: FilledButton.tonalIcon(
              onPressed: state.mode == ComposerMode.recording ? null : _openEditor,
              style: FilledButton.styleFrom(
                backgroundColor: colors.elevated.withValues(alpha: 0.92),
                foregroundColor: colors.text,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              icon: const Icon(Icons.grid_on_rounded, size: 18),
              label: const Text('Edit notes'),
            ),
          ),
      ],
    );
  }

  Widget _chips(Composition c, {bool wrap = true}) {
    final settings = ref.watch(settingsProvider);
    final colors = context.colors;
    final key = c.keyRoot == null
        ? 'Chords and scales'
        : '${pitchClassName(c.keyRoot!)} ${ScaleType.byId(c.scale).name.toLowerCase()}';
    final chips = [
      // Tempo as a score marks it: the Italian term, then the number.
      Semantics(
        container: true,
        button: true,
        label:
            'Tempo ${tempoMarking(c.bpm)}, ${c.bpm} beats per minute, time signature '
            '${c.beatsPerBar} over ${c.beatUnit}. Open metronome and tempo',
        onTap: () => _visit(Routes.metronome(compositionId: _id)),
        excludeSemantics: true,
        child: ActionChip(
          onPressed: () => _visit(Routes.metronome(compositionId: _id)),
          label: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: tempoMarking(c.bpm),
                  style: context.marking(size: 15.5, color: colors.text),
                ),
                TextSpan(text: '  ${c.bpm}', style: context.numeral(13.5)),
                TextSpan(
                  text: '   ${c.timeSignature}',
                  style: context.numeral(13.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
      _chip(
        Icons.piano_rounded,
        c.instrument.label,
        'Instrument: ${c.instrument.label}. Change instrument',
        () => _pickInstrument(c),
      ),
      _chip(
        Icons.music_note_rounded,
        key,
        '$key. Open chords and scales',
        () => _visit(Routes.theory(compositionId: _id)),
      ),
      _quantizeChip(settings.recordQuantize),
    ];
    if (wrap) return Wrap(spacing: 8, runSpacing: 8, children: chips);
    return Row(
      children: [
        for (final chip in chips) Padding(padding: const EdgeInsets.only(right: 8), child: chip),
      ],
    );
  }

  Widget _chip(IconData icon, String label, String semantics, VoidCallback onTap) {
    return Semantics(
      container: true,
      button: true,
      label: semantics,
      onTap: onTap,
      excludeSemantics: true,
      child: ActionChip(
        avatar: Icon(icon, size: 18, color: context.colors.primaryText),
        label: Text(label),
        onPressed: onTap,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
  }

  Widget _quantizeChip(QuantizeGrid grid) {
    return PopupMenuButton<QuantizeGrid>(
      tooltip: 'Quantize recordings',
      initialValue: grid,
      onSelected: (g) =>
          ref.read(settingsProvider.notifier).update((s) => s.copyWith(recordQuantize: g)),
      itemBuilder: (context) => [
        for (final g in QuantizeGrid.values)
          PopupMenuItem(value: g, child: Text(g == QuantizeGrid.off ? 'No quantize' : g.label)),
      ],
      child: Chip(
        avatar: Icon(
          Icons.align_horizontal_left_rounded,
          size: 18,
          color: context.colors.primaryText,
        ),
        label: Text(grid == QuantizeGrid.off ? 'Quantize off' : 'Quantize ${grid.label}'),
      ),
    );
  }

  Widget _transport(ComposerState state, Composition c, {bool dense = false}) {
    final colors = context.colors;
    final settings = ref.watch(settingsProvider);
    final recording = state.mode == ComposerMode.recording;
    final playing = state.mode == ComposerMode.playing;
    final big = dense ? 48.0 : 64.0;
    final small = dense ? 48.0 : 54.0;

    final undo = LabeledIconButton(
      icon: Icons.undo_rounded,
      label: 'Undo',
      onPressed: state.canUndo && !recording ? _controller.undo : null,
    );
    final redo = LabeledIconButton(
      icon: Icons.redo_rounded,
      label: 'Redo',
      onPressed: state.canRedo && !recording ? _controller.redo : null,
    );
    final play = RoundButton(
      icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
      label: playing ? 'Stop' : 'Play',
      size: big,
      glow: !dense,
      background: playing ? colors.accent : colors.primary,
      foreground: playing ? colors.onAccent : colors.onPrimary,
      onPressed: recording ? null : () => _togglePlay(state),
    );
    final record = RoundButton(
      icon: recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
      label: recording ? 'Stop recording' : 'Record',
      size: small,
      background: recording ? const Color(0xFFD92D2D) : colors.card,
      // The red dot: lighter on a dark button, deeper on a white one.
      foreground: recording
          ? Colors.white
          : colors.isDark
          ? const Color(0xFFFF6B6B)
          : const Color(0xFFD92D2D),
      border: recording ? null : colors.outline,
      onPressed: playing ? null : () => _toggleRecord(state),
    );
    final countIn = LabeledIconButton(
      icon: Icons.timer_outlined,
      label: 'Count-in',
      active: settings.countIn,
      onPressed: recording
          ? null
          : () =>
                ref.read(settingsProvider.notifier).update((s) => s.copyWith(countIn: !s.countIn)),
    );
    final click = LabeledIconButton(
      icon: Icons.av_timer_rounded,
      label: 'Click',
      active: settings.recordMetronome,
      onPressed: recording
          ? null
          : () => ref
                .read(settingsProvider.notifier)
                .update((s) => s.copyWith(recordMetronome: !s.recordMetronome)),
    );

    if (dense) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Undo',
            onPressed: state.canUndo && !recording ? _controller.undo : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: state.canRedo && !recording ? _controller.redo : null,
            icon: const Icon(Icons.redo_rounded),
          ),
          const SizedBox(width: 4),
          play,
          const SizedBox(width: 8),
          record,
          const SizedBox(width: 4),
        ],
      );
    }
    // The four small buttons share whatever the two round ones leave, so
    // the row holds at any width and text size.
    return Row(
      children: [
        Expanded(child: undo),
        Expanded(child: redo),
        play,
        const SizedBox(width: 14),
        record,
        Expanded(child: countIn),
        Expanded(child: click),
      ],
    );
  }

  Widget _status(ComposerState state, Composition c) {
    final colors = context.colors;
    return ValueListenableBuilder<double?>(
      valueListenable: _tracker.position,
      builder: (context, beat, _) {
        String text;
        Color color = colors.textMuted;
        IconData? icon;
        if (state.mode == ComposerMode.recording) {
          color = colors.danger;
          icon = Icons.fiber_manual_record_rounded;
          if (beat != null && beat < 0) {
            text = 'Count-in: ${(-beat).ceil()}';
          } else {
            text = 'Recording, ${_barBeat(beat ?? 0, c)}';
          }
        } else if (state.mode == ComposerMode.playing) {
          color = colors.primaryText;
          icon = Icons.play_arrow_rounded;
          text = 'Playing, ${_barBeat(beat ?? 0, c)}';
        } else {
          final n = c.notes.length;
          text = n == 0
              ? 'Tap the keys to try the sound'
              : '$n ${n == 1 ? 'note' : 'notes'}, ${c.formattedDuration} long';
        }
        return Semantics(
          liveRegion: state.mode == ComposerMode.idle,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 6)],
              Flexible(
                child: Text(
                  text,
                  style: context.text.labelMedium!.copyWith(color: color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _barBeat(double beat, Composition c) {
    final bar = (beat / c.barBeats).floor() + 1;
    final inBar = (beat % c.barBeats).floor() + 1;
    return 'bar $bar, beat $inBar';
  }

  Widget _keyboard(Composition c, double height, double width) {
    final colors = context.colors;
    final settings = ref.watch(settingsProvider);
    final keyWidth = settings.keyWidth;
    final scroll = _keyScroll(keyWidth, width - 16);
    final scale = c.keyRoot == null ? null : ScaleType.byId(c.scale);
    void resize(double delta) => ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(keyWidth: (s.keyWidth + delta).clamp(36.0, 96.0)));
    return Container(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Smaller keys',
                onPressed: keyWidth > 36 ? () => resize(-6) : null,
                icon: const Icon(Icons.zoom_out_rounded),
              ),
              Expanded(
                child: PianoRangeBar(scrollController: scroll, keyWidth: keyWidth),
              ),
              IconButton(
                tooltip: 'Larger keys',
                onPressed: keyWidth < 96 ? () => resize(6) : null,
                icon: const Icon(Icons.zoom_in_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: height,
            child: SoundLoadingNotice(
              child: PianoKeyboard(
                keyWidth: keyWidth,
                scrollController: scroll,
                onNoteOn: _controller.keyDown,
                onNoteOff: _controller.keyUp,
                highlights: _tracker.sounding,
                scaleRoot: c.keyRoot,
                scalePitchClasses: scale?.pitchClasses(c.keyRoot!),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
