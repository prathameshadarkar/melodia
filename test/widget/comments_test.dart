import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/data/activity_repositories.dart';
import 'package:melodia/core/db/database.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/widgets/common.dart';
import 'package:melodia/features/comments/comments_screen.dart';

import '../helpers/test_app.dart';

Future<List<CommentRow>> _stored(TestHarness harness) =>
    harness.db.select(harness.db.comments).get();

IconButton _sendButton(WidgetTester tester) =>
    tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send_rounded));

void main() {
  testWidgets('a demo post thread shows seeded comments, then adds and deletes one', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings(onboarded: true, displayName: 'Asha'));
    await tester.pumpWidget(
      harness.wrap(
        const CommentsScreen(targetId: 'demo-midnight-reverie', title: 'Midnight Reverie'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Midnight Reverie'), findsOneWidget);
    expect(find.textContaining('saved on this device only'), findsOneWidget);
    expect(find.text('That last held chord is lovely.'), findsOneWidget);
    expect(find.text('Pad sounds huge with reverb on.'), findsOneWidget);
    expect(find.widgetWithText(Pill, 'Demo'), findsNWidgets(2));
    expect(find.byTooltip('Comment options'), findsNothing, reason: 'demo comments stay');

    // Nothing to send while the box is empty or only spaces.
    expect(_sendButton(tester).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(_sendButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  Lovely voicing  ');
    await tester.pump();
    expect(_sendButton(tester).onPressed, isNotNull);
    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();

    // Shown once in the thread; the box has been cleared.
    expect(find.text('Lovely voicing'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    final saved = await _stored(harness);
    expect(saved.single.body, 'Lovely voicing');
    expect(saved.single.author, 'Asha');
    expect(saved.single.targetId, 'demo-midnight-reverie');

    await tester.tap(find.byTooltip('Comment options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete comment?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Lovely voicing'), findsNothing);
    expect(await _stored(harness), isEmpty);
    expect(find.text('That last held chord is lovely.'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('cancelling the delete keeps the comment', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    await CommentRepository(harness.db).add(targetId: 'c1', author: 'You', body: 'Keep me');
    await tester.pumpWidget(harness.wrap(const CommentsScreen(targetId: 'c1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Comment options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Keep me'), findsOneWidget);
    expect((await _stored(harness)).length, 1);
    await disposeTree(tester, harness);
  });

  testWidgets('an empty thread says so, in landscape too, and fills as you write', (tester) async {
    usePhoneScreen(tester, size: const Size(760, 360));
    final harness = TestHarness();
    await tester.pumpWidget(harness.wrap(const CommentsScreen(targetId: 'my-composition')));
    await tester.pumpAndSettle();

    expect(find.text('No comments yet'), findsOneWidget);
    expect(find.widgetWithText(Pill, 'Demo'), findsNothing);

    await tester.enterText(find.byType(TextField), 'First');
    await tester.pump();
    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();

    expect(find.text('No comments yet'), findsNothing);
    expect(find.text('First'), findsOneWidget);
    expect((await _stored(harness)).single.targetId, 'my-composition');
    await disposeTree(tester, harness);
  });

  testWidgets('thread controls are large enough and named for screen readers', (tester) async {
    usePhoneScreen(tester);
    final semantics = tester.ensureSemantics();
    final harness = TestHarness();
    await CommentRepository(
      harness.db,
    ).add(targetId: 'demo-sunrise-sonata', author: 'You', body: 'Mine');
    await tester.pumpWidget(
      harness.wrap(const CommentsScreen(targetId: 'demo-sunrise-sonata', title: 'Sunrise Sonata')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ready to send');
    await tester.pump();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
    await disposeTree(tester, harness);
  });

  testWidgets('the box stays usable above a keyboard on a phone held sideways', (tester) async {
    usePhoneScreen(tester, size: const Size(760, 360));
    final harness = TestHarness();
    await tester.pumpWidget(
      harness.wrap(
        const CommentsScreen(targetId: 'demo-midnight-reverie', title: 'Midnight Reverie'),
      ),
    );
    await tester.pumpAndSettle();

    // Logical keyboard heights; the view takes physical pixels at 3x.
    for (final keyboard in const [220.0, 270.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'One line\nand another\nand a third');
      await tester.pumpAndSettle();

      final screen = tester.getRect(find.byType(Scaffold));
      final send = tester.getRect(find.byTooltip('Send comment'));
      expect(send.bottom, lessThanOrEqualTo(screen.bottom - keyboard), reason: 'above the keys');
      expect(_sendButton(tester).onPressed, isNotNull);
    }

    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();
    expect((await _stored(harness)).single.body, 'One line\nand another\nand a third');
    await disposeTree(tester, harness);
  });

  testWidgets('sending scrolls a long thread to the newest comment', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness();
    final repository = CommentRepository(harness.db);
    final start = DateTime.now().subtract(const Duration(hours: 3));
    for (var i = 0; i < 14; i++) {
      await repository.add(
        targetId: 'c1',
        author: 'You',
        body: 'Earlier comment $i',
        at: start.add(Duration(minutes: i)),
      );
    }
    await tester.pumpWidget(harness.wrap(const CommentsScreen(targetId: 'c1')));
    await tester.pumpAndSettle();
    expect(find.text('Earlier comment 0'), findsOneWidget);
    expect(find.text('Earlier comment 13').hitTestable(), findsNothing);

    await tester.enterText(find.byType(TextField), 'The newest one');
    await tester.pump();
    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();

    expect(find.text('The newest one').hitTestable(), findsOneWidget);
    await disposeTree(tester, harness);
  });
}
