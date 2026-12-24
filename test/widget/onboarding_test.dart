import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:melodia/core/providers.dart';
import 'package:melodia/core/router/routes.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';
import 'package:melodia/features/onboarding/onboarding_screen.dart';
import 'package:melodia/features/onboarding/permission_gateway.dart';

import '../helpers/test_app.dart';

class FakePermissionGateway implements PermissionGateway {
  FakePermissionGateway({
    this.status = MicPermission.denied,
    this.requestResult = MicPermission.granted,
  });

  MicPermission status;
  MicPermission requestResult;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<MicPermission> microphoneStatus() async => status;

  @override
  Future<MicPermission> requestMicrophone() async {
    requests++;
    return status = requestResult;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

/// Onboarding under a router, with a stand-in for the library it opens.
Widget onboardingApp(
  WidgetTester tester,
  TestHarness harness,
  FakePermissionGateway gateway, {
  bool reduceMotion = false,
}) {
  final router = GoRouter(
    initialLocation: Routes.onboarding,
    routes: [
      GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingScreen()),
      GoRoute(
        path: Routes.library,
        builder: (_, _) => const Scaffold(body: Center(child: Text('Library stand-in'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    overrides: [...harness.overrides, permissionGatewayProvider.overrideWithValue(gateway)],
    child: MaterialApp.router(
      theme: buildTheme(AppThemeMode.dark),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
    ),
  );
}

AppSettings settingsAfter(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.text('Library stand-in'))).read(settingsProvider);

void main() {
  // Every test opens its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('choosing a level and genres, then "Not now", saves them and opens the library', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    final gateway = FakePermissionGateway();
    await tester.pumpWidget(onboardingApp(tester, harness, gateway));
    await tester.pump();

    expect(find.text('How well do you play?'), findsOneWidget);
    for (final level in SkillLevel.values) {
      expect(find.text(level.label), findsOneWidget);
      expect(find.text(level.description), findsOneWidget);
    }
    expect(find.textContaining('ear training'), findsOneWidget);
    expect(
      find.text('Back').hitTestable(),
      findsNothing,
      reason: 'nothing to go back to on the first page',
    );

    await tester.tap(find.text('Intermediate'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('What do you like to play?'), findsOneWidget);
    expect(find.textContaining('Explore'), findsOneWidget);
    // Tapped out of list order on purpose.
    await tester.tap(find.text('Blues'));
    await tester.tap(find.text('Jazz'));
    await tester.tap(find.text('Pop'));
    await tester.pump();
    await tester.tap(find.text('Pop'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Record your ideas'), findsOneWidget);
    expect(find.textContaining('stay on this device'), findsOneWidget);
    expect(find.textContaining('system settings'), findsOneWidget);
    // Hidden buttons keep their space, so look for ones that can be tapped.
    expect(find.text('Skip').hitTestable(), findsNothing);
    expect(
      find.text('Finish').hitTestable(),
      findsNothing,
      reason: 'the page asks its own question first',
    );

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(find.text('Library stand-in'), findsOneWidget);
    expect(gateway.requests, 0, reason: '"Not now" must not show the system dialog');
    final settings = settingsAfter(tester);
    expect(settings.onboarded, isTrue);
    expect(settings.skillLevel, SkillLevel.intermediate);
    expect(settings.favouriteGenres, ['Jazz', 'Blues']);

    // And it reached the database, so it survives a restart.
    await tester.pump();
    final stored = await harness.db.readAllSettings();
    expect(stored['onboarded'], 'true');
    expect(stored['skillLevel'], 'intermediate');
    expect(stored['favouriteGenres'], 'Jazz|Blues');
    await disposeTree(tester, harness);
  });

  testWidgets('allowing the microphone asks the system and says what happened', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    final gateway = FakePermissionGateway();
    await tester.pumpWidget(onboardingApp(tester, harness, gateway));
    await tester.pump();

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allow microphone'));
    await tester.pump();
    await tester.pump();

    expect(gateway.requests, 1);
    expect(find.text('Microphone allowed'), findsOneWidget);
    expect(find.text('Allow microphone'), findsNothing);
    expect(find.text('Not now'), findsNothing);

    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Library stand-in'), findsOneWidget);
    final settings = settingsAfter(tester);
    expect(settings.onboarded, isTrue);
    expect(settings.skillLevel, SkillLevel.beginner);
    expect(settings.favouriteGenres, isEmpty);
    await disposeTree(tester, harness);
  });

  testWidgets('a blocked microphone offers the system settings', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    final gateway = FakePermissionGateway(requestResult: MicPermission.permanentlyDenied);
    await tester.pumpWidget(onboardingApp(tester, harness, gateway));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allow microphone'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Microphone blocked'), findsOneWidget);

    await tester.tap(find.text('Open settings'));
    await tester.pump();
    expect(gateway.settingsOpened, 1);

    // Still possible to carry on without it.
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(settingsAfter(tester).onboarded, isTrue);
    await disposeTree(tester, harness);
  });

  testWidgets('a refusal can be asked again', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    final gateway = FakePermissionGateway(requestResult: MicPermission.denied);
    await tester.pumpWidget(onboardingApp(tester, harness, gateway));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allow microphone'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Microphone not allowed'), findsOneWidget);

    gateway.requestResult = MicPermission.granted;
    await tester.tap(find.text('Ask again'));
    await tester.pump();
    await tester.pump();
    expect(gateway.requests, 2);
    expect(find.text('Microphone allowed'), findsOneWidget);
    await disposeTree(tester, harness);
  });

  testWidgets('a microphone that is already allowed is not asked for again', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    final gateway = FakePermissionGateway(status: MicPermission.granted);
    await tester.pumpWidget(onboardingApp(tester, harness, gateway));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Microphone allowed'), findsOneWidget);
    expect(find.text('Allow microphone'), findsNothing);
    expect(find.text('Finish').hitTestable(), findsOneWidget);
    expect(gateway.requests, 0);
    await disposeTree(tester, harness);
  });

  testWidgets('Skip saves what was chosen so far', (tester) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    await tester.pumpWidget(onboardingApp(tester, harness, FakePermissionGateway()));
    await tester.pump();

    await tester.tap(find.text('Advanced'));
    await tester.pump();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('Library stand-in'), findsOneWidget);
    final settings = settingsAfter(tester);
    expect(settings.onboarded, isTrue);
    expect(settings.skillLevel, SkillLevel.advanced);
    await disposeTree(tester, harness);
  });

  testWidgets('Back returns to the previous page, and pages jump with reduced motion', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final harness = TestHarness(settings: const AppSettings());
    await tester.pumpWidget(
      onboardingApp(tester, harness, FakePermissionGateway(), reduceMotion: true),
    );
    await tester.pump();

    await tester.tap(find.text('Next'));
    // One frame is enough: there is no slide to wait for.
    await tester.pump();
    expect(find.text('What do you like to play?'), findsOneWidget);
    expect(find.text('How well do you play?'), findsNothing);

    await tester.tap(find.text('Back'));
    await tester.pump();
    expect(find.text('How well do you play?'), findsOneWidget);
    expect(find.text('What do you like to play?'), findsNothing);
    await disposeTree(tester, harness);
  });

  testWidgets('fits a phone on its side and a tablet', (tester) async {
    for (final size in const [Size(760, 360), Size(1024, 768)]) {
      usePhoneScreen(tester, size: size);
      final harness = TestHarness(settings: const AppSettings());
      await tester.pumpWidget(onboardingApp(tester, harness, FakePermissionGateway()));
      await tester.pump();
      for (var page = 0; page < 2; page++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Record your ideas'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTree(tester, harness);
    }
  });
}
