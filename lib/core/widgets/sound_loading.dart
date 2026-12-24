import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/audio_engine.dart';
import '../providers.dart';
import '../theme/app_theme.dart';

/// Lays a small notice over a keyboard while its sounds are still loading,
/// or if they could not be loaded, so keys that make no sound explain
/// themselves. Touches pass straight through to the keys.
///
/// Sounds load when the app starts, when the instrument changes, and when
/// the app comes back after long enough in the background for the audio
/// device to have been closed.
class SoundLoadingNotice extends ConsumerWidget {
  const SoundLoadingNotice({super.key, required this.child});

  /// The keyboard.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(audioEngineProvider);
    // If sound could not start at all, the bar at the top of the app says so
    // and offers to try again; a second message here would only compete.
    final deviceProblem = ref.watch(audioProblemProvider) != null;
    return ValueListenableBuilder<InstrumentLoad>(
      valueListenable: engine.loadState,
      child: child,
      builder: (context, load, child) {
        final name = load.instrument.label;
        final message = deviceProblem
            ? null
            : load.loading
            ? 'Loading ${name.toLowerCase()} sounds'
            : load.error != null
            ? '$name sounds could not be loaded'
            : null;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            child!,
            if (message != null)
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: IgnorePointer(
                  child: Center(
                    child: _Notice(message: message, busy: load.loading),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message, required this.busy});

  final String message;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      liveRegion: true,
      label: message,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.outline),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy && !still)
                  SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.primaryText),
                  )
                else
                  Icon(
                    busy ? Icons.hourglass_empty_rounded : Icons.volume_off_rounded,
                    size: 16,
                    color: colors.textMuted,
                  ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    message,
                    style: context.text.labelLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
