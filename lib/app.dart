import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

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

  /// Opens the audio device and loads the default instrument without holding
  /// up the first frame.
  Future<void> _startAudio() async {
    final engine = ref.read(audioEngineProvider);
    final settings = ref.read(settingsProvider);
    engine.masterVolume = settings.volume;
    engine.reverb = settings.reverb;
    try {
      await engine.init();
      await engine.useInstrument(settings.defaultInstrument);
    } catch (e) {
      debugPrint('Melodia: audio failed to start: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Don't keep playing from the background.
    if (state == AppLifecycleState.paused) ref.read(transportProvider).stop();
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
        return MediaQuery(
          // The in-app "Reduce motion" switch works the same way as the
          // system setting: everything reads MediaQuery.disableAnimations.
          data: media.copyWith(disableAnimations: media.disableAnimations || reduceMotion),
          child: child!,
        );
      },
    );
  }
}
