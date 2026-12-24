// lib/widgets/piano_keyboard.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../utils/theme.dart';
import '../utils/audio_engine.dart';
import '../providers/composition_provider.dart';
import '../models/models.dart';

class PianoKeyboard extends StatefulWidget {
  final int startOctave;
  final int octaveCount;
  final bool recordMode;
  final double beatPosition; // Current recording beat
  final ValueChanged<NoteEvent>? onNoteRecorded;

  const PianoKeyboard({
    super.key,
    this.startOctave = 3,
    this.octaveCount = 2,
    this.recordMode = false,
    this.beatPosition = 0,
    this.onNoteRecorded,
  });

  @override
  State<PianoKeyboard> createState() => _PianoKeyboardState();
}

class _PianoKeyboardState extends State<PianoKeyboard> {
  final Set<String> _pressedKeys = {};
  final _audio = AudioEngine();

  static const List<String> _noteNames = [
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  ];
  static const List<bool> _isBlack = [
    false, true, false, true, false, false, true, false, true, false, true, false
  ];

  void _pressKey(String noteFullName, String noteName, int octave) {
    if (_pressedKeys.contains(noteFullName)) return;
    setState(() => _pressedKeys.add(noteFullName));
    _audio.playNote(noteFullName);

    context.read<PlaybackProvider>().activateNote(noteFullName);

    if (widget.recordMode && widget.onNoteRecorded != null) {
      widget.onNoteRecorded!(NoteEvent(
        note: noteName,
        octave: octave,
        startBeat: widget.beatPosition,
        duration: 0.5,
        velocity: 100,
      ));
    }
  }

  void _releaseKey(String noteFullName) {
    setState(() => _pressedKeys.remove(noteFullName));
    context.read<PlaybackProvider>().deactivateNote(noteFullName);
  }

  @override
  Widget build(BuildContext context) {
    final activeNotes = context.watch<PlaybackProvider>().activeNotes;

    return SizedBox(
      height: 200,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: _buildKeyboard(activeNotes),
        ),
      ),
    );
  }

  Widget _buildKeyboard(Set<String> activeNotes) {
    // Build all octaves
    final List<Widget> allOctaveWidgets = [];
    for (int oct = widget.startOctave; oct < widget.startOctave + widget.octaveCount; oct++) {
      allOctaveWidgets.add(_buildOctave(oct, activeNotes));
    }
    return Row(children: allOctaveWidgets);
  }

  Widget _buildOctave(int octave, Set<String> activeNotes) {
    // White keys row with black keys overlaid
    final List<Widget> whiteKeys = [];
    final List<_BlackKeySpec> blackKeySpecs = [];

    double whiteKeyOffset = 0;
    const double whiteKeyWidth = 52;
    const double blackKeyWidth = 34;

    for (int i = 0; i < 12; i++) {
      final note = _noteNames[i];
      final isBlack = _isBlack[i];
      final fullName = '$note$octave';
      final isActive = activeNotes.contains(fullName) || _pressedKeys.contains(fullName);

      if (!isBlack) {
        whiteKeys.add(_buildWhiteKey(note, octave, fullName, isActive, whiteKeyWidth));
        whiteKeyOffset += whiteKeyWidth;
      } else {
        // Black key offset is centered on the gap between two white keys
        blackKeySpecs.add(_BlackKeySpec(
          note: note,
          octave: octave,
          fullName: fullName,
          isActive: isActive,
          leftOffset: whiteKeyOffset - blackKeyWidth / 2,
          width: blackKeyWidth,
        ));
      }
    }

    final totalWidth = whiteKeyOffset;

    return SizedBox(
      width: totalWidth,
      height: 200,
      child: Stack(
        children: [
          // White keys
          Row(children: whiteKeys),
          // Black keys overlaid
          ...blackKeySpecs.map((spec) => Positioned(
            left: spec.leftOffset,
            top: 0,
            child: _buildBlackKey(spec),
          )),
        ],
      ),
    );
  }

  Widget _buildWhiteKey(String note, int octave, String fullName, bool isActive, double width) {
    return GestureDetector(
      onTapDown: (_) => _pressKey(fullName, note, octave),
      onTapUp: (_) => _releaseKey(fullName),
      onTapCancel: () => _releaseKey(fullName),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width: width - 2,
        height: 200,
        margin: const EdgeInsets.only(right: 2),
        decoration: BoxDecoration(
          color: isActive ? MelodiaTheme.keyPressed : MelodiaTheme.whiteKey,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(6),
          ),
          border: Border.all(
            color: isActive ? MelodiaTheme.primary : Colors.black26,
            width: isActive ? 2 : 1,
          ),
          boxShadow: isActive
              ? [BoxShadow(color: MelodiaTheme.primary.withValues(alpha: 0.5), blurRadius: 12, spreadRadius: 2)]
              : [const BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 2))],
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              note,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isActive ? Colors.white : Colors.black54,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBlackKey(_BlackKeySpec spec) {
    return GestureDetector(
      onTapDown: (_) => _pressKey(spec.fullName, spec.note, spec.octave),
      onTapUp: (_) => _releaseKey(spec.fullName),
      onTapCancel: () => _releaseKey(spec.fullName),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width: spec.width,
        height: 130,
        decoration: BoxDecoration(
          color: spec.isActive ? MelodiaTheme.keyPressedBlack : MelodiaTheme.blackKey,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(5),
            bottomRight: Radius.circular(5),
          ),
          border: spec.isActive
              ? Border.all(color: MelodiaTheme.primary, width: 2)
              : null,
          boxShadow: spec.isActive
              ? [BoxShadow(color: MelodiaTheme.primary.withValues(alpha: 0.6), blurRadius: 10, spreadRadius: 1)]
              : [const BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 3))],
        ),
      ),
    );
  }
}

class _BlackKeySpec {
  final String note, octave_str, fullName;
  final int octave;
  final bool isActive;
  final double leftOffset, width;

  _BlackKeySpec({
    required this.note,
    required this.octave,
    required this.fullName,
    required this.isActive,
    required this.leftOffset,
    required this.width,
  }) : octave_str = octave.toString();
}
