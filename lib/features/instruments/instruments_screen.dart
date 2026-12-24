import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/music/instrument.dart';
import '../../core/music/note.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/piano_keyboard.dart';

/// Instruments and sound: pick one of the three synthesized instruments,
/// set the volume, switch the reverb, and try it on a keyboard.
///
/// Opened from Settings it changes the default instrument; opened from the
/// composer it returns the chosen instrument with `Navigator.pop`.
class InstrumentsScreen extends ConsumerStatefulWidget {
  const InstrumentsScreen({super.key, this.selected, this.pickMode = false});

  /// Instrument to show as selected. Defaults to the settings default.
  final Instrument? selected;

  /// True when choosing for one composition rather than the app default.
  final bool pickMode;

  @override
  ConsumerState<InstrumentsScreen> createState() => _InstrumentsScreenState();
}

class _InstrumentsScreenState extends ConsumerState<InstrumentsScreen> {
  late Instrument _selected;
  final Map<int, int> _voices = {};
  final ScrollController _keys = ScrollController(initialScrollOffset: 14 * 52);

  static const _preview = [
    Note(pitch: 60, start: 0, duration: 0.5),
    Note(pitch: 64, start: 0.5, duration: 0.5),
    Note(pitch: 67, start: 1, duration: 0.5),
    Note(pitch: 72, start: 1.5, duration: 1),
    Note(pitch: 48, start: 2.5, duration: 2, velocity: 84),
    Note(pitch: 60, start: 2.5, duration: 2, velocity: 84),
    Note(pitch: 64, start: 2.5, duration: 2, velocity: 84),
    Note(pitch: 67, start: 2.5, duration: 2, velocity: 84),
  ];

  @override
  void initState() {
    super.initState();
    _selected = widget.selected ?? ref.read(settingsProvider).defaultInstrument;
    WidgetsBinding.instance.addPostFrameCallback((_) => _use(_selected, preview: false));
  }

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  AudioEngine get _engine => ref.read(audioEngineProvider);

  Future<void> _use(Instrument instrument, {bool preview = true}) async {
    setState(() => _selected = instrument);
    if (!widget.pickMode) {
      ref.read(settingsProvider.notifier).update(
        (s) => s.copyWith(defaultInstrument: instrument),
      );
    }
    final transport = ref.read(transportProvider);
    transport.stop();
    try {
      await _engine.useInstrument(instrument);
    } catch (_) {
      if (mounted) showSnack(context, 'Could not load ${instrument.label}.');
      return;
    }
    if (preview && mounted && _selected == instrument) {
      transport.play(id: 'instrument-preview', notes: _preview, bpm: 108);
    }
  }

  void _noteOn(int pitch, int velocity) {
    _voices[pitch] = _engine.noteOn(pitch, velocity: velocity);
  }

  void _noteOff(int pitch) {
    final voice = _voices.remove(pitch);
    if (voice != null) _engine.noteOff(voice);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final c = context.colors;
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final keyboardHeight = landscape ? 150.0 : 190.0;

    final controls = ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        const SectionLabel('Instrument'),
        ValueListenableBuilder<InstrumentLoad>(
          valueListenable: _engine.loadState,
          builder: (context, load, _) => Column(
            children: [
              for (final instrument in Instrument.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _InstrumentCard(
                    instrument: instrument,
                    selected: instrument == _selected,
                    loading: load.loading && load.instrument == instrument,
                    onTap: () => _use(instrument),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const SectionLabel('Sound'),
        MCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.volume_up_rounded, color: c.textSecondary),
                  const SizedBox(width: 12),
                  Text('Volume', style: context.text.titleSmall),
                  Expanded(
                    child: Slider(
                      value: settings.volume,
                      semanticFormatterCallback: (v) => '${(v * 100).round()} percent',
                      label: '${(settings.volume * 100).round()}%',
                      divisions: 20,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .update((s) => s.copyWith(volume: v)),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${(settings.volume * 100).round()}%',
                      style: context.text.labelMedium,
                    ),
                  ),
                ],
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.waves_rounded, color: c.textSecondary),
                title: const Text('Reverb'),
                subtitle: const Text('Adds the sound of a room'),
                value: settings.reverb,
                onChanged: (v) => ref
                    .read(settingsProvider.notifier)
                    .update((s) => s.copyWith(reverb: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'All three instruments are synthesized for Melodia: no recordings of '
          'real instruments are used.',
          style: context.text.bodySmall,
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Instruments and sound'),
        actions: [
          if (widget.pickMode)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _selected),
                child: const Text('Use'),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: ContentWidth(child: controls)),
            Container(
              color: c.card,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                children: [
                  PianoRangeBar(scrollController: _keys, keyWidth: settings.keyWidth),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: keyboardHeight,
                    child: PianoKeyboard(
                      keyWidth: settings.keyWidth,
                      scrollController: _keys,
                      onNoteOn: _noteOn,
                      onNoteOff: _noteOff,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InstrumentCard extends StatelessWidget {
  const _InstrumentCard({
    required this.instrument,
    required this.selected,
    required this.loading,
    required this.onTap,
  });

  final Instrument instrument;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;

  static const _icons = {
    Instrument.piano: Icons.piano_rounded,
    Instrument.epiano: Icons.electric_bolt_rounded,
    Instrument.pad: Icons.blur_on_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      button: true,
      label: '${instrument.label}. ${instrument.description}',
      hint: selected ? 'Selected. Tap to hear it again' : 'Tap to select and hear it',
      excludeSemantics: true,
      child: MCard(
        onTap: onTap,
        borderColor: selected ? c.primaryText : null,
        color: selected ? c.primary.withValues(alpha: c.isDark ? 0.2 : 0.1) : null,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_icons[instrument], color: c.primaryText),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(instrument.label, style: context.text.titleMedium),
                  const SizedBox(height: 2),
                  Text(instrument.description, style: context.text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (loading)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else
              Icon(
                selected ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded,
                color: selected ? c.primaryText : c.textMuted,
              ),
          ],
        ),
      ),
    );
  }
}
