// lib/screens/composer_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../providers/composition_provider.dart';
import '../utils/audio_engine.dart';
import '../utils/theme.dart';
import '../models/models.dart';
import '../widgets/piano_keyboard.dart';
import '../widgets/melody_roll.dart';

enum _RecordState { idle, recording, playing }

class ComposerScreen extends StatefulWidget {
  const ComposerScreen({super.key});

  @override
  State<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends State<ComposerScreen> {
  final _audio = AudioEngine();
  _RecordState _state = _RecordState.idle;
  double _recordBeat = 0;
  Timer? _recordTimer;
  late TextEditingController _titleController;

  @override
  void initState() {
    super.initState();
    _audio.initialize();
    final comp = context.read<CompositionProvider>().activeComposition;
    _titleController = TextEditingController(text: comp?.title ?? 'Untitled');
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _titleController.dispose();
    _audio.stopPlayback();
    super.dispose();
  }

  CompositionProvider get _provider => context.read<CompositionProvider>();
  Composition? get _composition => _provider.activeComposition;
  int get _bpm => _composition?.bpm ?? 120;
  double get _beatDuration => 60.0 / _bpm;

  void _startRecording() {
    setState(() {
      _state = _RecordState.recording;
      _recordBeat = 0;
    });
    _recordTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() => _recordBeat += 0.1 / _beatDuration);
    });
  }

  void _stopRecording() {
    _recordTimer?.cancel();
    setState(() {
      _state = _RecordState.idle;
      _recordBeat = 0;
    });
  }

  void _togglePlayback() {
    final playback = context.read<PlaybackProvider>();
    if (_state == _RecordState.playing) {
      _audio.stopPlayback();
      setState(() => _state = _RecordState.idle);
    } else {
      if (_composition == null || _composition!.notes.isEmpty) {
        _showSnack('Add some notes first!');
        return;
      }
      setState(() => _state = _RecordState.playing);
      _audio.playComposition(_composition!, playback).then((_) {
        if (mounted) setState(() => _state = _RecordState.idle);
      });
    }
  }

  void _onNoteRecorded(NoteEvent event) {
    _provider.addNote(event);
  }

  void _publishComposition() {
    if (_composition == null || _composition!.notes.isEmpty) {
      _showSnack('Add some notes before publishing!');
      return;
    }
    _provider.publishActive();
    showDialog(
      context: context,
      builder: (_) => _PublishSuccessDialog(title: _composition!.title),
    );
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: MelodiaTheme.surfaceElevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<CompositionProvider, PlaybackProvider>(
      builder: (context, provider, playback, _) {
        final comp = provider.activeComposition;
        if (comp == null) return const SizedBox.shrink();

        return Scaffold(
          backgroundColor: MelodiaTheme.surface,
          appBar: _buildAppBar(comp, provider),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Melody roll visualizer
                        _buildSectionLabel('Melody Roll'),
                        const SizedBox(height: 6),
                        MelodyRoll(
                          composition: comp,
                          currentBeat: playback.currentBeat,
                        ).animate().fadeIn(duration: 400.ms),

                        const SizedBox(height: 16),

                        // Controls row
                        _buildControls(comp, provider),

                        const SizedBox(height: 16),

                        // BPM Slider
                        _buildBpmControl(comp, provider),

                        const SizedBox(height: 16),

                        // Stats row
                        _buildStats(comp),

                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),

                // Recording state indicator
                if (_state == _RecordState.recording)
                  _buildRecordingBanner(),

                // Piano keyboard
                _buildKeyboardSection(comp),
              ],
            ),
          ),
        );
      },
    );
  }

  AppBar _buildAppBar(Composition comp, CompositionProvider provider) {
    return AppBar(
      backgroundColor: MelodiaTheme.surface,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded),
        onPressed: () {
          provider.updateActiveTitle(_titleController.text);
          Navigator.pop(context);
        },
      ),
      title: TextField(
        controller: _titleController,
        onChanged: provider.updateActiveTitle,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: MelodiaTheme.textPrimary,
        ),
        decoration: const InputDecoration(
          border: InputBorder.none,
          hintText: 'Composition title',
          hintStyle: TextStyle(color: MelodiaTheme.textMuted),
        ),
        textAlign: TextAlign.center,
      ),
      actions: [
        if (comp.status == CompositionStatus.draft)
          TextButton.icon(
            icon: const Icon(Icons.public_rounded, size: 16),
            label: const Text('Publish'),
            style: TextButton.styleFrom(foregroundColor: MelodiaTheme.accent),
            onPressed: _publishComposition,
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildSectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: MelodiaTheme.textMuted,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _buildControls(Composition comp, CompositionProvider provider) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Undo
        _controlBtn(
          icon: Icons.undo_rounded,
          label: 'Undo',
          onTap: provider.removeLastNote,
          color: MelodiaTheme.textSecondary,
        ),
        const SizedBox(width: 12),

        // Play / Stop
        GestureDetector(
          onTap: _state == _RecordState.recording ? null : _togglePlayback,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: _state == _RecordState.playing
                  ? MelodiaTheme.accent
                  : MelodiaTheme.primary,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: (_state == _RecordState.playing
                      ? MelodiaTheme.accent
                      : MelodiaTheme.primary).withValues(alpha: 0.5),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(
              _state == _RecordState.playing
                  ? Icons.stop_rounded
                  : Icons.play_arrow_rounded,
              color: Colors.white,
              size: 34,
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Record
        GestureDetector(
          onTap: () {
            if (_state == _RecordState.recording) {
              _stopRecording();
            } else if (_state == _RecordState.idle) {
              _startRecording();
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: _state == _RecordState.recording
                  ? Colors.red
                  : MelodiaTheme.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(
                color: _state == _RecordState.recording
                    ? Colors.red
                    : Colors.white24,
              ),
            ),
            child: Icon(
              _state == _RecordState.recording
                  ? Icons.stop_rounded
                  : Icons.fiber_manual_record_rounded,
              color: _state == _RecordState.recording
                  ? Colors.white
                  : Colors.red,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Clear
        _controlBtn(
          icon: Icons.delete_sweep_rounded,
          label: 'Clear',
          onTap: () => _confirmClear(provider),
          color: MelodiaTheme.textSecondary,
        ),
      ],
    );
  }

  Widget _controlBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required Color color,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: MelodiaTheme.surfaceCard,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _buildBpmControl(Composition comp, CompositionProvider provider) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Tempo', style: TextStyle(color: MelodiaTheme.textSecondary, fontSize: 13)),
              Text(
                '${comp.bpm} BPM',
                style: const TextStyle(
                  color: MelodiaTheme.primary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: MelodiaTheme.primary,
              inactiveTrackColor: MelodiaTheme.surfaceElevated,
              thumbColor: MelodiaTheme.primary,
              overlayColor: MelodiaTheme.primary.withValues(alpha: 0.2),
              trackHeight: 3,
            ),
            child: Slider(
              value: comp.bpm.toDouble(),
              min: 40,
              max: 200,
              divisions: 160,
              onChanged: (v) => provider.updateActiveDetails(bpm: v.round()),
            ),
          ),
          // Quick-select presets
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [60, 90, 120, 140, 160].map((bpm) {
              final selected = comp.bpm == bpm;
              return GestureDetector(
                onTap: () => provider.updateActiveDetails(bpm: bpm),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: selected ? MelodiaTheme.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: selected ? MelodiaTheme.primary : Colors.white24,
                    ),
                  ),
                  child: Text(
                    '$bpm',
                    style: TextStyle(
                      color: selected ? Colors.white : MelodiaTheme.textMuted,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildStats(Composition comp) {
    return Row(
      children: [
        _statCard('Notes', '${comp.notes.length}', Icons.music_note_rounded),
        const SizedBox(width: 8),
        _statCard('Duration', comp.formattedDuration, Icons.timer_outlined),
        const SizedBox(width: 8),
        _statCard('Genre', comp.genre, Icons.category_outlined),
      ],
    );
  }

  Widget _statCard(String label, String value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: MelodiaTheme.surfaceCard,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: MelodiaTheme.primary),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: MelodiaTheme.textMuted, fontSize: 9)),
                Text(value, style: const TextStyle(color: MelodiaTheme.textPrimary, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordingBanner() {
    return Container(
      width: double.infinity,
      color: Colors.red.withValues(alpha: 0.15),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
          ).animate(onPlay: (c) => c.repeat()).fade(begin: 0.2, end: 1.0, duration: 600.ms),
          const SizedBox(width: 8),
          const Text(
            'RECORDING — tap keys to record notes',
            style: TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildKeyboardSection(Composition comp) {
    return Container(
      decoration: BoxDecoration(
        color: MelodiaTheme.surfaceCard,
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                const Text('Piano', style: TextStyle(color: MelodiaTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(
                  _state == _RecordState.recording ? 'Recording mode' : 'Preview mode',
                  style: TextStyle(
                    color: _state == _RecordState.recording ? Colors.red : MelodiaTheme.textMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          PianoKeyboard(
            startOctave: 3,
            octaveCount: 2,
            recordMode: _state == _RecordState.recording,
            beatPosition: _recordBeat,
            onNoteRecorded: _onNoteRecorded,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _confirmClear(CompositionProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: MelodiaTheme.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Clear all notes?'),
        content: const Text('This will erase your entire melody. You can\'t undo this.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed == true) provider.clearNotes();
  }
}

class _PublishSuccessDialog extends StatelessWidget {
  final String title;
  const _PublishSuccessDialog({required this.title});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: MelodiaTheme.surfaceCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🎉', style: TextStyle(fontSize: 48)).animate().scale(
            begin: const Offset(0, 0),
            end: const Offset(1, 1),
            duration: 500.ms,
            curve: Curves.elasticOut,
          ),
          const SizedBox(height: 12),
          const Text(
            'Published!',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: MelodiaTheme.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            '"$title" is now live on the Explore feed.',
            style: const TextStyle(color: MelodiaTheme.textSecondary, fontSize: 14),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Awesome!'),
          ),
        ],
      ),
    );
  }
}
