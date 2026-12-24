import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/voice_memos/memo_audio.dart';

class MelodiaApp extends ConsumerStatefulWidget {
  const MelodiaApp({super.key});

  @override
  ConsumerState<MelodiaApp> createState() => _MelodiaAppState();
}

class _MelodiaAppState extends ConsumerState<MelodiaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startAudio();
  }

  /// Opens the audio device and loads an instrument without holding up the
  /// first frame. Also run when the app returns from the background, where
  /// the engine may have closed the device; then it is a no-op if the device
  /// is still open.
  Future<void> _startAudio() async {
    final engine = ref.read(audioEngineProvider);
    final settings = ref.read(settingsProvider);
    engine.masterVolume = settings.volume;
    engine.reverb = settings.reverb;
    try {
      final wasReady = engine.isReady;
      await engine.init();
      if (!wasReady || !_instrumentLoaded) {
        // The first time, the user's default; on return from the background,
        // whichever instrument was in use.
        await engine.useInstrument(
          _instrumentLoaded ? engine.instrument : settings.defaultInstrument,
        );
        _instrumentLoaded = true;
      }
      if (mounted) ref.read(audioProblemProvider.notifier).clear();
    } catch (e) {
      debugPrint('Melodia: audio failed to start: $e');
      if (mounted) {
        ref
            .read(audioProblemProvider.notifier)
            .report('Sound could not start, so Melodia is silent for now.');
      }
    }
  }

  bool _instrumentLoaded = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final engine = ref.read(audioEngineProvider);
    if (state == AppLifecycleState.paused) {
      // Don't keep playing, or hold the audio device open, from the
      // background.
      ref.read(transportProvider).stop();
      ref.read(memoPlayerProvider).stop();
      engine.suspend();
    } else if (state == AppLifecycleState.resumed) {
      engine.resume();
      // Reopens the device if the engine closed it while we were away.
      _startAudio();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.volume), (_, volume) {
      ref.read(audioEngineProvider).masterVolume = volume;
    });
    ref.listen(settingsProvider.select((s) => s.reverb), (_, reverb) {
      ref.read(audioEngineProvider).reverb = reverb;
    });
    final audioProblem = ref.watch(audioProblemProvider);
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final reduceMotion = ref.watch(settingsProvider.select((s) => s.reduceMotion));

    return MaterialApp.router(
      title: 'Melodia',
      debugShowCheckedModeBanner: false,
      // The system "remove animations" setting counts too.
      theme: buildTheme(
        themeMode,
        reduceMotion:
            reduceMotion ||
            WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations,
      ),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Status and navigation bars in the theme's colours on every page,
        // including the tab pages, which have no app bar to set them.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBars(MelodiaColors.of(themeMode)),
          child: MediaQuery(
            // The in-app "Reduce motion" switch works the same way as the
            // system setting: everything reads MediaQuery.disableAnimations.
            data: media.copyWith(disableAnimations: media.disableAnimations || reduceMotion),
            child: audioProblem == null
                ? child!
                : Column(
                    children: [
                      _AudioProblemBar(message: audioProblem, onRetry: _startAudio),
                      // The bar has taken the top inset. The pages are their own
                      // semantic container: they sit on a modal barrier that
                      // would otherwise hide the bar above from screen readers.
                      Expanded(
                        child: Semantics(
                          container: true,
                          explicitChildNodes: true,
                          child: MediaQuery.removePadding(
                            context: context,
                            removeTop: true,
                            child: child!,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// Shown across the top of every screen while the audio device is not
/// available, with a way to try again.
class _AudioProblemBar extends StatelessWidget {
  const _AudioProblemBar({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.elevated,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Icon(Icons.volume_off_rounded, color: c.warning, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(message, style: context.text.bodyMedium!.copyWith(color: c.text)),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    );
  }
}
