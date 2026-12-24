import 'package:flutter/foundation.dart';

import '../../core/models/composition.dart';
import '../explore/data/demo_feed.dart';

/// Accented letters and the plain letters they are matched as.
const Map<String, String> _foldGroups = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđð',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏő',
  'r': 'ŕŗř',
  's': 'śŝşšſ',
  't': 'ţťŧ',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
  'th': 'þ',
};

final Map<int, String> _folds = {
  for (final entry in _foldGroups.entries)
    for (final unit in entry.value.codeUnits) unit: entry.key,
};

/// Straight, curly and modifier apostrophes and the backtick: dropped, so
/// "obrien" finds "O'Brien" however the apostrophe was typed.
const Set<int> _apostrophes = {0x27, 0x60, 0x2018, 0x2019, 0x02BC};

final RegExp _spaces = RegExp(r'\s+');

/// Reduces text to the form searches compare: lower case, accents removed,
/// apostrophes dropped, runs of white space collapsed to one space and the
/// ends trimmed.
String foldForSearch(String input) {
  final out = StringBuffer();
  for (final unit in input.toLowerCase().codeUnits) {
    // Combining accents (a letter typed as "e" + "´").
    if (unit >= 0x0300 && unit <= 0x036F) continue;
    if (_apostrophes.contains(unit)) continue;
    final plain = _folds[unit];
    if (plain != null) {
      out.write(plain);
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString().replaceAll(_spaces, ' ').trim();
}

/// The folded words of [query]. Empty when the query is blank.
List<String> searchTerms(String query) {
  final folded = foldForSearch(query);
  return folded.isEmpty ? const [] : folded.split(' ');
}

/// Whether every one of [terms] (from [searchTerms]) appears somewhere in
/// [fields] taken together, so "sarah ambient" matches a post by Sarah in
/// the Ambient genre. Case and accents in [fields] are ignored. No terms
/// match nothing.
bool matchesTerms(List<String> terms, Iterable<String> fields) {
  if (terms.isEmpty) return false;
  final haystack = fields.map(foldForSearch).join('\n');
  return terms.every(haystack.contains);
}

/// Someone who can turn up under People: the user, or a demo author.
@immutable
class SearchPerson {
  const SearchPerson({
    required this.name,
    required this.handle,
    required this.emoji,
    required this.color,
    this.isUser = false,
  });

  SearchPerson.demo(DemoAuthor author)
    : name = author.name,
      handle = author.handle,
      emoji = author.emoji,
      color = author.color,
      isUser = false;

  final String name;
  final String handle;
  final String emoji;
  final int color;

  /// True for the person using the app; false for an invented demo author.
  final bool isUser;
}

/// What a search found, group by group.
@immutable
class SearchResults {
  const SearchResults({
    this.compositions = const [],
    this.posts = const [],
    this.genres = const [],
    this.people = const [],
  });

  /// From the user's library.
  final List<Composition> compositions;

  /// From the seeded demo feed.
  final List<FeedPost> posts;
  final List<String> genres;
  final List<SearchPerson> people;

  int get total => compositions.length + posts.length + genres.length + people.length;

  bool get isEmpty => total == 0;
}

/// Runs [query] over the library, the demo feed, genre names and people.
///
/// Within the library and feed groups, items whose title matches come
/// before items that only match on description, genre or author; otherwise
/// the order of the inputs is kept. A blank query finds nothing.
SearchResults search({
  required String query,
  required Iterable<Composition> library,
  required Iterable<FeedPost> posts,
  required Iterable<SearchPerson> people,
  Iterable<String> genres = kGenres,
}) {
  final terms = searchTerms(query);
  if (terms.isEmpty) return const SearchResults();

  List<T> ranked<T>(
    Iterable<T> items,
    String Function(T item) title,
    Iterable<String> Function(T item) otherFields,
  ) {
    final byTitle = <T>[], byRest = <T>[];
    for (final item in items) {
      if (matchesTerms(terms, [title(item)])) {
        byTitle.add(item);
      } else if (matchesTerms(terms, [title(item), ...otherFields(item)])) {
        byRest.add(item);
      }
    }
    return [...byTitle, ...byRest];
  }

  return SearchResults(
    compositions: ranked<Composition>(library, (c) => c.title, (c) => [c.description, c.genre]),
    posts: ranked<FeedPost>(
      posts,
      (p) => p.composition.title,
      (p) => [p.composition.description, p.composition.genre, p.author.name, p.author.handle],
    ),
    genres: [
      for (final g in genres)
        if (matchesTerms(terms, [g])) g,
    ],
    people: [
      for (final person in people)
        if (matchesTerms(terms, [person.name, person.handle])) person,
    ],
  );
}
