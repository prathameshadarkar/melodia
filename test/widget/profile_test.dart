import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/models/composition.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/core/widgets/common.dart';
import 'package:melodia/features/explore/widgets/rows.dart';
import 'package:melodia/features/profile/edit_profile_page.dart';
import 'package:melodia/features/profile/profile_logic.dart';
import 'package:melodia/features/profile/profile_screen.dart';

import '../helpers/test_app.dart';

const _three = [
  Note(pitch: 60, start: 0, duration: 1),
  Note(pitch: 64, start: 1, duration: 1),
  Note(pitch: 67, start: 2, duration: 2),
];

/// The profile inside a small router: the tab at /profile, demo authors at
/// /user/:handle, and a stub page that prints its location everywhere else.
Future<GoRouter> _pumpProfile(
  WidgetTester tester,
  TestHarness harness, {
  String location = Routes.profile,
}) async {
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: Routes.profile, builder: (context, state) => const ProfileScreen()),
      GoRoute(
        path: '/user/:handle',
        builder: (context, state) => ProfileScreen(handle: state.pathParameters['handle']),
      ),
      for (final path in [
        Routes.library,
        Routes.stats,
        Routes.settings,
        '/memos',
        '/post/:id',
        '/composition/:id',
      ])
        GoRoute(
          path: path,
          builder: (context, state) => Scaffold(body: Center(child: Text('at ${state.uri}'))),
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.overrides,
      child: MaterialApp.router(theme: buildTheme(AppThemeMode.dark), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _back(WidgetTester tester, GoRouter router) async {
  router.pop();
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The editor's text fields in order: display name, handle, bio.
Finder _field(int index) => find.byType(TextFormField).at(index);

/// Whether a screen reader is told the control is selected (null: not said).
bool? _isSelected(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).getSemanticsData().flagsCollection.isSelected.toBoolOrNull();

AppSettings _settingsOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ProfileScreen))).read(settingsProvider);

void main() {
  group('profile logic', () {
    test('a handle keeps only lower-case letters, digits, dots and underscores', () {
      expect(normalizeHandle('@Sarah.Composes'), '@sarah.composes');
      expect(normalizeHandle('Noor Plays!'), '@noorplays');
      expect(normalizeHandle('@@a_b.c-9'), '@a_b.c9');
      expect(normalizeHandle('ÉMILE'), '@mile');
      expect(normalizeHandle(''), '@');
    });

    test('a handle is cut to twenty characters, counting the @', () {
      final handle = normalizeHandle('abcdefghijklmnopqrstuvwxyz');
      expect(handle, '@abcdefghijklmnopqrs');
      expect(handle.length, kHandleMaxLength);
    });

    test('handles are checked before saving', () {
      expect(validateHandle('@noor'), isNull);
      expect(validateHandle('@'), 'Enter a handle');
      expect(validateHandle('@Noor'), isNotNull);
      expect(validateHandle('noor'), isNotNull);
      expect(validateHandle('@sarah.composes'), 'That handle belongs to a demo profile');
    });

    test('a display name is required and at most thirty characters', () {
      expect(validateDisplayName('Noor'), isNull);
      expect(validateDisplayName('   '), 'Enter a name');
      expect(validateDisplayName('x' * 30), isNull);
      expect(validateDisplayName('x' * 31), isNotNull);
    });

    test('the handle formatter cleans what is typed and keeps the caret in place', () {
      const formatter = HandleInputFormatter();
      const typed = TextEditingValue(text: 'No or', selection: TextSelection.collapsed(offset: 3));
      final cleaned = formatter.formatEditUpdate(TextEditingValue.empty, typed);
      expect(cleaned.text, 'noor');
      expect(cleaned.selection.baseOffset, 2, reason: 'after "no", where the space was');

      const fine = TextEditingValue(text: 'noor', selection: TextSelection.collapsed(offset: 4));
      expect(formatter.formatEditUpdate(TextEditingValue.empty, fine), same(fine));
    });

    test('counts compositions, published ones and all their notes', () {
      Composition piece(String id, CompositionStatus status, List<Note> notes) => Composition(
        id: id,
        title: id,
        status: status,
        notes: notes,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final counts = ProfileCounts.of([
        piece('a', CompositionStatus.published, _three),
        piece('b', CompositionStatus.draft, _three.sublist(0, 2)),
        piece('c', CompositionStatus.archived, const []),
      ]);
      expect(counts.compositions, 3);
      expect(counts.published, 1);
      expect(counts.notes, 5);
    });

    test('a demo author is found however the handle arrives', () {
      expect(resolveDemoAuthor('@sarah.composes')?.name, 'Sarah Chen');
      expect(resolveDemoAuthor('%40sarah.composes')?.name, 'Sarah Chen');
      expect(resolveDemoAuthor('sarah.composes')?.name, 'Sarah Chen');
      expect(resolveDemoAuthor('@nobody'), isNull);
      expect(resolveDemoAuthor('%E0%A4%A'), isNull, reason: 'bad encoding is not an error');
    });
  });

  testWidgets('your own profile shows who you are, your counts and what you published', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(
        onboarded: true,
        displayName: 'Asha',
        handle: '@asha',
        bio: 'Plays after midnight.',
      ),
    );
    final repository = CompositionRepository(harness.db);
    final out = await repository.create(title: 'Harbour Lights', genre: 'Pop', notes: _three);
    await repository.save(out.copyWith(status: CompositionStatus.published));
    await repository.create(title: 'Unfinished sketch', notes: _three.sublist(0, 2));
    final router = await _pumpProfile(tester, harness);

    expect(find.widgetWithText(PageHeader, 'Profile'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing, reason: 'a tab root has no back button');
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('@asha'), findsOneWidget);
    expect(find.text('Plays after midnight.'), findsOneWidget);

    Finder countOver(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(MergeSemantics)).first,
      matching: find.byType(Text),
    );
    String valueOver(String label) => tester.widget<Text>(countOver(label).first).data!;
    expect(valueOver('Compositions'), '2');
    expect(valueOver('Published'), '1');
    expect(valueOver('Notes written'), '5');

    final row = find.widgetWithText(PieceRow, 'Harbour Lights');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('3 notes')), findsOneWidget);
    expect(find.text('Unfinished sketch'), findsNothing, reason: 'drafts are not published');
    expect(find.text('Nothing published yet'), findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('at ${Routes.composition(out.id)}'), findsOneWidget);
    await _back(tester, router);
    await disposeTree(tester, harness);
  });

  testWidgets('editing the profile changes what is shown and saves it', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpProfile(tester, harness);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('@me'), findsOneWidget);

    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfilePage), findsOneWidget);

    expect(find.text('Display name'), findsOneWidget);
    expect(find.text('Handle'), findsOneWidget);
    expect(find.text('Bio'), findsOneWidget);
    await tester.enterText(_field(0), '  Noor  ');
    await tester.enterText(_field(1), 'Noor Plays!');
    await tester.enterText(_field(2), 'Slow tunes, mostly.');
    await tester.pump();
    expect(find.text('noorplays'), findsOneWidget, reason: 'cleaned up as it is typed');

    await _tapVisible(
      tester,
      find.descendant(of: find.byType(EditProfilePage), matching: find.text('🦊')),
    );
    await _tapVisible(tester, find.byTooltip('Teal'));
    // The preview at the top follows the choices.
    final preview = tester.widget<EmojiAvatar>(find.byType(EmojiAvatar));
    expect(preview.emoji, '🦊');
    expect(preview.color, const Color(0xFF4ECDC4));

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsNothing);
    expect(find.text('Noor'), findsOneWidget);
    expect(find.text('@noorplays'), findsOneWidget);
    expect(find.text('Slow tunes, mostly.'), findsOneWidget);
    expect(find.text('Profile saved'), findsOneWidget);

    final settings = _settingsOf(tester);
    expect(settings.displayName, 'Noor');
    expect(settings.handle, '@noorplays');
    expect(settings.bio, 'Slow tunes, mostly.');
    expect(settings.avatarEmoji, '🦊');
    expect(settings.avatarColor, 0xFF4ECDC4);
    expect(await harness.db.readSetting('displayName'), 'Noor');
    expect(await harness.db.readSetting('handle'), '@noorplays');
    await disposeTree(tester, harness);
  });

  testWidgets('a blank name or a demo author\'s handle is refused; closing saves nothing', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpProfile(tester, harness);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();

    await tester.enterText(_field(0), '   ');
    await tester.enterText(_field(1), 'sarah.composes');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsOneWidget, reason: 'still editing');
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('That handle belongs to a demo profile'), findsOneWidget);

    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfilePage), findsNothing);
    expect(_settingsOf(tester).displayName, 'You');
    expect(_settingsOf(tester).handle, '@me');
    await disposeTree(tester, harness);
  });

  testWidgets('an avatar saved before these choices existed stays on offer', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(
      settings: const AppSettings(onboarded: true, avatarEmoji: '🪩', avatarColor: 0xFF123456),
    );
    await _pumpProfile(tester, harness);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();

    final editor = find.byType(EditProfilePage);
    Finder inEditor(Finder what) => find.descendant(of: editor, matching: what);
    expect(inEditor(find.text('🪩')), findsNWidgets(2), reason: 'the preview and its tile');
    expect(find.byTooltip('Current colour'), findsOneWidget);

    await _tapVisible(tester, inEditor(find.text('🦊')));
    await _tapVisible(tester, find.byTooltip('Teal'));
    expect(inEditor(find.text('🪩')), findsOneWidget, reason: 'still a tile to go back to');
    expect(find.byTooltip('Current colour'), findsOneWidget);

    await _tapVisible(tester, inEditor(find.text('🪩')));
    await _tapVisible(tester, find.byTooltip('Current colour'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(_settingsOf(tester).avatarEmoji, '🪩');
    expect(_settingsOf(tester).avatarColor, 0xFF123456);
    await disposeTree(tester, harness);
  });

  testWidgets('with nothing published it says how to publish, and the links lead on', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final router = await _pumpProfile(tester, harness);

    for (final (label, route) in [
      ('Stats and streaks', Routes.stats),
      ('Voice memos', Routes.memos()),
      ('Settings', Routes.settings),
    ]) {
      await _tapVisible(tester, find.text(label));
      expect(find.text('at $route'), findsOneWidget);
      await _back(tester, router);
    }

    await tester.scrollUntilVisible(
      find.text('Open library'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nothing published yet'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EmptyState),
        matching: find.textContaining('choose Publish on its page'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(EmptyState),
        matching: find.textContaining('on this device only'),
      ),
      findsOneWidget,
    );
    await _tapVisible(tester, find.text('Open library'));
    expect(find.text('at ${Routes.library}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('a demo author\'s profile is marked as sample content and lists their posts', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final router = await _pumpProfile(tester, harness);
    router.push(Routes.user('@liam.loops'));
    await tester.pumpAndSettle();

    expect(find.byType(BackButton), findsOneWidget, reason: 'a pushed page can go back');
    expect(find.text("Liam O'Brien"), findsOneWidget);
    expect(find.text('@liam.loops'), findsOneWidget);
    expect(find.text('Arpeggios, pads and folk tunes.'), findsOneWidget);
    expect(find.widgetWithText(Pill, 'Demo profile'), findsOneWidget);
    expect(find.textContaining('is not a real person'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);

    expect(find.byType(PieceRow), findsNWidgets(2));
    expect(find.widgetWithText(PieceRow, 'Riverside Reel'), findsOneWidget);
    expect(find.text('Midnight Reverie'), findsNothing, reason: 'someone else\'s post');
    final neon = find.widgetWithText(PieceRow, 'Neon Dreams');
    expect(find.descendant(of: neon, matching: find.widgetWithText(Pill, 'Demo')), findsOneWidget);

    await _tapVisible(tester, neon);
    expect(find.text('at ${Routes.post('demo-neon-dreams')}'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('an unknown handle gets an explanation, not a blank page', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await _pumpProfile(tester, harness, location: Routes.user('@nobody.here'));

    expect(find.text('Profile not found'), findsOneWidget);
    expect(find.textContaining('@nobody.here'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('profile and editor controls are large enough and named for screen readers', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    final repository = CompositionRepository(harness.db);
    final out = await repository.create(title: 'Harbour Lights', notes: _three);
    await repository.save(out.copyWith(status: CompositionStatus.published));
    final router = await _pumpProfile(tester, harness);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // Each field is announced with the name written above it.
    final name = tester.getSemantics(_field(0));
    expect(name.label, contains('Display name'));
    expect(name.value, 'You');
    expect(tester.getSemantics(_field(1)).label, contains('Handle'));

    // The chosen avatar and colour are announced as selected, not just drawn so.
    final chosen = find.bySemanticsLabel('Avatar 🎹');
    await tester.ensureVisible(chosen);
    await tester.pumpAndSettle();
    expect(_isSelected(tester, chosen), isTrue);
    final other = find.bySemanticsLabel('Avatar 🦊');
    expect(_isSelected(tester, other), isFalse);
    final violet = find.bySemanticsLabel('Violet');
    await tester.ensureVisible(violet);
    await tester.pumpAndSettle();
    expect(_isSelected(tester, violet), isTrue);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    router.push(Routes.user('@marcus.missing'));
    await tester.pumpAndSettle();
    await _back(tester, router);
    router.push(Routes.user('@mwebb.keys'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('a keyboard on a small phone moves the preview into the form, focus intact', (
    tester,
  ) async {
    usePhoneScreen(tester, size: const Size(360, 640));
    final harness = TestHarness();
    await _pumpProfile(tester, harness);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();

    final form = find.byType(Form);
    Finder previewInForm() => find.descendant(of: form, matching: find.byType(EmojiAvatar));
    bool nameHasFocus() => tester
        .widget<EditableText>(find.descendant(of: _field(0), matching: find.byType(EditableText)))
        .focusNode
        .hasFocus;

    expect(find.byType(EmojiAvatar), findsOneWidget);
    expect(previewInForm(), findsNothing, reason: 'pinned above the form while there is room');

    await tester.tap(_field(0));
    await tester.pump();
    expect(nameHasFocus(), isTrue);

    // Logical 300 px of keyboard; the view takes physical pixels at 3x.
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();
    expect(previewInForm(), findsOneWidget, reason: 'now scrolls with the form');
    expect(nameHasFocus(), isTrue, reason: 'typing is not interrupted');
    await tester.enterText(_field(0), 'Noor');

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(previewInForm(), findsNothing);
    expect(find.text('Noor'), findsOneWidget, reason: 'what was typed is still there');
    await disposeTree(tester, harness);
  });

  testWidgets('both profiles and the editor lay out in landscape', (tester) async {
    usePhoneScreen(tester, size: const Size(760, 360));
    final harness = TestHarness();
    final router = await _pumpProfile(tester, harness);
    await tester.scrollUntilVisible(
      find.text('Open library'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.scrollUntilVisible(
      find.text('Edit profile'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tapVisible(tester, find.text('Edit profile'));
    await tester.scrollUntilVisible(
      find.byTooltip('Slate'),
      200,
      scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first,
    );
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    router.push(Routes.user('@priya.piano'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Paper Boats'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Paper Boats'), findsOneWidget);
    await disposeTree(tester, harness);
  });
}
