import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../core/models/composition.dart';
import '../../core/settings/app_settings.dart';
import 'data/demo_feed.dart';

/// Who a feed card is shown as: a demo author, or the person using the app.
@immutable
class FeedAuthor {
  const FeedAuthor({
    required this.name,
    required this.handle,
    required this.emoji,
    required this.color,
  });

  /// The user, as set up on their profile.
  FeedAuthor.fromSettings(AppSettings settings)
    : name = settings.displayName,
      handle = settings.handle,
      emoji = settings.avatarEmoji,
      color = settings.avatarColor;

  FeedAuthor.demo(DemoAuthor author)
    : name = author.name,
      handle = author.handle,
      emoji = author.emoji,
      color = author.color;

  final String name;
  final String handle;
  final String emoji;
  final int color;
}

/// One card in the Explore feed: a seeded demo post, or one of the user's
/// own published compositions.
@immutable
class FeedEntry {
  const FeedEntry({
    required this.composition,
    required this.author,
    required this.postedAt,
    this.demoPost,
  });

  final Composition composition;
  final FeedAuthor author;
  final DateTime postedAt;

  /// The seeded post behind this card; null for the user's own work.
  final FeedPost? demoPost;

  /// The composition id, which for demo posts is also the post id.
  String get id => composition.id;

  bool get isDemo => demoPost != null;

  int get seededLikes => demoPost?.likes ?? 0;

  int get seededComments => demoPost?.comments.length ?? 0;
}

/// The genre a composition is filed under in the feed filter. Genres the
/// filter has no chip for (older imports can carry any text) count as
/// "Other", so every composition is reachable from some chip.
String feedGenre(Composition composition) =>
    kGenres.contains(composition.genre) ? composition.genre : 'Other';

/// Genre filter choices: the user's favourites first, in their order, then
/// the rest of [kGenres].
List<String> orderedGenres(Iterable<String> favourites) {
  final first = <String>[
    for (final g in favourites)
      if (kGenres.contains(g)) g,
  ];
  return {...first, ...kGenres}.toList();
}

/// Builds the Explore feed: the user's published compositions (shown as
/// posts by [me]) merged with the seeded [demoPosts], newest first.
///
/// With [genre] set, only that genre is kept. The user's posts are dated by
/// when they were last changed, which is when they were published unless
/// they were edited afterwards.
List<FeedEntry> buildFeed({
  required Iterable<Composition> library,
  required Iterable<FeedPost> demoPosts,
  required FeedAuthor me,
  String? genre,
}) {
  bool keep(Composition c) => genre == null || feedGenre(c) == genre;
  final entries = [
    for (final c in library)
      if (c.status == CompositionStatus.published && keep(c))
        FeedEntry(composition: c, author: me, postedAt: c.updatedAt),
    for (final p in demoPosts)
      if (keep(p.composition))
        FeedEntry(
          composition: p.composition,
          author: FeedAuthor.demo(p.author),
          postedAt: p.postedAt,
          demoPost: p,
        ),
  ];
  entries.sort((a, b) {
    final byTime = b.postedAt.compareTo(a.postedAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
  return entries;
}

/// "Just now", "5 min ago", "2 h ago", "3 d ago", "2 wk ago", then a date.
String relativeTime(DateTime at, DateTime now) => _relative(at, now, spoken: false);

/// The same as [relativeTime] with the units spelled out for screen
/// readers: "2 hours ago".
String relativeTimeSpoken(DateTime at, DateTime now) => _relative(at, now, spoken: true);

String _relative(DateTime at, DateTime now, {required bool spoken}) {
  final gap = now.difference(at);
  if (gap.inMinutes < 1) return 'Just now';

  String ago(int count, String short, String long) {
    if (!spoken) return '$count $short ago';
    return '$count ${count == 1 ? long : '${long}s'} ago';
  }

  if (gap.inHours < 1) return ago(gap.inMinutes, 'min', 'minute');
  if (gap.inDays < 1) return ago(gap.inHours, 'h', 'hour');
  if (gap.inDays < 7) return ago(gap.inDays, 'd', 'day');
  if (gap.inDays < 35) return ago(gap.inDays ~/ 7, 'wk', 'week');
  return DateFormat.yMMMd().format(at);
}
