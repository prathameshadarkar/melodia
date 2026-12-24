import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/demo_feed.dart';

/// The moment the demo feed's "hours ago" are counted back from: the first
/// time the feed is needed in this app run. Fixed after that, so "2 h ago"
/// ages naturally while the app stays open.
final demoFeedAnchorProvider = Provider<DateTime>((ref) => DateTime.now());

/// The seeded demo posts, built once per app run so melodies are not
/// re-parsed on every rebuild.
final demoFeedProvider = Provider<List<FeedPost>>(
  (ref) => List.unmodifiable(demoFeed(ref.watch(demoFeedAnchorProvider))),
);

/// One demo post by id, or null when [id] is not a demo post (for example
/// when it is the id of one of the user's own compositions).
final demoPostProvider = Provider.family<FeedPost?, String>((ref, id) {
  for (final post in ref.watch(demoFeedProvider)) {
    if (post.id == id) return post;
  }
  return null;
});
