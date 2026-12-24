import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'permission_gateway.dart';

/// First-run setup in three short pages: skill level, favourite genres, and
/// the microphone permission explained before it is asked for. Finishing or
/// skipping saves the choices and opens the library.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

/// What the microphone page currently knows.
enum _MicState { undecided, asking, granted, denied, blocked, unavailable }

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _pageCount = 3;

  final PageController _pages = PageController();
  int _page = 0;
  late SkillLevel _level;
  late Set<String> _genres;
  _MicState _mic = _MicState.undecided;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _level = settings.skillLevel;
    _genres = settings.favouriteGenres.toSet();
    _checkMicrophone();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// If the microphone is already allowed (a reinstall, or a second run of
  /// onboarding) there is nothing to ask.
  Future<void> _checkMicrophone() async {
    try {
      final status = await ref.read(permissionGatewayProvider).microphoneStatus();
      if (!mounted || _mic != _MicState.undecided) return;
      if (status == MicPermission.granted) setState(() => _mic = _MicState.granted);
    } catch (_) {
      // Not being able to check changes nothing: the page still offers to ask.
    }
  }

  Future<void> _askMicrophone() async {
    setState(() => _mic = _MicState.asking);
    _MicState next;
    try {
      next = switch (await ref.read(permissionGatewayProvider).requestMicrophone()) {
        MicPermission.granted => _MicState.granted,
        MicPermission.denied => _MicState.denied,
        MicPermission.permanentlyDenied => _MicState.blocked,
      };
    } catch (_) {
      next = _MicState.unavailable;
    }
    if (mounted) setState(() => _mic = next);
  }

  Future<void> _openSettings() async {
    var opened = false;
    try {
      opened = await ref.read(permissionGatewayProvider).openSettings();
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      showSnack(context, 'Could not open settings. Look for Melodia in your system settings.');
    }
  }

  void _goTo(int page) {
    if (page < 0 || page >= _pageCount) return;
    if (context.reduceMotion) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Saves what was chosen so far and opens the library.
  void _finish() {
    if (_finished) return;
    _finished = true;
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            skillLevel: _level,
            // Kept in the order of the genre list, whatever order they were tapped in.
            favouriteGenres: [
              for (final genre in kGenres)
                if (_genres.contains(genre)) genre,
            ],
            onboarded: true,
          ),
        );
    context.go(Routes.library);
  }

  @override
  Widget build(BuildContext context) {
    final onLastPage = _page == _pageCount - 1;
    // On the microphone page the main action is the page's own "Allow
    // microphone" until the question has been answered.
    final showFinish = onLastPage && _mic != _MicState.undecided && _mic != _MicState.asking;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Melodia', style: context.serif(20))),
                  Visibility(
                    visible: !onLastPage,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: TextButton(onPressed: _finish, child: const Text('Skip')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (page) => setState(() => _page = page),
                children: [
                  _Page(
                    title: 'How well do you play?',
                    body: 'Melodia uses this to set how hard ear training is.',
                    child: _LevelChoices(
                      selected: _level,
                      onSelected: (level) => setState(() => _level = level),
                    ),
                  ),
                  _Page(
                    title: 'What do you like to play?',
                    body:
                        'Choose as many as you like. Your favourites come first in '
                        'the filters on the Explore tab.',
                    child: _GenreChoices(
                      selected: _genres,
                      onToggled: (genre) => setState(() {
                        if (!_genres.remove(genre)) _genres.add(genre);
                      }),
                    ),
                  ),
                  _Page(
                    title: 'Record your ideas',
                    body:
                        'Melodia can use the microphone to record voice memos and '
                        'hummed ideas. Recordings stay on this device. You can change '
                        'this later in your system settings.',
                    child: _MicrophoneStep(
                      state: _mic,
                      onAllow: _askMicrophone,
                      onNotNow: _finish,
                      onOpenSettings: _openSettings,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 12),
              child: Row(
                children: [
                  Visibility(
                    visible: _page > 0,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: TextButton(onPressed: () => _goTo(_page - 1), child: const Text('Back')),
                  ),
                  Expanded(
                    child: Center(
                      child: _PageDots(count: _pageCount, current: _page),
                    ),
                  ),
                  Visibility(
                    visible: !onLastPage || showFinish,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: FilledButton(
                      onPressed: onLastPage ? _finish : () => _goTo(_page + 1),
                      child: Text(onLastPage ? 'Finish' : 'Next'),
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

/// One onboarding page: a serif title, a sentence saying what the choice
/// changes, and the choice itself.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.body, required this.child});

  final String title;
  final String body;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: ContentWidth(
        maxWidth: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(title, style: context.text.headlineMedium)),
            const SizedBox(height: 10),
            Text(
              body,
              style: context.text.bodyLarge!.copyWith(color: context.colors.textSecondary),
            ),
            const SizedBox(height: 24),
            child,
          ],
        ),
      ),
    );
  }
}

class _LevelChoices extends StatelessWidget {
  const _LevelChoices({required this.selected, required this.onSelected});

  final SkillLevel selected;
  final ValueChanged<SkillLevel> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        for (final level in SkillLevel.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              container: true,
              button: true,
              inMutuallyExclusiveGroup: true,
              checked: level == selected,
              label: '${level.label}. ${level.description}',
              onTap: () => onSelected(level),
              excludeSemantics: true,
              child: MCard(
                onTap: () => onSelected(level),
                borderColor: level == selected ? c.primaryText : null,
                color: level == selected
                    ? Color.alphaBlend(c.primary.withValues(alpha: c.isDark ? 0.2 : 0.08), c.card)
                    : null,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(level.label, style: context.text.titleMedium),
                          const SizedBox(height: 2),
                          Text(level.description, style: context.text.bodyMedium),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Shape as well as colour says which one is chosen.
                    Icon(
                      level == selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: level == selected ? c.primaryText : c.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GenreChoices extends StatelessWidget {
  const _GenreChoices({required this.selected, required this.onToggled});

  final Set<String> selected;
  final ValueChanged<String> onToggled;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final genre in kGenres)
          FilterChip(
            label: Text(genre),
            selected: selected.contains(genre),
            // The tick marks a chosen genre without relying on colour.
            showCheckmark: true,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onToggled(genre),
          ),
      ],
    );
  }
}

/// The microphone page's buttons and, once asked, the outcome in words.
class _MicrophoneStep extends StatelessWidget {
  const _MicrophoneStep({
    required this.state,
    required this.onAllow,
    required this.onNotNow,
    required this.onOpenSettings,
  });

  final _MicState state;
  final VoidCallback onAllow;
  final VoidCallback onNotNow;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    switch (state) {
      case _MicState.undecided || _MicState.asking:
        final asking = state == _MicState.asking;
        return Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: asking ? null : onAllow,
              icon: const Icon(Icons.mic_rounded),
              label: const Text('Allow microphone'),
            ),
            TextButton(onPressed: asking ? null : onNotNow, child: const Text('Not now')),
          ],
        );
      case _MicState.granted:
        return _Outcome(
          icon: Icons.check_circle_rounded,
          color: c.success,
          title: 'Microphone allowed',
          message: 'You can record voice memos whenever an idea comes.',
        );
      case _MicState.denied:
        return _Outcome(
          icon: Icons.mic_off_rounded,
          color: c.textSecondary,
          title: 'Microphone not allowed',
          message: 'Everything else works without it, and you can allow it later.',
          action: OutlinedButton(onPressed: onAllow, child: const Text('Ask again')),
        );
      case _MicState.blocked:
        return _Outcome(
          icon: Icons.mic_off_rounded,
          color: c.textSecondary,
          title: 'Microphone blocked',
          message:
              'Your device no longer shows the question for Melodia. To record '
              'voice memos, allow the microphone in your system settings.',
          action: OutlinedButton.icon(
            onPressed: onOpenSettings,
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Open settings'),
          ),
        );
      case _MicState.unavailable:
        return _Outcome(
          icon: Icons.mic_off_rounded,
          color: c.textSecondary,
          title: 'Could not ask for the microphone',
          message:
              'Everything else works without it. You can allow it later in '
              'your system settings.',
        );
    }
  }
}

class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, color: color, size: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                const SizedBox(height: 4),
                Text(message, style: context.text.bodyMedium),
                if (action != null) ...[const SizedBox(height: 14), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where you are in the pages. The current page is a longer bar, so the
/// difference doesn't depend on colour.
class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      label: 'Step ${current + 1} of $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == current ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == current ? c.primary : c.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}
