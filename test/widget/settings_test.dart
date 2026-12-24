import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/data/composition_repository.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/music/quantize.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/onboarding/permission_gateway.dart';
import 'package:melodia/features/settings/app_info.dart';
import 'package:melodia/features/settings/backup_files.dart';
import 'package:melodia/features/settings/reminder_service.dart';
import 'package:melodia/features/settings/settings_screen.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../helpers/test_app.dart';

class FakeReminderService implements ReminderService {
  bool allow = true;
  int permissionRequests = 0;
  final List<(int, int)> scheduled = [];
  int cancels = 0;
  int tests = 0;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allow;
  }

  @override
  Future<void> scheduleDaily({required int hour, required int minute}) async {
    scheduled.add((hour, minute));
  }

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> showTest() async => tests++;
}

class FakeBackupFiles implements BackupFiles {
  /// What the "picker" returns; null means the user cancelled.
  String? toPick;
  int picks = 0;
  final List<({String fileName, String contents, Rect? origin})> shared = [];

  @override
  Future<PickedTextFile?> pickJson() async {
    picks++;
    final contents = toPick;
    return contents == null ? null : PickedTextFile(name: 'backup.json', contents: contents);
  }

  @override
  Future<void> shareJson({required String fileName, required String contents, Rect? origin}) async {
    shared.add((fileName: fileName, contents: contents, origin: origin));
  }
}

class FakePermissionGateway implements PermissionGateway {
  int settingsOpened = 0;

  @override
  Future<MicPermission> microphoneStatus() async => MicPermission.denied;

  @override
  Future<MicPermission> requestMicrophone() async => MicPermission.denied;

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

/// The fakes behind one settings screen.
class Fakes {
  final reminders = FakeReminderService();
  final files = FakeBackupFiles();
  final gateway = FakePermissionGateway();
}

/// Settings under a router, with stand-ins for the screens it opens.
Widget settingsApp(TestHarness harness, Fakes fakes) {
  final router = GoRouter(
    initialLocation: Routes.settings,
    routes: [
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: Routes.instruments,
        builder: (_, _) => const Scaffold(body: Center(child: Text('Instruments stand-in'))),
      ),
      GoRoute(
        path: Routes.latency,
        builder: (_, _) => const Scaffold(body: Center(child: Text('Latency stand-in'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    overrides: [
      ...harness.overrides,
      reminderServiceProvider.overrideWithValue(fakes.reminders),
      backupFilesProvider.overrideWithValue(fakes.files),
      permissionGatewayProvider.overrideWithValue(fakes.gateway),
    ],
    child: MaterialApp.router(theme: buildTheme(AppThemeMode.dark), routerConfig: router),
  );
}

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SettingsScreen)));

AppSettings settingsOf(WidgetTester tester) => containerOf(tester).read(settingsProvider);

/// Scrolls the settings list until [finder] is on screen.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pump();
}

/// Lets database work started by a tap finish, and messages slide in.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester, TestHarness harness, Fakes fakes) async {
  usePhoneScreen(tester);
  await tester.pumpWidget(settingsApp(harness, fakes));
  await tester.pump();
}

/// A small backup file, as text.
String backupText({
  Map<String, String> settings = const {'themeMode': 'light', 'defaultBpm': '90'},
  int memos = 0,
}) => jsonEncode({
  'app': 'melodia',
  'version': 1,
  'exportedAt': '2026-12-20T08:00:00.000Z',
  'compositions': [
    {
      'id': 'from-backup',
      'title': 'From the backup',
      'notes': [
        {'p': 60, 's': 0, 'd': 1, 'v': 100},
      ],
      'createdAt': '2026-12-01T10:00:00.000',
      'updatedAt': '2026-12-02T10:00:00.000',
    },
  ],
  'collections': <Object?>[],
  'comments': <Object?>[],
  'sessions': [
    {
      'id': 's-1',
      'kind': 'practice',
      'label': 'Scales',
      'startedAt': '2026-12-19T18:00:00.000Z',
      'durationSeconds': 300,
      'notesPlayed': 40,
      'accuracy': null,
    },
    {
      'id': 's-2',
      'kind': 'ear',
      'label': 'Intervals',
      'startedAt': '2026-12-20T18:00:00.000Z',
      'durationSeconds': 200,
      'notesPlayed': 0,
      'accuracy': 0.8,
    },
  ],
  'memos': [
    for (var i = 0; i < memos; i++)
      {'id': 'm-$i', 'title': 'Memo $i', 'fileName': 'm-$i.wav', 'durationMs': 1000},
  ],
  'likes': ['post-1'],
  'settings': settings,
});

void main() {
  // Every test opens its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('appearance', () {
    testWidgets('choosing a theme changes the setting and saves it', (tester) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      for (final mode in AppThemeMode.values) {
        expect(find.text(mode.label), findsOneWidget);
        expect(find.text(mode.description), findsOneWidget);
      }
      // Light until the user chooses, and nothing is stored before they do.
      expect(settingsOf(tester).themeMode, AppThemeMode.light);
      expect((await harness.db.readAllSettings()).containsKey('themeMode'), isFalse);

      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(settingsOf(tester).themeMode, AppThemeMode.dark);

      await tester.tap(find.text('Midnight'));
      await tester.pump();
      expect(settingsOf(tester).themeMode, AppThemeMode.midnight);

      await settle(tester);
      expect((await harness.db.readAllSettings())['themeMode'], 'midnight');
      await disposeTree(tester, harness);
    });

    testWidgets('Reduce motion is a switch', (tester) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      final tile = find.widgetWithText(SwitchListTile, 'Reduce motion');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pump();
      expect(settingsOf(tester).reduceMotion, isTrue);
      await tester.tap(tile);
      await tester.pump();
      expect(settingsOf(tester).reduceMotion, isFalse);
      await disposeTree(tester, harness);
    });
  });

  group('sound', () {
    testWidgets('shows the default instrument and opens the instruments screen', (tester) async {
      final harness = TestHarness(
        settings: const AppSettings(onboarded: true, defaultInstrument: Instrument.epiano),
      );
      await openSettings(tester, harness, Fakes());

      final tile = find.widgetWithText(ListTile, 'Default instrument');
      await reveal(tester, tile);
      expect(find.descendant(of: tile, matching: find.text('Electric piano')), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('Instruments stand-in'), findsOneWidget);
      await disposeTree(tester, harness);
    });

    testWidgets('shows the latency and opens calibration', (tester) async {
      final harness = TestHarness(settings: const AppSettings(onboarded: true, latencyMs: 85));
      await openSettings(tester, harness, Fakes());

      final tile = find.widgetWithText(ListTile, 'Latency');
      await reveal(tester, tile);
      expect(find.descendant(of: tile, matching: find.textContaining('85')), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('Latency stand-in'), findsOneWidget);
      await disposeTree(tester, harness);
    });

    testWidgets('the default tempo steps, slides and shows its marking', (tester) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      await reveal(tester, find.byTooltip('Faster'));
      expect(find.text('120'), findsOneWidget);
      expect(find.text('Allegretto'), findsOneWidget);

      await tester.tap(find.byTooltip('Faster'));
      await tester.pump();
      expect(settingsOf(tester).defaultBpm, 121);
      await tester.tap(find.byTooltip('Slower'));
      await tester.pump();
      await tester.tap(find.byTooltip('Slower'));
      await tester.pump();
      expect(settingsOf(tester).defaultBpm, 119);

      // The far left of the slider is the slowest tempo.
      final slider = find.byType(Slider);
      await tester.tapAt(tester.getTopLeft(slider) + Offset(2, tester.getSize(slider).height / 2));
      await tester.pump();
      expect(settingsOf(tester).defaultBpm, 30);
      expect(find.text('Largo'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(of: find.byTooltip('Slower'), matching: find.byType(IconButton)),
            )
            .onPressed,
        isNull,
        reason: 'cannot go below 30',
      );
      await disposeTree(tester, harness);
    });
  });

  group('recording', () {
    testWidgets('count-in and metronome are switches', (tester) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      final countIn = find.widgetWithText(SwitchListTile, 'Count-in');
      await reveal(tester, countIn);
      await tester.tap(countIn);
      await tester.pump();
      expect(settingsOf(tester).countIn, isFalse);

      final metronome = find.widgetWithText(SwitchListTile, 'Metronome while recording');
      await reveal(tester, metronome);
      await tester.tap(metronome);
      await tester.pump();
      expect(settingsOf(tester).recordMetronome, isFalse);
      await disposeTree(tester, harness);
    });

    testWidgets('quantize is chosen from a list', (tester) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      final tile = find.widgetWithText(ListTile, 'Quantize recordings');
      await reveal(tester, tile);
      expect(find.text('Notes stay exactly where you played them'), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();

      for (final grid in QuantizeGrid.values) {
        expect(find.widgetWithText(RadioListTile<QuantizeGrid>, grid.label), findsOneWidget);
      }
      await tester.tap(find.widgetWithText(RadioListTile<QuantizeGrid>, '1/8'));
      await tester.pumpAndSettle();
      expect(settingsOf(tester).recordQuantize, QuantizeGrid.eighth);
      expect(find.text('Notes snap to eighth notes'), findsOneWidget);

      // Cancel leaves it alone.
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(settingsOf(tester).recordQuantize, QuantizeGrid.eighth);
      await disposeTree(tester, harness);
    });
  });

  group('reminders', () {
    testWidgets('turning the reminder on asks permission, then schedules it', (tester) async {
      final harness = TestHarness(
        settings: const AppSettings(onboarded: true, reminderHour: 7, reminderMinute: 30),
      );
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(SwitchListTile, 'Practice reminder');
      await reveal(tester, tile);
      await tester.tap(tile);
      await settle(tester);

      expect(fakes.reminders.permissionRequests, 1);
      expect(fakes.reminders.scheduled, [(7, 30)]);
      expect(settingsOf(tester).reminderEnabled, isTrue);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);

      // Turning it off cancels the schedule.
      await tester.tap(tile);
      await settle(tester);
      expect(fakes.reminders.cancels, 1);
      expect(settingsOf(tester).reminderEnabled, isFalse);
      expect(fakes.reminders.scheduled, hasLength(1));
      await disposeTree(tester, harness);
    });

    testWidgets('a refused permission leaves it off and offers the system settings', (
      tester,
    ) async {
      final harness = TestHarness();
      final fakes = Fakes()..reminders.allow = false;
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(SwitchListTile, 'Practice reminder');
      await reveal(tester, tile);
      await tester.tap(tile);
      await settle(tester);

      expect(fakes.reminders.permissionRequests, 1);
      expect(fakes.reminders.scheduled, isEmpty);
      expect(settingsOf(tester).reminderEnabled, isFalse);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(find.textContaining('Notifications are turned off for Melodia'), findsOneWidget);

      await tester.tap(find.text('Open settings'));
      await settle(tester);
      expect(fakes.gateway.settingsOpened, 1);
      await disposeTree(tester, harness);
    });

    testWidgets('changing the time while it is on reschedules', (tester) async {
      final harness = TestHarness(
        settings: const AppSettings(onboarded: true, reminderEnabled: true),
      );
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Reminder time');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();

      // Type the time rather than drag the clock hand.
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '7');
      await tester.enterText(find.byType(TextField).last, '45');
      await tester.tap(find.text('AM'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final settings = settingsOf(tester);
      expect((settings.reminderHour, settings.reminderMinute), (7, 45));
      expect(fakes.reminders.scheduled, [(7, 45)]);
      await disposeTree(tester, harness);
    });

    testWidgets('changing the time while it is off only saves the time', (tester) async {
      final harness = TestHarness();
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Reminder time');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '9');
      await tester.enterText(find.byType(TextField).last, '05');
      await tester.tap(find.text('PM'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final settings = settingsOf(tester);
      expect((settings.reminderHour, settings.reminderMinute), (21, 5));
      expect(fakes.reminders.scheduled, isEmpty);
      await disposeTree(tester, harness);
    });

    testWidgets('a test notification can be sent', (tester) async {
      final harness = TestHarness();
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Send a test notification');
      await reveal(tester, tile);
      await tester.tap(tile);
      await settle(tester);
      expect(fakes.reminders.tests, 1);
      expect(find.text('Test notification sent.'), findsOneWidget);

      // Without permission nothing is sent and the reason is given.
      fakes.reminders.allow = false;
      await tester.tap(tile);
      await settle(tester);
      expect(fakes.reminders.tests, 1);
      expect(find.textContaining('Notifications are turned off'), findsOneWidget);
      await disposeTree(tester, harness);
    });
  });

  group('backup', () {
    testWidgets('export shares a dated JSON file of the library', (tester) async {
      final harness = TestHarness();
      await CompositionRepository(harness.db).create(title: 'Nocturne');
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Export backup');
      await reveal(tester, tile);
      expect(find.textContaining('Voice memo recordings are not included'), findsOneWidget);
      await tester.tap(tile);
      await settle(tester);

      final shared = fakes.files.shared.single;
      expect(shared.fileName, matches(RegExp(r'^melodia-backup-\d{4}-\d{2}-\d{2}\.json$')));
      expect(shared.origin, isNotNull, reason: 'tablets anchor the share sheet to the row');
      final json = jsonDecode(shared.contents) as Map<String, Object?>;
      expect(json['app'], 'melodia');
      expect(json['version'], 1);
      expect(((json['compositions'] as List).single as Map)['title'], 'Nocturne');
      await disposeTree(tester, harness);
    });

    testWidgets('import shows what the file holds, merges it and applies its settings', (
      tester,
    ) async {
      final harness = TestHarness();
      await CompositionRepository(harness.db).create(title: 'Already here');
      final fakes = Fakes()..files.toPick = backupText(memos: 2);
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Import backup');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.text('Import this backup?'), findsOneWidget);
      expect(find.text('composition'), findsOneWidget);
      expect(find.text('practice sessions'), findsOneWidget);
      expect(find.text('liked post'), findsOneWidget);
      expect(find.text('settings'), findsOneWidget);
      expect(find.textContaining('2 voice memos'), findsOneWidget);
      expect(find.text('collections'), findsNothing, reason: 'empty kinds are not listed');

      await tester.tap(find.text('Merge'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Backup imported'), findsOneWidget);
      expect(find.text('Added to this device, or updated:'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      final titles = (await CompositionRepository(harness.db).getAll()).map((c) => c.title);
      expect(titles, unorderedEquals(['Already here', 'From the backup']));
      expect(await harness.db.select(harness.db.voiceMemos).get(), isEmpty);
      // Settings from the file are live straight away.
      final settings = settingsOf(tester);
      expect(settings.themeMode, AppThemeMode.light);
      expect(settings.defaultBpm, 90);
      expect(settings.onboarded, isTrue);
      await disposeTree(tester, harness);
    });

    testWidgets('replace asks first, then removes what the backup does not hold', (tester) async {
      final harness = TestHarness();
      await CompositionRepository(harness.db).create(title: 'Already here');
      final fakes = Fakes()..files.toPick = backupText();
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Import backup');
      await reveal(tester, tile);

      // Backing out of the confirmation changes nothing.
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(find.text('Replace what is on this device?'), findsOneWidget);
      expect(find.textContaining('Voice memos are kept'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await CompositionRepository(harness.db).getAll()).single.title, 'Already here');

      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Backup imported'), findsOneWidget);
      expect(find.text('What was on this device has been replaced with:'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect((await CompositionRepository(harness.db).getAll()).single.title, 'From the backup');
      expect(
        settingsOf(tester).onboarded,
        isTrue,
        reason: 'a backup must never send you back to onboarding',
      );
      expect((await harness.db.readAllSettings())['onboarded'], 'true');
      await disposeTree(tester, harness);
    });

    testWidgets('a reminder in the imported settings is scheduled on this device', (tester) async {
      final harness = TestHarness();
      final fakes = Fakes()
        ..files.toPick = backupText(
          settings: const {'reminderEnabled': 'true', 'reminderHour': '6', 'reminderMinute': '15'},
        );
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Import backup');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Merge'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(fakes.reminders.scheduled, [(6, 15)]);
      expect(settingsOf(tester).reminderEnabled, isTrue);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await disposeTree(tester, harness);
    });

    testWidgets('an imported reminder stays off when notifications are refused', (tester) async {
      final harness = TestHarness();
      final fakes = Fakes()
        ..reminders.allow = false
        ..files.toPick = backupText(settings: const {'reminderEnabled': 'true'});
      await openSettings(tester, harness, fakes);

      final tile = find.widgetWithText(ListTile, 'Import backup');
      await reveal(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Merge'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(fakes.reminders.scheduled, isEmpty);
      expect(settingsOf(tester).reminderEnabled, isFalse);
      await settle(tester);
      expect((await harness.db.readAllSettings())['reminderEnabled'], 'false');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await disposeTree(tester, harness);
    });

    testWidgets('a file that is not a backup is refused and nothing changes', (tester) async {
      final harness = TestHarness();
      await CompositionRepository(harness.db).create(title: 'Already here');
      final fakes = Fakes();
      await openSettings(tester, harness, fakes);
      final tile = find.widgetWithText(ListTile, 'Import backup');
      await reveal(tester, tile);

      for (final (text, message) in [
        ('not json at all', 'This file is not a Melodia backup.'),
        ('[1, 2, 3]', 'This file is not a Melodia backup.'),
        ('{"app": "notes", "version": 1}', 'This file is not a Melodia backup.'),
        ('{"app": "melodia", "version": 99}', 'This backup was made by a newer version'),
        ('{"app": "melodia", "version": 1}', 'That backup is empty'),
      ]) {
        fakes.files.toPick = text;
        await tester.tap(tile);
        await settle(tester);
        expect(find.textContaining(message), findsOneWidget, reason: text);
        expect(find.text('Import this backup?'), findsNothing);
      }
      expect((await CompositionRepository(harness.db).getAll()).single.title, 'Already here');

      // Cancelling the picker is not an error.
      fakes.files.toPick = null;
      final picksBefore = fakes.files.picks;
      await tester.tap(tile);
      await settle(tester);
      expect(fakes.files.picks, picksBefore + 1);
      expect(find.text('Import this backup?'), findsNothing);
      await disposeTree(tester, harness);
    });
  });

  group('about', () {
    testWidgets('names the app, its version, its sounds and fonts, and opens the licences', (
      tester,
    ) async {
      final harness = TestHarness();
      await openSettings(tester, harness, Fakes());

      final licences = find.widgetWithText(ListTile, 'Open-source licences');
      await reveal(tester, licences);
      expect(find.text('Melodia'), findsOneWidget);
      expect(find.text('Version $kAppVersion'), findsOneWidget);
      expect(kAppVersion, '2.0.0');
      expect(find.textContaining('All sounds are synthesized by the app'), findsOneWidget);
      expect(find.textContaining('SIL Open Font License'), findsOneWidget);

      await tester.tap(licences);
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
      await disposeTree(tester, harness);
    });
  });

  testWidgets('fits a phone on its side and a tablet', (tester) async {
    for (final size in const [Size(760, 360), Size(1024, 768)]) {
      final harness = TestHarness();
      usePhoneScreen(tester, size: size);
      await tester.pumpWidget(settingsApp(harness, Fakes()));
      await tester.pump();
      await reveal(tester, find.widgetWithText(ListTile, 'Open-source licences'));
      expect(tester.takeException(), isNull);
      await disposeTree(tester, harness);
    }
  });

  group('nextReminderInstance', () {
    setUpAll(tzdata.initializeTimeZones);

    test('is later today when the time has not come yet', () {
      final london = tz.getLocation('Europe/London');
      final now = tz.TZDateTime(london, 2026, 12, 24, 9, 30);
      expect(
        nextReminderInstance(now, hour: 18, minute: 0),
        tz.TZDateTime(london, 2026, 12, 24, 18),
      );
    });

    test('is tomorrow when the time has passed, or is right now', () {
      final london = tz.getLocation('Europe/London');
      expect(
        nextReminderInstance(tz.TZDateTime(london, 2026, 12, 24, 18, 0, 1), hour: 18, minute: 0),
        tz.TZDateTime(london, 2026, 12, 25, 18),
      );
      expect(
        nextReminderInstance(tz.TZDateTime(london, 2026, 12, 24, 18), hour: 18, minute: 0),
        tz.TZDateTime(london, 2026, 12, 25, 18),
      );
    });

    test('rolls over the end of the month and the year', () {
      final tokyo = tz.getLocation('Asia/Tokyo');
      expect(
        nextReminderInstance(tz.TZDateTime(tokyo, 2026, 12, 31, 23), hour: 7, minute: 15),
        tz.TZDateTime(tokyo, 2027, 1, 1, 7, 15),
      );
    });

    test('keeps the wall-clock time across a daylight saving change', () {
      // Clocks in New York go forward on 14 March 2027.
      final newYork = tz.getLocation('America/New_York');
      final next = nextReminderInstance(
        tz.TZDateTime(newYork, 2027, 3, 13, 20),
        hour: 18,
        minute: 0,
      );
      expect((next.day, next.hour, next.minute), (14, 18, 0));
      expect(next.timeZoneOffset, const Duration(hours: -4));
    });
  });
}
