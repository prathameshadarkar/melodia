/// Every route in the app. Navigate with `context.push(Routes.settings)`
/// (go_router), or `context.go(...)` to switch tabs.
abstract final class Routes {
  // Tabs.
  static const library = '/library';
  static const practice = '/practice';
  static const explore = '/explore';
  static const profile = '/profile';

  static const onboarding = '/onboarding';
  static const search = '/search';
  static const instruments = '/instruments';
  static const earTraining = '/ear-training';
  static const stats = '/stats';
  static const settings = '/settings';
  static const latency = '/settings/latency';

  /// The studio for one of your compositions.
  static String composer(String id) => '/composer/$id';

  /// The piano-roll editor for the same composition.
  static String pianoRoll(String id) => '/composer/$id/roll';

  /// Detail and player for one of your compositions.
  static String composition(String id) => '/composition/$id';

  static String export(String id) => '/composition/$id/export';

  /// Detail and player for a demo feed post.
  static String post(String postId) => '/post/$postId';

  /// Comment thread for a composition id or a feed post id.
  static String comments(String targetId, {String? title}) =>
      _q('/comments/$targetId', {'title': title});

  /// Profile of a demo author, by handle (e.g. "@sarah.composes").
  static String user(String handle) => '/user/${Uri.encodeComponent(handle)}';

  /// Metronome and tempo. With [compositionId], tempo and time signature
  /// changes are saved to that composition.
  static String metronome({String? compositionId}) =>
      _q('/metronome', {'composition': compositionId});

  /// Chords and scales helper. With [compositionId], chords can be inserted
  /// into that composition.
  static String theory({String? compositionId}) => _q('/theory', {'composition': compositionId});

  /// Falling-notes practice for one of your compositions, a built-in melody
  /// or a demo post.
  static String practicePlay({String? compositionId, String? melodyId, String? postId}) =>
      _q('/practice/play', {'composition': compositionId, 'melody': melodyId, 'post': postId});

  /// Sheet music for one of your compositions, a built-in melody or a demo
  /// post.
  static String score({String? compositionId, String? melodyId, String? postId}) =>
      _q('/score', {'composition': compositionId, 'melody': melodyId, 'post': postId});

  /// Voice memos. With [attachTo], new recordings are attached to that
  /// composition.
  static String memos({String? attachTo}) => _q('/memos', {'attachTo': attachTo});

  /// Target of `melodia://app/import?d=…` share links.
  static const import = '/import';

  static String _q(String path, Map<String, String?> query) {
    final present = {
      for (final e in query.entries)
        if (e.value != null) e.key: e.value!,
    };
    return present.isEmpty ? path : Uri(path: path, queryParameters: present).toString();
  }
}
