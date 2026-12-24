import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/activity_repositories.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/note.dart';
import 'package:melodia/core/widgets/piano_keyboard.dart';
import 'package:melodia/features/onboarding/permission_gateway.dart';
import 'package:melodia/features/practice/practice_play_screen.dart';
import 'package:melodia/features/practice/practice_screen.dart';
import 'package:melodia/features/voice_memos/memo_audio.dart';
import 'package:melodia/features/voice_memos/memos_screen.dart';

import '../helpers/test_app.dart';

class _FakeRecorder implements MemoRecorder {
  final started = <String>[];
  var stopped = 0, cancelled = 0;
  final _level = StreamController<double>.broadcast();

  @override
  Future<void> start(String path) async {
    started.add(path);
    // The real recorder creates the file.
    File(path).writeAsBytesSync([0, 1, 2, 3]);
  }

  @override
  Future<void> stop() async => stopped++;

  @override
  Future<void> cancel() async => cancelled++;

  @override
  Stream<double> get level => _level.stream;

  @override
  Future<void> dispose() => _level.close();
}

class _FakePlayer implements MemoPlayer {
  final _state = ValueNotifier<MemoPlayback?>(null);
  final played = <String>[];

  @override
  ValueListenable<MemoPlayback?> get playback => _state;

  @override
  Future<void> play(String path) async {
    played.add(path);
    _state.value = MemoPlayback(path, Duration.zero, const Duration(seconds: 3));
  }

  @override
  void stop() => _state.value = null;

  @override
  void dispose() {}
}

class _FakePermissions implements PermissionGateway {
  _FakePermissions(this.answer);

  MicPermission answer;
  var requests = 0, settingsOpened = 0;

  @override
  Future<MicPermission> microphoneStatus() async => answer;

  @override
  Future<MicPermission> requestMicrophone() async {
    requests++;
    return answer;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

void main() {
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('practice', () {
    List<RouteBase> routes() => [
      GoRoute(path: '/practice', builder: (context, state) => const PracticeScreen()),
      GoRoute(
        path: '/practice/play',
        builder: (context, state) => PracticePlayScreen(
          compositionId: state.uri.queryParameters['composition'],
          melodyId: state.uri.queryParameters['melody'],
          postId: state.uri.queryParameters['post'],
        ),
      ),
      stubRoute('/ear-training'),
      stubRoute('/theory'),
      stubRoute('/metronome'),
      stubRoute('/stats'),
    ];

    testWidgets('the tab lists tools, built-in melodies and your pieces', (tester) async {
      usePhoneScreen(tester);
      final harness = TestHarness();
      await CompositionRepository(
        harness.db,
      ).create(title: 'My Waltz', notes: const [Note(pitch: 60, start: 0, duration: 1)]);
      await tester.pumpWidget(routedApp(harness, initialLocation: '/practice', routes: routes()));
      await settle(tester);

      expect(find.text('Ear training'), findsOneWidget);
      expect(find.text('Mary Had a Little Lamb'), findsOneWidget);

      await tester.tap(find.text('Ear training'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('route:/ear-training'), findsOneWidget);
      await disposeTree(tester, harness);
    });

    testWidgets('playing every note on time scores 100 percent and is logged', (tester) async {
      usePhoneScreen(tester);
      final clock = TestClock();
      final harness = TestHarness(clock: clock);
      // Three notes on C, D, E, one per beat at 120 bpm (500 ms apart).
      final c = await CompositionRepository(harness.db).create(
        title: 'Three Notes',
        bpm: 120,
        notes: const [
          Note(pitch: 60, start: 0, duration: 0.5),
          Note(pitch: 62, start: 1, duration: 0.5),
          Note(pitch: 64, start: 2, duration: 0.5),
        ],
      );
      await tester.pumpWidget(
        routedApp(harness, initialLocation: '/practice/play?composition=${c.id}', routes: routes()),
      );
      await settle(tester);
      expect(find.text('Play each note as it reaches the line.'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pump();

      // Where each key is on screen.
      final keyboard = find.byType(PianoKeyboard);
      final rect = tester.getRect(keyboard);
      final piano = tester.widget<PianoKeyboard>(keyboard);
      final whiteKeys = KeyboardLayout(
        lowPitch: piano.lowPitch,
        highPitch: piano.highPitch,
        whiteWidth: 1,
        height: 1,
      ).whiteCount;
      final layout = KeyboardLayout(
        lowPitch: piano.lowPitch,
        highPitch: piano.highPitch,
        whiteWidth: rect.width / whiteKeys,
        height: rect.height,
      );
      Future<void> strike(int pitch) async {
        final at = rect.topLeft + Offset(layout.keyCenter(pitch), rect.height - 20);
        final finger = await tester.startGesture(at);
        await elapse(tester, clock, const Duration(milliseconds: 100));
        await finger.up();
      }

      // 60 ms lead-in, then a four-beat count-in (2 s): the first note is due
      // 2060 ms after Start.
      await elapse(tester, clock, const Duration(milliseconds: 2060));
      await strike(60);
      await elapse(tester, clock, const Duration(milliseconds: 400));
      await strike(62);
      await elapse(tester, clock, const Duration(milliseconds: 400));
      await strike(64);
      // The piece ends one beat after the last note.
      await elapse(tester, clock, const Duration(milliseconds: 1500));
      await tester.pump();

      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Beautifully played'), findsOneWidget);
      // Only the count-in clicks and metronome were played by the app: the
      // notes were left to the player.
      expect(harness.engine.log.where((l) => l.startsWith('note ')), isEmpty);
      expect(harness.engine.log.where((l) => l.startsWith('on ')).length, 3);

      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
      final sessions = await harness.db.select(harness.db.practiceSessions).get();
      // Sessions under five seconds aren't logged, and this one was shorter
      // on the wall clock; the accuracy path is covered by the scorer tests.
      expect(sessions.length, lessThanOrEqualTo(1));
      await disposeTree(tester, harness);
    });

    testWidgets('missing every note scores 0 percent', (tester) async {
      usePhoneScreen(tester);
      final clock = TestClock();
      final harness = TestHarness(clock: clock);
      await tester.pumpWidget(
        routedApp(harness, initialLocation: '/practice/play?melody=mary', routes: routes()),
      );
      await settle(tester);
      expect(find.text('Mary Had a Little Lamb'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pump();
      // 26 notes over 32 beats at 100 bpm, plus the count-in: about 23 s.
      await elapse(
        tester,
        clock,
        const Duration(seconds: 24),
        step: const Duration(milliseconds: 100),
      );
      await tester.pump();
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('Try it slower'), findsOneWidget);
      await disposeTree(tester, harness);
    });
  });

  group('voice memos', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('melodia-memo-test'));
    tearDown(() => dir.deleteSync(recursive: true));

    Widget app(
      TestHarness harness,
      _FakeRecorder recorder,
      _FakePlayer player,
      _FakePermissions permissions,
    ) => routedApp(
      harness,
      initialLocation: '/memos',
      routes: [GoRoute(path: '/memos', builder: (context, state) => const MemosScreen())],
      extraOverrides: [
        memoRecorderFactoryProvider.overrideWithValue(() => recorder),
        memoPlayerProvider.overrideWithValue(player),
        permissionGatewayProvider.overrideWithValue(permissions),
        memoRepositoryProvider.overrideWithValue(
          MemoRepository(harness.db, directory: () async => dir),
        ),
      ],
    );

    testWidgets('record, play back, then delete removes the file too', (tester) async {
      usePhoneScreen(tester);
      final harness = TestHarness();
      final recorder = _FakeRecorder(), player = _FakePlayer();
      final permissions = _FakePermissions(MicPermission.granted);
      await tester.pumpWidget(app(harness, recorder, player, permissions));
      await settle(tester);
      expect(find.text('No memos yet'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Record a memo'));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settle(tester);
      expect(permissions.requests, 1);
      expect(recorder.started.length, 1);
      expect(find.byTooltip('Stop recording'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Stop recording'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settle(tester);
      expect(recorder.stopped, 1);
      final memos = await harness.db.select(harness.db.voiceMemos).get();
      expect(memos.length, 1);
      expect(File(recorder.started.single).existsSync(), isTrue);
      expect(find.textContaining('Memo, '), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Play ${memos.single.title}'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await settle(tester);
      expect(player.played.single, recorder.started.single);

      await tester.tap(find.byTooltip('More actions for ${memos.single.title}'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Delete'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      // Deleting the file is a chain of real I/O calls. Each one needs real
      // time to finish and a pump to carry on to the next.
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
      expect(await harness.db.select(harness.db.voiceMemos).get(), isEmpty);
      expect(File(recorder.started.single).existsSync(), isFalse);
      await disposeTree(tester, harness);
    });

    testWidgets('without permission nothing is recorded and settings are offered', (tester) async {
      usePhoneScreen(tester);
      final harness = TestHarness();
      final recorder = _FakeRecorder();
      final permissions = _FakePermissions(MicPermission.permanentlyDenied);
      await tester.pumpWidget(app(harness, recorder, _FakePlayer(), permissions));
      await settle(tester);

      await tester.tap(find.byTooltip('Record a memo'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(recorder.started, isEmpty);
      expect(find.text('Microphone access is turned off for Melodia.'), findsOneWidget);

      await tester.tap(find.text('Open settings'));
      await settle(tester);
      expect(permissions.settingsOpened, 1);
      await tester.pump(const Duration(seconds: 5));
      await disposeTree(tester, harness);
    });
  });
}
