import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/composition_repository.dart';
import '../../core/models/composition.dart';
import '../../core/providers.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../explore/feed_logic.dart';
import '../explore/feed_providers.dart';
import '../explore/widgets/info_note.dart';
import '../explore/widgets/rows.dart';
import 'edit_profile_page.dart';
import 'profile_logic.dart';

/// A profile. Without a [handle] it is the user's own (the Profile tab):
/// who they are, a few counts, links to stats, memos and settings, and
/// what they have published. With a [handle] it is the page of one of the
/// invented demo authors, marked as sample content.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, this.handle});

  /// Handle of the demo author to show, such as "@sarah.composes"; null
  /// shows the user's own profile.
  final String? handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handle = this.handle;
    return handle == null ? const _OwnProfile() : _DemoProfile(handle: handle);
  }
}

class _OwnProfile extends ConsumerWidget {
  const _OwnProfile();

  Future<void> _edit(BuildContext context) async {
    // Over the tab bar, like the other full-screen pages.
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(fullscreenDialog: true, builder: (context) => const EditProfilePage()),
    );
    if (saved == true && context.mounted) showSnack(context, 'Profile saved');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final settings = ref.watch(settingsProvider);
    final library = ref.watch(compositionsProvider).value ?? const <Composition>[];
    final counts = ProfileCounts.of(library);
    final published = [
      for (final piece in library)
        if (piece.status == CompositionStatus.published) piece,
    ];
    final now = DateTime.now();

    return Scaffold(
      body: SafeArea(
        // The tab bar under this screen takes care of the bottom edge.
        bottom: false,
        child: ContentWidth(
          maxWidth: 840,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Profile', subtitle: 'Saved on this device only'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 6, bottom: 32),
                  children: [
                    _Identity(
                      name: settings.displayName,
                      handle: settings.handle,
                      emoji: settings.avatarEmoji,
                      color: settings.avatarColor,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: Text(
                        settings.bio.isEmpty
                            ? 'No bio yet. Add a line about yourself with Edit profile.'
                            : settings.bio,
                        style: settings.bio.isEmpty
                            ? context.text.bodyMedium!.copyWith(color: c.textMuted)
                            : context.text.bodyLarge,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => _edit(context),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit profile'),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: Wrap(
                        spacing: 32,
                        runSpacing: 12,
                        children: [
                          _Count(
                            counts.compositions,
                            counts.compositions == 1 ? 'Composition' : 'Compositions',
                          ),
                          _Count(counts.published, 'Published'),
                          _Count(
                            counts.notes,
                            counts.notes == 1 ? 'Note written' : 'Notes written',
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: MCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _LinkRow(
                              icon: Icons.insights_rounded,
                              label: 'Stats and streaks',
                              onTap: () => context.push(Routes.stats),
                            ),
                            _LinkRow(
                              icon: Icons.mic_none_rounded,
                              label: 'Voice memos',
                              onTap: () => context.push(Routes.memos()),
                            ),
                            _LinkRow(
                              icon: Icons.settings_outlined,
                              label: 'Settings',
                              divider: false,
                              onTap: () => context.push(Routes.settings),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                      child: SectionLabel(
                        'Published',
                        trailing: published.isEmpty ? null : _Tally(published.length, 'piece'),
                      ),
                    ),
                    if (published.isEmpty)
                      EmptyState(
                        icon: Icons.campaign_outlined,
                        title: 'Nothing published yet',
                        message:
                            'Open a composition from your library and choose Publish '
                            'on its page. Published pieces show up here and in '
                            'Explore, on this device only.',
                        action: OutlinedButton(
                          onPressed: () => context.go(Routes.library),
                          child: const Text('Open library'),
                        ),
                      )
                    else
                      for (final (i, piece) in published.indexed)
                        PieceRow(
                          composition: piece,
                          divider: i < published.length - 1,
                          facts: [
                            Fact(
                              '${piece.notes.length} '
                              '${piece.notes.length == 1 ? 'note' : 'notes'}',
                            ),
                            Fact(
                              relativeTime(piece.updatedAt, now),
                              spoken: relativeTimeSpoken(piece.updatedAt, now),
                            ),
                          ],
                          onTap: () => context.push(Routes.composition(piece.id)),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoProfile extends ConsumerWidget {
  const _DemoProfile({required this.handle});

  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final author = resolveDemoAuthor(handle);
    final Widget body;
    if (author == null) {
      body = EmptyState(
        icon: Icons.person_off_outlined,
        title: 'Profile not found',
        message:
            'There is no sample profile with the handle $handle. Go back and '
            'pick someone from Explore.',
      );
    } else {
      final posts = [
        for (final post in ref.watch(demoFeedProvider))
          if (post.author.handle == author.handle) post,
      ];
      final now = DateTime.now();
      body = ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          _Identity(
            name: author.name,
            handle: author.handle,
            emoji: author.emoji,
            color: author.color,
            tag: const DemoPill(label: 'Demo profile'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(author.bio, style: context.text.bodyLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: InfoNote(
              'This is sample content that ships with the app. ${author.name} '
              'is not a real person, and Melodia has no server.',
              icon: Icons.science_outlined,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: SectionLabel('Posts', trailing: _Tally(posts.length, 'post')),
          ),
          for (final (i, post) in posts.indexed)
            PieceRow(
              composition: post.composition,
              demo: true,
              divider: i < posts.length - 1,
              facts: [
                Fact(
                  relativeTime(post.postedAt, now),
                  spoken: relativeTimeSpoken(post.postedAt, now),
                ),
              ],
              onTap: () => context.push(Routes.post(post.id)),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(child: ContentWidth(child: body)),
    );
  }
}

/// Avatar, name and handle at the top of a profile.
class _Identity extends StatelessWidget {
  const _Identity({
    required this.name,
    required this.handle,
    required this.emoji,
    required this.color,
    this.tag,
  });

  final String name;
  final String handle;
  final String emoji;
  final int color;

  /// A pill after the handle, such as "Demo profile".
  final Widget? tag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Row(
        children: [
          EmojiAvatar(emoji: emoji, size: 72, color: Color(color)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(name, style: context.text.headlineSmall)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(handle, style: context.text.bodyMedium),
                    ?tag,
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A figure over its label: "12" over "Compositions".
class _Count extends StatelessWidget {
  const _Count(this.value, this.label);

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$value', style: context.numeral(24)),
          const SizedBox(height: 2),
          Text(label, style: context.text.bodySmall),
        ],
      ),
    );
  }
}

/// The count at the end of a section heading, spoken with its noun.
class _Tally extends StatelessWidget {
  const _Tally(this.count, this.noun);

  final int count;
  final String noun;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$count',
      semanticsLabel: '$count ${count == 1 ? noun : '${noun}s'}',
      style: context.numeral(13, weight: FontWeight.w500, color: context.colors.textMuted),
    );
  }
}

/// One link in the group of places the profile leads to.
class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.divider = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListRow(
      onTap: onTap,
      divider: divider,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        children: [
          Icon(icon, color: c.primaryText),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: context.text.titleSmall)),
          Icon(Icons.chevron_right_rounded, color: c.textMuted),
        ],
      ),
    );
  }
}
