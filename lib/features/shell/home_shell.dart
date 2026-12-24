import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';

/// The frame around the four tabs: a bottom bar on phones held upright, a
/// side rail in landscape and on tablets, where height is scarce and width
/// isn't.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _tabs = [
    (icon: Icons.library_music_outlined, selected: Icons.library_music_rounded, label: 'Library'),
    (icon: Icons.school_outlined, selected: Icons.school_rounded, label: 'Practice'),
    (icon: Icons.explore_outlined, selected: Icons.explore_rounded, label: 'Explore'),
    (icon: Icons.person_outline_rounded, selected: Icons.person_rounded, label: 'Profile'),
  ];

  void _go(int index) {
    // Tapping the current tab again returns it to its first screen.
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final useRail = size.width >= 600 || size.width > size.height;
    final colors = context.colors;

    if (useRail) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: _go,
                labelType: size.height < 420
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                minWidth: 72,
                groupAlignment: 0,
                destinations: [
                  for (final t in _tabs)
                    NavigationRailDestination(
                      icon: Icon(t.icon),
                      selectedIcon: Icon(t.selected),
                      label: Text(t.label),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                    ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: colors.outline),
            // Its own semantic container. The pages inside sit on a modal
            // barrier that hides everything painted before it in the same
            // container from screen readers, which would include the rail.
            Expanded(child: Semantics(container: true, explicitChildNodes: true, child: shell)),
          ],
        ),
      );
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outline)),
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _go,
          destinations: [
            for (final t in _tabs)
              NavigationDestination(
                icon: Icon(t.icon),
                selectedIcon: Icon(t.selected),
                label: t.label,
              ),
          ],
        ),
      ),
    );
  }
}
