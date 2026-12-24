import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/features/explore/data/demo_feed.dart';
import 'package:melodia/features/search/search_logic.dart';

Composition _piece(String id, String title, {String description = '', String genre = 'Other'}) {
  final at = DateTime(2026, 1, 1);
  return Composition(
    id: id,
    title: title,
    description: description,
    genre: genre,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  final posts = demoFeed(DateTime(2026, 6, 1, 12));
  final people = [
    const SearchPerson(
      name: 'Asha',
      handle: '@asha.plays',
      emoji: '🎹',
      color: 0xFF6C63FF,
      isUser: true,
    ),
    for (final author in kDemoAuthors) SearchPerson.demo(author),
  ];

  SearchResults run(String query, {List<Composition> library = const []}) =>
      search(query: query, library: library, posts: posts, people: people);

  group('foldForSearch', () {
    test('lower-cases and trims', () {
      expect(foldForSearch('  Midnight REVERIE  '), 'midnight reverie');
    });

    test('collapses runs of white space, tabs and new lines included', () {
      expect(foldForSearch('slow \t rain\n blues'), 'slow rain blues');
    });

    test('removes accents, precomposed or combining', () {
      expect(foldForSearch('Café Élan'), 'cafe elan');
      expect(foldForSearch('Cafe\u0301'), 'cafe');
      expect(foldForSearch('Dvořák'), 'dvorak');
      expect(foldForSearch('Ñandú'), 'nandu');
      expect(foldForSearch('İstanbul'), 'istanbul');
    });

    test('spells out ligatures and sharp s', () {
      expect(foldForSearch('Straße'), 'strasse');
      expect(foldForSearch('Œuvre'), 'oeuvre');
      expect(foldForSearch('Æther'), 'aether');
    });

    test('drops apostrophes, straight or curly', () {
      expect(foldForSearch("O'Brien"), 'obrien');
      expect(foldForSearch('O’Brien'), 'obrien');
    });
  });

  group('searchTerms', () {
    test('splits on spaces after folding', () {
      expect(searchTerms('  Sarah   AMBIENT '), ['sarah', 'ambient']);
    });

    test('is empty for a blank query', () {
      expect(searchTerms(''), isEmpty);
      expect(searchTerms('   '), isEmpty);
    });
  });

  group('matchesTerms', () {
    bool matches(String query, List<String> fields) => matchesTerms(searchTerms(query), fields);

    test('ignores case, accents and surrounding spaces', () {
      expect(matches('  CAFE ', ['Café au lait']), isTrue);
      expect(matches('café', ['Cafe au lait']), isTrue);
    });

    test('needs every word, but the words may be in different fields', () {
      expect(matches('rain blues', ['Slow Rain', 'Blues']), isTrue);
      expect(matches('rain waltz', ['Slow Rain', 'Blues']), isFalse);
    });

    test('a word is not stitched together across two fields', () {
      expect(matches('rainblues', ['Slow Rain', 'Blues']), isFalse);
    });

    test('a blank query matches nothing', () {
      expect(matches('  ', ['anything']), isFalse);
    });
  });

  group('search', () {
    test('a blank query finds nothing', () {
      expect(run('   ').isEmpty, isTrue);
      expect(run('').total, 0);
    });

    test('finds library compositions by title, description or genre', () {
      final library = [
        _piece('a', 'Rainy Tuesday', genre: 'Jazz'),
        _piece('b', 'Étude in blue', description: 'Written on a rainy day'),
        _piece('c', 'Morning run', genre: 'Pop'),
      ];
      expect(run('rainy', library: library).compositions.map((c) => c.id), ['a', 'b']);
      expect(run('etude', library: library).compositions.map((c) => c.id), ['b']);
      expect(run('JAZZ', library: library).compositions.map((c) => c.id), ['a']);
      expect(run('nothing-like-this', library: library).compositions, isEmpty);
    });

    test('puts title matches ahead of other matches, keeping input order', () {
      final library = [
        _piece('desc', 'First', description: 'a waltz for two'),
        _piece('title', 'Little waltz'),
        _piece('genre', 'Third', genre: 'Waltz'),
        _piece('title2', 'Waltz again'),
      ];
      expect(run('waltz', library: library).compositions.map((c) => c.id), [
        'title',
        'title2',
        'desc',
        'genre',
      ]);
    });

    test('finds demo posts by title, description, genre or author', () {
      expect(run('midnight').posts.single.id, 'demo-midnight-reverie');
      expect(run('balcony').posts.single.id, 'demo-sunrise-sonata');
      expect(run('blues').posts.map((p) => p.id), contains('demo-slow-rain-blues'));
      expect(run('marcus').posts.map((p) => p.id).toSet(), {
        'demo-coffee-shop-boogie',
        'demo-slow-rain-blues',
      });
      expect(run('@liam.loops').posts.map((p) => p.id).toSet(), {
        'demo-neon-dreams',
        'demo-riverside-reel',
      });
    });

    test('several words must all match one item', () {
      expect(run('sarah ambient').posts.single.id, 'demo-midnight-reverie');
      expect(run('sarah jazz').posts, isEmpty);
    });

    test('finds genres by part of their name', () {
      expect(run('ja').genres, ['Jazz']);
      expect(run('c').genres, ['Classical', 'Electronic']);
      expect(run('zzz').genres, isEmpty);
    });

    test('finds people by name or handle, the user included', () {
      expect(run('asha').people.single.isUser, isTrue);
      expect(run('@asha').people.single.handle, '@asha.plays');
      expect(run('priya').people.single.handle, '@priya.piano');
      expect(run('obrien').people.single.name, "Liam O'Brien");
      expect(run('keys').people.single.handle, '@mwebb.keys');
    });

    test('total adds up the groups', () {
      final found = run('jazz', library: [_piece('a', 'Jazz hands')]);
      expect(found.compositions.length, 1);
      expect(found.posts.map((p) => p.id), ['demo-coffee-shop-boogie']);
      expect(found.genres, ['Jazz']);
      expect(found.people, isEmpty);
      expect(found.total, 3);
      expect(found.isEmpty, isFalse);
    });
  });
}
